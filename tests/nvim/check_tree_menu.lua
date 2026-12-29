local STARTUP_TIMEOUT_MS = 10000
local STEP_TIMEOUT_MS = 3000
local SETTLE_MS = 200
local BUTTON_HOLD_MS = 80

local FILE_TREE_MENU = {
  "Open",
  "Open in Vertical Split",
  "Open in Horizontal Split",
  "Open in New Tab",
  "separator",
  "New File",
  "New Folder",
  "Delete",
  "File Details",
  "Rename",
  "Rename Basename",
  "Copy",
  "Cut",
  "Paste",
  "separator",
  "Toggle Hidden",
  "Refresh",
  "Sort by...",
  "Fuzzy Finder",
  "Fuzzy Finder Directory",
  "Fuzzy Sorter",
  "separator",
  "Copy Absolute Path",
  "Copy Relative Path",
  "Open in Terminal",
}

local function out(line)
  io.stdout:write(line .. "\n")
  io.stdout:flush()
end

local function eq(actual, expected)
  if not vim.deep_equal(actual, expected) then
    error(string.format("expected %s, got %s", vim.inspect(expected), vim.inspect(actual)), 0)
  end
end

local function files_in(dir)
  return vim.tbl_filter(function(name)
    return name ~= ".git"
  end, vim.fn.readdir(dir))
end

local function start_nvim()
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir, "p")
  vim.fn.writefile({ "some text" }, dir .. "/doomed.txt")
  for i = 1, 40 do
    vim.fn.writefile({ "some text" }, string.format("%s/file%02d.txt", dir, i))
  end
  vim.fn.system({ "git", "-C", dir, "init", "-q" })
  local channel = vim.fn.jobstart(
    { vim.v.progpath, "--embed", "--headless", "--cmd", "set lines=60 columns=170 shell=/bin/sh" },
    { rpc = true, cwd = dir, env = { XDG_STATE_HOME = vim.fn.tempname() } }
  )
  return { channel = channel, dir = dir }
end

local function is_blocked(nvim)
  return vim.rpcrequest(nvim.channel, "nvim_get_mode").blocking
end

local function run_in(nvim, code, ...)
  if is_blocked(nvim) then
    error("Neovim is stuck waiting for input", 0)
  end
  local result = vim.rpcrequest(nvim.channel, "nvim_exec_lua", code, { ... })
  return result ~= vim.NIL and result or nil
end

local function wait_in(nvim, timeout_ms, what, code, ...)
  local args, result = { ... }, nil
  vim.wait(timeout_ms, function()
    result = not is_blocked(nvim) and run_in(nvim, code, unpack(args))
    return result ~= nil and result ~= false
  end, 20)
  return result or error(string.format("no %s within %d ms", what, timeout_ms), 0)
end

local function mouse(nvim, button, action, at)
  vim.rpcrequest(nvim.channel, "nvim_input_mouse", button, action, "", 0, at.row - 1, at.col - 1)
end

local function point_at(nvim, win, row, col)
  return wait_in(
    nvim,
    STEP_TIMEOUT_MS,
    string.format("window %d under the pointer", win),
    [[
      local win, row, col = ...
      vim.cmd.redraw()
      local at = vim.fn.screenpos(win, row, col)
      vim.api.nvim_input_mouse("move", "", "", 0, at.row - 1, at.col - 1)
      return vim.fn.getmousepos().winid == win and at
    ]],
    win,
    row,
    col
  )
end

local function open_tree(nvim, source)
  wait_in(nvim, STARTUP_TIMEOUT_MS, "startup", "return vim.v.vim_did_enter == 1")
  run_in(
    nvim,
    [[
      local source, dir = ...
      local discord = require("lazy.core.config").plugins["cord.nvim"]
      if discord then
        require("lazy.core.handler").disable(discord)
      end
      vim.g.did_very_lazy = true
      vim.api.nvim_exec_autocmds("User", { pattern = "VeryLazy", modeline = false })
      vim.cmd.edit(dir .. "/doomed.txt")
      require("neo-tree.command").execute({ action = "focus", source = source, dir = dir })
    ]],
    source,
    nvim.dir
  )
  nvim.tree = wait_in(
    nvim,
    STARTUP_TIMEOUT_MS,
    "doomed.txt in the " .. source .. " tree",
    [[
      local path = ...
      local state = require("neo-tree.sources.manager").get_state_for_window()
      for row = 1, state and state.tree and vim.api.nvim_buf_line_count(0) or 0 do
        local node = state.tree:get_node(row)
        if node and node.path == path then
          return { win = vim.api.nvim_get_current_win(), row = row }
        end
      end
    ]],
    nvim.dir .. "/doomed.txt"
  )
