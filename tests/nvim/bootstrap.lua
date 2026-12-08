-- Installs everything the LazyVim config in nvim/.config/nvim needs: plugins at the commits pinned in
-- lazy-lock.json (Lazy! restore; "sync" would update without the lockfile and rewrite it), every Mason package
-- LazyVim asks for (its own and the debug adapters mason-nvim-dap installs once nvim-dap loads), then every
-- treesitter parser in nvim-treesitter's ensure_installed. mason-lspconfig skips its own ensure_installed when
-- headless, so the package list is rebuilt here the way LazyVim's nvim-lspconfig config does. LazyVim installs
-- parsers asynchronously at startup, and quitting kills a download or compile that is still running, so a
-- session that exits early leaves parsers missing; this script waits for them instead.
--
-- Run from the repo root as `make nvim-bootstrap`, or inside the isolated env (XDG_CONFIG_HOME/nvim linked to
-- nvim/.config/nvim, the XDG data/state/cache dirs and CLAUDE_CONFIG_DIR in a scratch dir):
--
--   nvim --headless --cmd "luafile tests/nvim/bootstrap.lua"
--
-- It must be --cmd, not -c: lazy's startup install of missing plugins (lockfile = true) runs inside init.lua,
-- before any -c command, and ends by rewriting lazy-lock.json from whatever it checked out (a pin that no
-- longer exists upstream becomes the upstream HEAD, a failed clone drops the plugin's line) and caching that
-- copy. --cmd runs before init.lua, so the script can snapshot the real pins first and then run its steps from
-- VimEnter. The plugin step writes the snapshot back, runs `Lazy! restore` against it, compares every pinned
-- plugin's HEAD with its pin, and leaves lazy-lock.json byte-identical to the snapshot whatever happened.
--
-- A plugin in the specs with no line in lazy-lock.json fails the plugin step: lazy's startup install cloned it at
-- the upstream HEAD and wrote its line, which writing the snapshot back removes, so it would otherwise stay
-- unpinned without a trace. Pin it by opening Neovim and running `:Lazy restore` (this script left it installed,
-- so a plain start installs nothing and lazy writes no lockfile), then commit lazy-lock.json. Local (dev or dir)
-- plugins have no pins and are not checked.
--
-- Every step runs even when an earlier one failed. A Mason package that fails to install ends the Mason wait
-- a few seconds after the last install stops, not after the timeout; parsers wait up to 600 s. Exits 0 when
-- everything is present; otherwise prints every failure at the end and exits 1.

local TIMEOUT_MS = 600 * 1000
-- how long nothing may be installing before the Mason wait gives up on what is still missing
local IDLE_GRACE_MS = 5 * 1000

local failures = {} ---@type string[]

local function out(line)
  io.stdout:write(line .. "\n")
  io.stdout:flush()
end

local function record(msg)
  failures[#failures + 1] = msg
  out("FAIL - " .. msg)
end

local function opts_of(plugin)
  return require("lazy.core.plugin").values(require("lazy.core.config").plugins[plugin], "opts", false)
end

local INVOCATION = 'nvim --headless --cmd "luafile tests/nvim/bootstrap.lua"'

local function read_file(path)
  local fd = io.open(path, "rb")
  if not fd then
    return nil
  end
  local data = fd:read("*a")
  fd:close()
  return data
end

-- Writes in place (no rename), so a stow symlink to the repo's lockfile survives.
local function write_file(path, data)
  local fd = io.open(path, "wb")
  if not fd then
    return false
  end
  fd:write(data)
  fd:close()
  return true
end

-- Snapshot of lazy-lock.json, taken before init.lua runs (see the header).
local lockfile = vim.fn.stdpath("config") .. "/lazy-lock.json"
local snapshot = read_file(lockfile)
local pins = {} ---@type table<string, { commit: string }>
if snapshot then
  local ok, decoded = pcall(vim.json.decode, snapshot)
  pins = ok and type(decoded) == "table" and decoded or {}
end

if package.loaded["lazy"] or not snapshot or next(pins) == nil then
  out("FAIL - run this script as: " .. INVOCATION)
  out("        (--cmd, so it runs before init.lua; " .. lockfile .. " must exist and hold pins)")
  vim.cmd("cquit 1")
  return
end

local function restore_lockfile()
  if read_file(lockfile) ~= snapshot and not write_file(lockfile, snapshot) then
    error("could not write " .. lockfile .. " back", 0)
  end
end

-- Lazy! restore records task errors per plugin and skips plugins that are not installed, so it never raises, and
-- it tolerates a failed fetch or checkout. So after it, compare every pinned plugin's HEAD with its pin, fail a
-- non-local plugin that has no pin, and add lazy's own minit.lua tests for a missing or errored plugin.
local function step_plugins()
  -- lazy rewrote the lockfile at startup; put the real pins back and drop its cached copy of them
  restore_lockfile()
  local lock = require("lazy.manage.lock")
  lock._loaded, lock.lock = false, {}

  out("Lazy! restore")
  vim.cmd("Lazy! restore")

  local bad, unpinned = {}, false
  for name, plugin in pairs(require("lazy.core.config").plugins) do
    local pinned = pins[name] and pins[name].commit
    local info = plugin._.installed and require("lazy.manage.git").info(plugin.dir) or nil
    if not plugin._.installed then
      bad[#bad + 1] = name .. " (not installed)"
    elseif not pinned and not plugin._.is_local then
      bad[#bad + 1] = name .. " (not in lazy-lock.json)"
      unpinned = true
    elseif pinned and not (info and info.commit == pinned) then
      bad[#bad + 1] = ("%s (at %s, pinned %s)"):format(name, info and info.commit:sub(1, 7) or "none", pinned:sub(1, 7))
    elseif require("lazy.core.plugin").has_errors(plugin) then
      bad[#bad + 1] = name .. " (task errors)"
    end
  end
  table.sort(bad)
  restore_lockfile()
  if #bad > 0 then
    local msg = "plugins not at their pins: " .. table.concat(bad, ", ")
    if unpinned then
      msg = msg
        .. "; to pin a plugin not in lazy-lock.json, open Neovim and run :Lazy restore so lazy writes its pin,"
        .. " then commit lazy-lock.json"
    end
    error(msg, 0)
  end
end

-- Same selection as LazyVim's nvim-lspconfig config: servers that are enabled, not mason = false, and known
-- to mason-lspconfig.
local function wanted_packages()
  local wanted = {} ---@type table<string, true>
  for _, name in ipairs(opts_of("mason.nvim").ensure_installed or {}) do
    wanted[name] = true
  end
  for _, name in ipairs(opts_of("mason-lspconfig.nvim").ensure_installed or {}) do
    wanted[name] = true
  end

  local to_package = require("mason-lspconfig.mappings").get_mason_map().lspconfig_to_package
  for server, sopts in pairs(opts_of("nvim-lspconfig").servers or {}) do
    sopts = sopts == true and {} or sopts
    if server ~= "*" and sopts and sopts.enabled ~= false and sopts.mason ~= false and to_package[server] then
      wanted[to_package[server]] = true
    end
  end

  -- Debug adapters: mason-nvim-dap installs them only once nvim-dap loads, either from its ensure_installed or,
  -- with automatic_installation (LazyVim's dap.core sets it), for every adapter registered in dap.adapters
  -- (nvim-dap-python's "python"). Both name adapters, which its own table maps to Mason packages ("debugpy").
  if require("lazy.core.config").plugins["mason-nvim-dap.nvim"] then
    require("lazy").load({ plugins = { "nvim-dap" } })
    local dap_opts = opts_of("mason-nvim-dap.nvim")
    local adapters = {} ---@type string[]
    for _, identifier in ipairs(dap_opts.ensure_installed or {}) do
      adapters[#adapters + 1] = require("mason-core.package").Parse(identifier)
    end
    if dap_opts.automatic_installation then
      local auto = dap_opts.automatic_installation
      local excluded = type(auto) == "table" and auto.exclude or {}
      for adapter in pairs(require("dap").adapters) do
        if not vim.tbl_contains(excluded, adapter) then
          adapters[#adapters + 1] = adapter
        end
      end
    end
    local adapter_to_package = require("mason-nvim-dap.mappings.source").nvim_dap_to_package
    for _, adapter in ipairs(adapters) do
      if adapter_to_package[adapter] then
        wanted[adapter_to_package[adapter]] = true
      end
    end
  end
  return vim.tbl_keys(wanted)
end

local function step_mason()
  require("lazy").load({ plugins = { "mason.nvim", "mason-lspconfig.nvim", "nvim-lspconfig" } })

  local registry = require("mason-registry")
  local refreshed, refresh_ok, refresh_err = false, nil, nil
  registry.refresh(function(success, result)
    refreshed, refresh_ok, refresh_err = true, success, result
  end)
  if not vim.wait(TIMEOUT_MS, function()
    return refreshed
  end, 200) then
    error("the Mason registry did not refresh within " .. TIMEOUT_MS / 1000 .. " s", 0)
  elseif not refresh_ok then
    error("Mason registry refresh failed: " .. vim.inspect(refresh_err), 0)
  end

  local packages = wanted_packages()
  table.sort(packages)
  out("Mason packages: " .. table.concat(packages, ", "))

  for _, name in ipairs(packages) do
    local ok, pkg = pcall(registry.get_package, name)
    if ok and not pkg:is_installed() and not pkg:is_installing() then
      pkg:install()
    end
  end

  local function missing()
    return vim.tbl_filter(function(name)
      local ok, pkg = pcall(registry.get_package, name)
      return not (ok and pkg:is_installed())
    end, packages)
  end

  -- Mason's own ensure_installed (run from its config) installs concurrently with the loop above, and quitting
  -- terminates anything still running, so also wait until no package is installing.
  local function installing()
    return #vim.tbl_filter(function(pkg)
      return pkg:is_installing()
    end, registry.get_all_packages())
  end

  -- Done when everything is installed and idle. A failed install never becomes installed, so also stop once
  -- nothing has been installing for the grace period (long enough that the async install kick-off is not
  -- mistaken for the end).
  local idle_since ---@type number?
  vim.wait(TIMEOUT_MS, function()
    if installing() > 0 then
      idle_since = nil
      return false
    end
    if #missing() == 0 then
      return true
    end
    idle_since = idle_since or vim.uv.hrtime()
    return (vim.uv.hrtime() - idle_since) / 1e6 >= IDLE_GRACE_MS
  end, 500)

  local left = missing()
  if #left > 0 then
    error("Mason packages not installed: " .. table.concat(left, ", "), 0)
  end
  out("all " .. #packages .. " Mason packages installed")
end

-- install() skips what is installed and, per language, waits for an install LazyVim's startup already began,
-- so calling it is safe alongside that.
local function step_parsers()
  require("lazy").load({ plugins = { "nvim-treesitter" } })
  local TS = require("nvim-treesitter")
  local langs = vim.deepcopy(opts_of("nvim-treesitter").ensure_installed or {})
  table.sort(langs)
  out("Treesitter parsers: " .. table.concat(langs, ", "))

  local ok, err = pcall(function()
    TS.install(langs, { summary = true }):wait(TIMEOUT_MS)
  end)
  if not ok then
    out("treesitter install raised: " .. tostring(err))
  end

  local have = {}
  for _, lang in ipairs(TS.get_installed("parsers")) do
    have[lang] = true
  end
  local lacking = vim.tbl_filter(function(lang)
    return not have[lang]
  end, langs)
  if #lacking > 0 then
    error("treesitter parsers not installed: " .. table.concat(lacking, ", "), 0)
  end
  out("all " .. #langs .. " treesitter parsers installed")
end

local function run()
  for _, step in ipairs({
    { "plugins", step_plugins },
    { "Mason", step_mason },
    { "treesitter", step_parsers },
  }) do
    local ok, err = pcall(step[2])
    if not ok then
      record(step[1] .. " step: " .. tostring(err))
    end
  end

  local ok, err = pcall(restore_lockfile)
  if not ok then
    record("lockfile: " .. tostring(err))
  end

  if #failures > 0 then
    out(("bootstrap failed, %d problem(s):"):format(#failures))
    for _, msg in ipairs(failures) do
      out("  - " .. msg)
    end
    vim.cmd("cquit 1")
  else
    out("bootstrap complete")
    vim.cmd("qa!")
  end
end

vim.api.nvim_create_autocmd("VimEnter", { once = true, callback = run })
