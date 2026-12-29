-- Headless checks for the integrations in the LazyVim config in nvim/.config/nvim: Claude Code (claudecode.nvim as
-- the IDE server for a Claude Code running in a herdr pane), the right-click menu and ctrl+click, the Neogit and
-- diffview git views, and Discord presence (cord.nvim).
--
-- Run from the repo root inside the isolated env (XDG_CONFIG_HOME/nvim linked to nvim/.config/nvim, the
-- XDG data/state/cache dirs and CLAUDE_CONFIG_DIR in a scratch dir), after tests/nvim/bootstrap.lua:
--
--   nvim --headless -c "luafile tests/nvim/check_integrations.lua"
--
-- Prints "ok - <check>" per passing check. At the first failure prints "FAIL - <check>: <why>" and exits 1;
-- exits 0 when every check passes.
--
-- Before the checks it moves into a fresh temp dir and fires VeryLazy itself (lazy.nvim fires it on UIEnter, which
-- headless Neovim never reaches), so claudecode.nvim starts the way it does in a session opened in a project dir,
-- and gets up to 5 s to write its lock file. Side effects are kept inside the isolated env:
-- - it refuses to run without CLAUDE_CONFIG_DIR: claudecode.nvim would put its lock in ~/.claude/ide, where every
--   real Claude Code looks for an IDE to connect to;
-- - it clears HERDR_PANE_ID, so user.herdr.focus_claude() never drives the herdr session the check runs in, and
--   stubs user.herdr.route_right_click() for the whole run;
-- - it keeps cord.nvim from loading: its server pipe (/tmp/cord-ipc) is shared by every Neovim on the machine and
--   reaches the real Discord client.

local LOCK_TIMEOUT_MS = 5000

-- How long a user.herdr call (focus_claude, route_right_click) may lag the event that asks for it (a scheduled or
-- deferred call).
local HERDR_WAIT_MS = 200

local NEO_TREE_TIMEOUT_MS = 5000

local RIGHT_CLICK_GROUP = "user_herdr_right_click"

vim.env.HERDR_PANE_ID = nil
vim.env.HERDR_TAB_ID = nil