end

local function drag(nvim, win, from, to)
  local start, stop = point_at(nvim, win, unpack(from)), point_at(nvim, win, unpack(to))
  mouse(nvim, "left", "press", start)
  vim.wait(SETTLE_MS)
  mouse(nvim, "left", "drag", stop)
  wait_in(nvim, STEP_TIMEOUT_MS, "Visual mode", "return vim.fn.mode() == 'v'")
  mouse(nvim, "left", "release", stop)
end

local function menu_with(nvim, item)
  return wait_in(
    nvim,
    STEP_TIMEOUT_MS,
    "menu with " .. item,
    [[
      for _, win in ipairs(vim.api.nvim_list_wins()) do
        local buf = vim.api.nvim_win_get_buf(win)
        if vim.bo[buf].filetype == "NvMenu" then
          local names = vim.tbl_map(function(item)
            return item.name
          end, require("menu.state").bufs[buf].items)
          if vim.tbl_contains(names, ...) then
            return { win = win, names = names }
          end
        end
      end
    ]],
    item
  )
end

local function open_menu(nvim)
  mouse(nvim, "right", "press", point_at(nvim, nvim.tree.win, nvim.tree.row, 8))
  return menu_with(nvim, "Refresh")
end

local function click_menu(nvim, menu, item)
  local at = point_at(nvim, menu.win, vim.fn.index(menu.names, item) + 1, 4)
  local nudged = { row = at.row, col = at.col + 1 }
  mouse(nvim, "left", "press", at)
  vim.wait(BUTTON_HOLD_MS)
  mouse(nvim, "left", "drag", nudged)
  mouse(nvim, "left", "release", nudged)
end

local function click_item(nvim, name)
  click_menu(nvim, open_menu(nvim), name)
end

local function click_popup_item(nvim, name)
  click_item(nvim, name)
  wait_in(nvim, STEP_TIMEOUT_MS, name .. " popup", "return vim.bo.filetype == 'neo-tree-popup'")
  vim.wait(SETTLE_MS)
end

local function open_terminal_behind_menu(nvim)
  run_in(nvim, "Snacks.terminal.open(nil, { win = { height = 0.85 } })")
  wait_in(nvim, STEP_TIMEOUT_MS, "Terminal mode", "return vim.fn.mode() == 't'")
  run_in(nvim, "vim.api.nvim_set_current_win(...)", nvim.tree.win)
  wait_in(nvim, STEP_TIMEOUT_MS, "Normal mode", "return vim.fn.mode() == 'n'")
end

local function type_into_terminal(nvim)
  click_item(nvim, "Open in Terminal")
  wait_in(nvim, STEP_TIMEOUT_MS, "terminal", "return vim.bo.buftype == 'terminal'")
  vim.wait(SETTLE_MS)
  vim.rpcrequest(nvim.channel, "nvim_input", "touch typed<CR>")
  vim.wait(STEP_TIMEOUT_MS, function()
    return vim.uv.fs_stat(nvim.dir .. "/typed") ~= nil
  end, 20)
  eq(vim.tbl_contains(files_in(nvim.dir), "typed"), true)
end

local function delete_doomed(nvim)
  local before = files_in(nvim.dir)
  click_popup_item(nvim, "Delete")
  vim.rpcrequest(nvim.channel, "nvim_input", "y<CR>")
  vim.wait(STEP_TIMEOUT_MS, function()
    return #files_in(nvim.dir) < #before
  end, 20)
  local left = files_in(nvim.dir)
  local deleted = vim.tbl_filter(function(name)
    return not vim.tbl_contains(left, name)
  end, before)
  eq(deleted, { "doomed.txt" })
end

local function type_into(nvim, name)
  click_popup_item(nvim, name)
  vim.rpcrequest(nvim.channel, "nvim_input", "abc")
  vim.wait(SETTLE_MS)
  eq(vim.trim(run_in(nvim, "return vim.api.nvim_get_current_line()")), "abc")
end

local function sort_by_size(nvim)
  click_item(nvim, "Sort by...")
  click_menu(nvim, menu_with(nvim, "Size"), "Size")
  wait_in(
    nvim,
    STEP_TIMEOUT_MS,
    "tree sorted by size",
    [[
      local state = require("neo-tree.sources.manager").get_state_for_window(...)
      return state.sort and state.sort.label == "Size"
    ]],
    nvim.tree.win
  )
end

local function select_text_after_menu(nvim)
  click_item(nvim, "Refresh")
  vim.wait(SETTLE_MS)
  drag(nvim, run_in(nvim, "return vim.fn.win_getid(vim.fn.winnr('#'))"), { 1, 1 }, { 1, 5 })
end

local function select_text_after_window_command(nvim, keys)
  open_menu(nvim)
  vim.rpcrequest(nvim.channel, "nvim_input", "<C-w>l" .. keys)
  vim.wait(SETTLE_MS)
  drag(nvim, run_in(nvim, "return vim.api.nvim_get_current_win()"), { 1, 1 }, { 1, 5 })
end

local checks = {
  {
    name = "Sort by... applies the order picked in its submenu",
    source = "filesystem",
    run = sort_by_size,
  },
  {
    name = "dragging still selects text once the menu is closed",
    source = "filesystem",
    run = select_text_after_menu,
  },
  {
    name = "dragging still selects text after <C-w>o removes the menu",
    source = "filesystem",
    run = function(nvim)
      select_text_after_window_command(nvim, "<C-w>o")
    end,
  },
  {
    name = "dragging still selects text in a tab opened over the menu",
    source = "filesystem",
    run = function(nvim)
      select_text_after_window_command(nvim, ":tabedit %<CR>")
    end,
  },
  {
    name = "the file tree's menu offers every action",
    source = "filesystem",
    run = function(nvim)
      eq(open_menu(nvim).names, FILE_TREE_MENU)
    end,
  },
  {
    name = "Delete removes the clicked file while text is selected in the editor",
    source = "filesystem",
    run = function(nvim)
      local editor = run_in(nvim, "return vim.fn.win_getid(vim.fn.winnr('#'))")
      drag(nvim, editor, { 1, 1 }, { 1, 5 })
      delete_doomed(nvim)
    end,
  },
  {
    name = "Delete removes the clicked file while other tree rows are selected",
    source = "filesystem",
    run = function(nvim)
      drag(nvim, nvim.tree.win, { nvim.tree.row + 1, 8 }, { nvim.tree.row + 3, 8 })
      delete_doomed(nvim)
    end,
  },
  {
    name = "Delete removes the clicked file with a terminal behind the menu",
    source = "filesystem",
    run = function(nvim)
      open_terminal_behind_menu(nvim)
      delete_doomed(nvim)
    end,
  },
  {
    name = "Fuzzy Finder opens ready to type with a terminal behind the menu",
    source = "filesystem",
    run = function(nvim)
      open_terminal_behind_menu(nvim)
      type_into(nvim, "Fuzzy Finder")
    end,
  },
  {
    name = "Open in Terminal opens ready to type",
    source = "filesystem",
    run = type_into_terminal,
  },
  {
    name = "Open in Terminal opens ready to type with a terminal behind the menu",
    source = "filesystem",
    run = function(nvim)
      open_terminal_behind_menu(nvim)
      type_into_terminal(nvim)
    end,
  },
}
for _, source in ipairs({ "filesystem", "buffers", "git_status" }) do
  table.insert(checks, {
    name = string.format("Delete removes only the clicked file in the %s tree", source),
    source = source,
    run = delete_doomed,
  })
end
for _, name in ipairs({ "Fuzzy Finder", "Fuzzy Finder Directory", "Fuzzy Sorter" }) do
  table.insert(checks, {
    name = name .. " opens ready to type",
    source = "filesystem",
    run = function(nvim)
      type_into(nvim, name)
    end,
  })
end

local function run()
  local claude_dir = vim.env.CLAUDE_CONFIG_DIR
  if not claude_dir or claude_dir == "" or vim.fs.normalize(claude_dir) == vim.fs.normalize("~/.claude") then
    error("set CLAUDE_CONFIG_DIR to a throwaway folder", 0)
  end
  vim.env.HERDR_PANE_ID = nil
  for _, check in ipairs(checks) do
    check.nvim = start_nvim()
  end
  local failed = 0
  for _, check in ipairs(checks) do
    local ok, err = pcall(function()
      open_tree(check.nvim, check.source)
      check.run(check.nvim)
    end)
    vim.fn.jobstop(check.nvim.channel)
    failed = failed + (ok and 0 or 1)
    out(ok and "ok - " .. check.name or string.format("FAIL - %s: %s", check.name, err))
  end
  return failed
end

local ok, result = pcall(run)
if ok and result == 0 then
  out(string.format("all %d checks passed", #checks))
  vim.cmd("qa!")
else
  out(ok and result .. " checks failed" or "FAIL - setup: " .. tostring(result))
  vim.cmd("cquit 1")
end