-- user.herdr.route_right_click(target) calls, recorded by a stub that stays in place for the whole run, so the real
-- one never runs, not even from the VimLeavePre that this run's own exit fires.
local routed = {} ---@type string[]
local herdr_loaded, herdr_module = pcall(require, "user.herdr")
if herdr_loaded then
  herdr_module.route_right_click = function(target)
    routed[#routed + 1] = target
    return true
  end
end

local checks = {} ---@type { name: string, fn: fun() }[]

local function check(name, fn)
  checks[#checks + 1] = { name = name, fn = fn }
end

local function eq(actual, expected)
  if actual ~= expected then
    error(string.format("expected %s, got %s", vim.inspect(expected), vim.inspect(actual)), 0)
  end
end

local function plugin(name)
  local p = require("lazy.core.config").plugins[name]
  if not p then
    error("no enabled lazy.nvim spec named " .. name, 0)
  end
  return p
end

-- Resolved opts of a plugin spec, after every spec fragment (LazyVim, extras, lua/plugins) is merged.
local function plugin_opts(name)
  return require("lazy.core.plugin").values(plugin(name), "opts", false)
end

-- The maparg() dict of lhs in mode, or nil. A lazy.nvim keys stub counts: it exists before its plugin loads.
local function map_of(lhs, mode)
  local map = vim.fn.maparg(lhs, mode, false, true)
  if vim.tbl_isempty(map) then
    return nil
  end
  return map
end

local function mapped(lhs, mode)
  local map = map_of(lhs, mode)
  if not map then
    error(string.format("%s is not mapped in %s mode", lhs, mode), 0)
  end
  return map
end

local function rhs_of(map)
  return map.rhs or "<Lua callback>"
end

-- Runs fn with user.herdr.focus_claude replaced by a counter, then keeps counting for HERDR_WAIT_MS (or until
-- done(calls) is true), so a scheduled or deferred focus is counted too. Returns the number of calls. It sees
-- callers that look focus_claude up on the module when they call it (require("user.herdr").focus_claude()).
-- Counting vim.notify warnings instead is unreliable: noice.nvim installs its own vim.notify shortly after
-- VeryLazy, and a deferred focus can land after that.
local function focus_calls_during(fn, done)
  local herdr = require("user.herdr")
  local real = herdr.focus_claude
  local calls = 0
  herdr.focus_claude = function()
    calls = calls + 1
    return true
  end
  local ok, err = pcall(function()
    fn()
    vim.wait(HERDR_WAIT_MS, function()
      return done ~= nil and done(calls)
    end, 10)
  end)
  herdr.focus_claude = real
  if not ok then
    error(err, 0)
  end
  return calls
end

-- Runs fn and fails unless it called user.herdr.focus_claude().
local function expect_focus_claude(fn)
  local calls = focus_calls_during(fn, function(n)
    return n > 0
  end)
  if calls == 0 then
    error(string.format("focus_claude() was not called within %d ms", HERDR_WAIT_MS), 0)
  end
end

local function fire_send_complete(file_path)
  vim.api.nvim_exec_autocmds("User", {
    pattern = "ClaudeCodeSendComplete",
    modeline = false,
    data = { file_path = file_path, context = "check_integrations" },
  })
end

local function check_mapped(lhs, mode)
  check(string.format("%s is mapped in %s mode", lhs, mode), function()
    mapped(lhs, mode)
  end)
end

local function check_unmapped(lhs, mode)
  check(string.format("%s is not mapped in %s mode", lhs, mode), function()
    local map = map_of(lhs, mode)
    if map then
      error(string.format("still mapped: desc %s, rhs %s", vim.inspect(map.desc), rhs_of(map)), 0)
    end
  end)
end

local function check_desc(lhs, desc)
  check(string.format("%s is mapped in n mode with desc %q", lhs, desc), function()
    eq(mapped(lhs, "n").desc, desc)
  end)
end

-- Set by setup() before VeryLazy fires: nil when there is no cord.nvim spec.
local cord_loaded_at_startup ---@type boolean?

-- Right-click menu and ctrl+click -------------------------------------------------------------------------------

check_mapped("<RightMouse>", "n")
check_mapped("<RightMouse>", "x")
check_mapped("<C-LeftMouse>", "n")

local function tree_menu(source, dir)
  require("neo-tree.command").execute({ action = "focus", source = source, dir = dir })
  local doomed, state, row = dir .. "/doomed.txt", nil, nil
  vim.wait(NEO_TREE_TIMEOUT_MS, function()
    state = require("neo-tree.sources.manager").get_state_for_window()
    for line = 1, state and state.tree and vim.api.nvim_buf_line_count(0) or 0 do
      local node = state.tree:get_node(line)
      if node and node.path == doomed then
        row = line
      end
    end
    return row ~= nil
  end, 20)
  if not row then
    error(string.format("no %s in the %s tree within %d ms", doomed, source, NEO_TREE_TIMEOUT_MS), 0)
  end
  vim.api.nvim_win_set_cursor(0, { row, 0 })
  local items = {}
  for _, item in ipairs(require("user.menu").items({ tree = state })) do
    if item.name ~= "separator" then
      items[item.name] = item
      items[#items + 1] = item.name
    end
  end
  return items
end

local function doomed_dir()
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir, "p")
  for _, name in ipairs({ "doomed.txt", "kept.txt" }) do
    vim.fn.writefile({ name }, dir .. "/" .. name)
  end
  vim.fn.system({ "git", "-C", dir, "init", "-q" })
  return dir
end

check("the file tree's right-click menu offers every action", function()
  local items = tree_menu("filesystem", doomed_dir())
  local expected = {
    "Open",
    "Open in Vertical Split",
    "Open in Horizontal Split",
    "Open in New Tab",
    "New File",
    "New Folder",
    "Delete",
    "File Details",
    "Rename",
    "Rename Basename",
    "Copy",
    "Cut",
    "Paste",
    "Toggle Hidden",
    "Refresh",
    "Sort by...",
    "Fuzzy Finder",
    "Fuzzy Finder Directory",
    "Fuzzy Sorter",
    "Copy Absolute Path",
    "Copy Relative Path",
    "Open in Terminal",
  }
  local actual = vim.list_slice(items)
  if not vim.deep_equal(actual, expected) then
    error("got " .. vim.inspect(actual), 0)
  end
  eq(#items["Sort by..."].items, 7)
end)

for _, source in ipairs({ "filesystem", "git_status" }) do
  check(string.format("Delete in the %s tree's right-click menu deletes the file under the cursor", source), function()
    local inputs = require("neo-tree.ui.inputs")
    local real, asked, dir = inputs.confirm, nil, doomed_dir()
    inputs.confirm = function(message, callback)
      asked = message
      callback(true)
    end
    local ok, err = pcall(function()
      tree_menu(source, dir).Delete.cmd()
      vim.wait(NEO_TREE_TIMEOUT_MS, function()
        return vim.uv.fs_stat(dir .. "/doomed.txt") == nil
      end, 20)
    end)
    inputs.confirm = real
    if not ok then
      error(err, 0)
    end
    eq(asked, "Are you sure you want to delete 'doomed.txt'?")
    eq(table.concat(vim.fn.readdir(dir), " "), ".git kept.txt")
  end)
end

-- herdr draws its own right-click menu over a pane unless the pane claims its right-clicks: Neovim claims them
-- while it runs and gives them back to herdr while suspended and on exit. sync: the call must happen before the
-- autocmd returns, because right after VimSuspend the process stops and right after VimLeavePre it exits, so a
-- scheduled call would come too late.
for _, case in ipairs({
  { event = "UIEnter", target = "pane" },
  { event = "VimSuspend", target = "herdr", sync = true },
  { event = "VimResume", target = "pane" },
  { event = "VimLeavePre", target = "herdr", sync = true },
}) do
  check(string.format("%s has an autocmd in augroup %s", case.event, RIGHT_CLICK_GROUP), function()
    local ok, autocmds = pcall(vim.api.nvim_get_autocmds, { group = RIGHT_CLICK_GROUP, event = case.event })
    if not ok then
      error("no augroup " .. RIGHT_CLICK_GROUP, 0)
    end
    if #autocmds == 0 then
      error("no " .. case.event .. " autocmd in it", 0)
    end
  end)

  check(
    string.format("%s in augroup %s routes right-clicks to %q", case.event, RIGHT_CLICK_GROUP, case.target),
    function()
      if not herdr_loaded then
        error("require('user.herdr') failed: " .. tostring(herdr_module), 0)
      end
      routed = {}
      -- Runs only this group's callbacks: no real UIEnter, suspend or exit happens.
      local ok, err = pcall(vim.api.nvim_exec_autocmds, case.event, { group = RIGHT_CLICK_GROUP, modeline = false })
      if not ok then
        error(case.event .. " autocmds failed: " .. tostring(err), 0)
      end
      if not case.sync then
        vim.wait(HERDR_WAIT_MS, function()
          return #routed > 0
        end, 10)
      end
      if not vim.deep_equal(routed, { case.target }) then
        error(
          string.format(
            "route_right_click() calls %s, expected { %q }%s",
            vim.inspect(routed),
            case.target,
            case.sync and " before the autocmd returns" or (" within " .. HERDR_WAIT_MS .. " ms")
          ),
          0
        )
      end
    end
  )
end

-- Claude Code ---------------------------------------------------------------------------------------------------

check_desc("<leader>af", "Focus Claude pane (herdr)")
check_desc("<leader>aS", "Claude status")

-- The extra's terminal keys: Claude runs in a herdr pane, not a Neovim terminal.
check_unmapped("<leader>ac", "n")
check_unmapped("<leader>ar", "n")
check_unmapped("<leader>aC", "n")

-- The extra's keys that talk to the IDE server stay.
check_mapped("<leader>ab", "n")
check_mapped("<leader>as", "x")
check_mapped("<leader>aa", "n")
check_mapped("<leader>ad", "n")

check("claudecode.nvim opts.terminal.provider is none", function()
  eq(vim.tbl_get(plugin_opts("claudecode.nvim"), "terminal", "provider"), "none")
end)

check("claudecode.nvim opts.diff_opts.open_in_new_tab is true", function()
  eq(vim.tbl_get(plugin_opts("claudecode.nvim"), "diff_opts", "open_in_new_tab"), true)
end)

check("within 5 s of VeryLazy an IDE lock names this Neovim's pid and the cwd as workspaceFolders[1]", function()
  local dir = vim.env.CLAUDE_CONFIG_DIR .. "/ide"
  local cwd, pid = vim.fn.getcwd(), vim.fn.getpid()
  local seen = {} ---@type table<string, string>
  local found = vim.wait(LOCK_TIMEOUT_MS, function()
    for _, path in ipairs(vim.fn.glob(dir .. "/*.lock", true, true)) do
      local read_ok, lines = pcall(vim.fn.readfile, path)
      local ok, lock = pcall(vim.json.decode, read_ok and table.concat(lines, "\n") or "")
      if ok and type(lock) == "table" then
        -- Only these two fields: the lock also carries the server's auth token.
        seen[vim.fs.basename(path)] = vim.inspect(
          { pid = lock.pid, workspaceFolders = lock.workspaceFolders },
          { newline = " ", indent = "" }
        )
        if lock.pid == pid and type(lock.workspaceFolders) == "table" and lock.workspaceFolders[1] == cwd then
          return true
        end
      end
    end
    return false
  end, 100)
  if not found then
    local listed = {}
    for name, fields in pairs(seen) do
      listed[#listed + 1] = name .. " " .. fields
    end
    error(
      string.format(
        "no %s/*.lock with pid %d and workspaceFolders[1] %q within %d s (claudecode.nvim loaded: %s; locks: [%s])",
        dir,
        pid,
        cwd,
        LOCK_TIMEOUT_MS / 1000,
        tostring(plugin("claudecode.nvim")._.loaded ~= nil),
        table.concat(listed, "; ")
      ),
      0
    )
  end
end)

check("<leader>af runs user.herdr.focus_claude()", function()
  if not plugin("claudecode.nvim")._.loaded then
    error("claudecode.nvim is not loaded, so <leader>af is still lazy.nvim's load stub", 0)
  end
  local map = mapped("<leader>af", "n")
  expect_focus_claude(function()
    if map.callback then
      map.callback()
    elseif map.rhs:find("ClaudeCode") then
      -- Never run it: with a terminal provider, ClaudeCodeFocus opens a terminal running claude.
      error("rhs is " .. map.rhs .. ", not user.herdr.focus_claude()", 0)
    else
      vim.api.nvim_feedkeys(vim.keycode(map.rhs), "nx", false)
    end
  end)
end)

check("User ClaudeCodeSendComplete runs user.herdr.focus_claude()", function()
  if #vim.api.nvim_get_autocmds({ event = "User", pattern = "ClaudeCodeSendComplete" }) == 0 then
    error("no User ClaudeCodeSendComplete autocmd", 0)
  end
  expect_focus_claude(function()
    fire_send_complete("check_integrations.lua")
  end)
end)

-- claudecode.nvim fires the event once per file of a multi-file send, all on one tick, and each focus_claude()
-- makes two blocking herdr calls.
check("User ClaudeCodeSendComplete fired 3 times in one tick runs user.herdr.focus_claude() once", function()
  local calls = focus_calls_during(function()
    for _, file_path in ipairs({ "a.lua", "b.lua", "c.lua" }) do
      fire_send_complete(file_path)
    end
  end)
  if calls ~= 1 then
    error(string.format("focus_claude() ran %d times within %d ms, expected 1", calls, HERDR_WAIT_MS), 0)
  end
end)

-- Git ---------------------------------------------------------------------------------------------------------

check_desc("<leader>gn", "Neogit")
check_desc("<leader>gN", "Commit graph (all branches)")
check_desc("<leader>gw", "Worktrees")
check_desc("<leader>gvo", "Diff working tree")
check_desc("<leader>gvm", "Diff branch vs default branch")
check_desc("<leader>gvh", "File history")
check_desc("<leader>gvH", "Repo history")
check_desc("<leader>gvc", "Close diffview")

check(":Neogit exists", function()
  eq(vim.fn.exists(":Neogit"), 2)
end)

check(":DiffviewOpen exists", function()
  eq(vim.fn.exists(":DiffviewOpen"), 2)
end)

check("neogit opts.graph_style is kitty", function()
  eq(plugin_opts("neogit").graph_style, "kitty")
end)

check("neogit opts.integrations enables diffview and snacks", function()
  local integrations = plugin_opts("neogit").integrations or {}
  local actual = { diffview = integrations.diffview, snacks = integrations.snacks }
  if not vim.deep_equal(actual, { diffview = true, snacks = true }) then
    error("expected { diffview = true, snacks = true }, got " .. vim.inspect(actual), 0)
  end
end)

-- Discord -------------------------------------------------------------------------------------------------------

check("lazy.nvim has an enabled spec for cord.nvim", function()
  plugin("cord.nvim")
end)

check("cord.nvim is lazy: event VeryLazy, not loaded at startup", function()
  local events = require("lazy.core.plugin").values(plugin("cord.nvim"), "event", true)
  if not (vim.tbl_contains(events, "VeryLazy") or vim.tbl_contains(events, "User VeryLazy")) then
    error("event is " .. vim.inspect(events), 0)
  end
  eq(cord_loaded_at_startup, false)
end)

-- cord's default is false. Vesktop is not autostarted, so a Neovim opened before it shows presence only if cord
-- reconnects once Vesktop is up.
check("cord.nvim opts.advanced.discord.reconnect.enabled is true", function()
  eq(vim.tbl_get(plugin_opts("cord.nvim"), "advanced", "discord", "reconnect", "enabled"), true)
end)

-- Runner -------------------------------------------------------------------------------------------------------

local function out(line)
  io.stdout:write(line .. "\n")
  io.stdout:flush()
end

local function setup()
  local claude_dir = vim.env.CLAUDE_CONFIG_DIR
  if not claude_dir or claude_dir == "" then
    error("CLAUDE_CONFIG_DIR is not set; run inside the isolated env", 0)
  end
  if vim.fs.normalize(claude_dir) == vim.fs.normalize("~/.claude") then
    error("CLAUDE_CONFIG_DIR is ~/.claude; run inside the isolated env", 0)
  end
  if not pcall(require, "lazy") then
    error("require('lazy') failed: no LazyVim config on this runtimepath", 0)
  end

  -- claudecode.nvim puts the cwd first in workspaceFolders when it starts. A fresh dir (in Neovim's own temp
  -- dir, which Neovim deletes on exit) tells that apart from the repo root Neovim started in.
  local cwd = vim.fn.tempname()
  vim.fn.mkdir(cwd, "p")
  vim.cmd.cd(vim.fn.fnameescape(cwd))

  local cord = require("lazy.core.config").plugins["cord.nvim"]
  if cord then
    cord_loaded_at_startup = cord._.loaded ~= nil
    if not cord._.loaded then
      require("lazy.core.handler").disable(cord)
    end
  end

  if not vim.g.did_very_lazy then
    -- What lazy.nvim does on UIEnter.
    vim.g.did_very_lazy = true
    vim.api.nvim_exec_autocmds("User", { pattern = "VeryLazy", modeline = false })
  end
end

local function run()
  local ok, err = pcall(setup)
  if not ok then
    out("FAIL - setup: " .. tostring(err))
    vim.cmd("cquit 1")
    return
  end

  local failed = false
  for _, c in ipairs(checks) do
    ok, err = pcall(c.fn)
    if not ok then
      out("FAIL - " .. c.name .. ": " .. tostring(err))
      failed = true
      break
    end
    out("ok - " .. c.name)
  end
  if failed then
    vim.cmd("cquit 1")
  else
    out(("all %d checks passed"):format(#checks))
    vim.cmd("qa!")
  end
end

local function start()
  vim.schedule(function()
    local ok, err = pcall(run)
    if not ok then
      out("FAIL - runner: " .. tostring(err))
      vim.cmd("cquit 1")
    end
  end)
end

-- -c commands run before VimEnter. Run after it, from the event loop, as check_lsp.lua does.
if vim.v.vim_did_enter == 1 then
  start()
else
  vim.api.nvim_create_autocmd("VimEnter", { once = true, callback = start })
end
