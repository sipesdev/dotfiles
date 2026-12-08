-- Tests for user.menu: the right-click menu's item list. Building it is pure: the plugins it drives
-- (snacks, nvzone/menu, claudecode) are reached only inside the item closures. The open_at_mouse tests
-- drive the visual-mode right-click path against a stub menu and an in-memory clipboard.
--
-- Run from the repo root: nvim --clean -l tests/nvim/test_menu.lua
package.path = "nvim/.config/nvim/lua/?.lua;" .. package.path

-- Under --clean none of these plugins exist, so a build-time require would only fail as
-- module-not-found. Stubbing them makes such a require succeed and show up in package.loaded,
-- which is what the purity test checks. The menu stub records every open(items, opts).
local PLUGINS = { "snacks", "menu", "menu.utils", "claudecode" }
local snacks = { picker = {} }
local opened = {}
package.preload.snacks = function()
  return snacks
end
package.preload.menu = function()
  return {
    open = function(items, opts)
      table.insert(opened, { items = items, opts = opts })
    end,
  }
end
package.preload["menu.utils"] = function()
  return { delete_old_menus = function() end }
end
package.preload.claudecode = function()
  return {}
end

-- In-memory "+" and "*" registers, so Cut/Copy/Paste never reach the desktop clipboard (wl-copy).
local clipboard = {}
vim.g.clipboard = {
  name = "test-memory",
  copy = {
    ["+"] = function(lines, regtype)
      clipboard["+"] = { lines, regtype }
    end,
    ["*"] = function(lines, regtype)
      clipboard["*"] = { lines, regtype }
    end,
  },
  paste = {
    ["+"] = function()
      return clipboard["+"] or { {}, "v" }
    end,
    ["*"] = function()
      return clipboard["*"] or { {}, "v" }
    end,
  },
  cache_enabled = 0,
}

local failed = 0
local function test(name, fn)
  local ok, err = pcall(fn)
  if not ok then
    failed = failed + 1
    io.stderr:write(("FAIL: %s\n  %s\n"):format(name, tostring(err)))
  end
end

local function eq(actual, expected, what)
  assert(
    vim.deep_equal(actual, expected),
    ("%s: expected %s, got %s"):format(what, vim.inspect(expected), vim.inspect(actual))
  )
end

local function loaded_plugins()
  local loaded = {}
  for _, name in ipairs(PLUGINS) do
    if package.loaded[name] ~= nil then
      table.insert(loaded, name)
    end
  end
  return loaded
end

local ok, M = pcall(require, "user.menu")
if not ok then
  io.stderr:write(("FAIL: require('user.menu') loads\n  %s\n"):format(tostring(M)))
  os.exit(1)
end
local loaded_by_require = loaded_plugins()

local CTXS = {
  { ft = "lua", has_lsp = true, visual = false },
  { ft = "lua", has_lsp = false, visual = false },
  { ft = "lua", has_lsp = false, visual = true },
  { ft = "lua", has_lsp = true, visual = true },
}

local function names(items)
  assert(type(items) == "table", ("items() should return a list, got %s"):format(vim.inspect(items)))
  return vim.tbl_map(function(item)
    return item.name
  end, items)
end

local function by_name(items)
  local map = {}
  for _, item in ipairs(items) do
    map[item.name] = item
  end
  return map
end

test("lsp buffer, normal mode: LSP actions, separator, Paste, separator, Add File to Claude", function()
  eq(names(M.items({ ft = "lua", has_lsp = true, visual = false })), {
    "Go to Definition",
    "Go to Implementation",
    "Go to Type Definition",
    "Find References",
    "Rename Symbol",
    "Code Actions",
    "Format Document",
    "separator",
    "Paste",
    "separator",
    "Add File to Claude",
  }, "item names")
end)

test("no lsp, normal mode: only Paste, separator, Add File to Claude", function()
  eq(
    names(M.items({ ft = "lua", has_lsp = false, visual = false })),
    { "Paste", "separator", "Add File to Claude" },
    "item names"
  )
end)

test("no lsp, visual mode: Send Selection to Claude, Cut, Copy come before Paste", function()
  eq(
    names(M.items({ ft = "lua", has_lsp = false, visual = true })),
    { "Send Selection to Claude", "Cut", "Copy", "Paste", "separator", "Add File to Claude" },
    "item names"
  )
end)

test("lsp buffer, visual mode: the LSP group and its separator come before the selection items", function()
  eq(names(M.items({ ft = "lua", has_lsp = true, visual = true })), {
    "Go to Definition",
    "Go to Implementation",
    "Go to Type Definition",
    "Find References",
    "Rename Symbol",
    "Code Actions",
    "Format Document",
    "separator",
    "Send Selection to Claude",
    "Cut",
    "Copy",
    "Paste",
    "separator",
    "Add File to Claude",
  }, "item names")
end)

test('neo-tree filetype returns the built-in "neo-tree" menu whatever has_lsp and visual are', function()
  eq(M.items({ ft = "neo-tree", has_lsp = false, visual = false }), "neo-tree", "has_lsp=false visual=false")
  eq(M.items({ ft = "neo-tree", has_lsp = true, visual = true }), "neo-tree", "has_lsp=true visual=true")
end)

test("every non-separator item has a function cmd", function()
  local bad = {}
  for _, ctx in ipairs(CTXS) do
    for _, item in ipairs(M.items(ctx)) do
      if item.name ~= "separator" and type(item.cmd) ~= "function" then
        table.insert(bad, ("%s (has_lsp=%s visual=%s): %s"):format(item.name, ctx.has_lsp, ctx.visual, type(item.cmd)))
      end
    end
  end
  eq(bad, {}, "items whose cmd is not a function")
end)

test("rtxt shows the keymap of each LSP and Claude item", function()
  local items = by_name(M.items({ ft = "lua", has_lsp = true, visual = true }))
  local expected = {
    { "Go to Definition", "gd" },
    { "Go to Implementation", "gI" },
    { "Go to Type Definition", "gy" },
    { "Find References", "gr" },
    { "Rename Symbol", "<leader>cr" },
    { "Code Actions", "<leader>ca" },
    { "Format Document", "<leader>cf" },
    { "Send Selection to Claude", "<leader>as" },
    { "Add File to Claude", "<leader>ab" },
  }
  local bad = {}
  for _, case in ipairs(expected) do
    local rtxt = items[case[1]] and items[case[1]].rtxt
    if rtxt ~= case[2] then
      table.insert(bad, ("%s: expected %q, got %s"):format(case[1], case[2], vim.inspect(rtxt)))
    end
  end
  eq(bad, {}, "rtxt mismatches")
end)

test("loading user.menu and building every menu requires none of snacks, menu, claudecode", function()
  eq(loaded_by_require, {}, "plugins loaded by require('user.menu')")
  for _, ctx in ipairs(CTXS) do
    M.items(ctx)
  end
  M.items({ ft = "neo-tree", has_lsp = true, visual = true })
  eq(loaded_plugins(), {}, "plugins loaded by items()")
  eq(package.loaded.snacks, nil, "package.loaded.snacks")
  eq(package.loaded.menu, nil, "package.loaded.menu")
end)

test("LSP items call the Snacks pickers, vim.lsp.buf.rename and LazyVim.format", function()
  local calls = {}
  local function record(name)
    return function()
      table.insert(calls, name)
    end
  end
  local saved = { Snacks = _G.Snacks, LazyVim = _G.LazyVim, rename = vim.lsp.buf.rename }
  -- Stubbed before the list is built, so a cmd that is the function itself (not a wrapper) is caught too.
  snacks.picker = {
    lsp_definitions = record("Snacks.picker.lsp_definitions"),
    lsp_implementations = record("Snacks.picker.lsp_implementations"),
    lsp_type_definitions = record("Snacks.picker.lsp_type_definitions"),
    lsp_references = record("Snacks.picker.lsp_references"),
  }
  _G.Snacks = snacks
  _G.LazyVim = { format = record("LazyVim.format") }
  vim.lsp.buf.rename = record("vim.lsp.buf.rename")

  local ok, err = pcall(function()
    local items = by_name(M.items({ ft = "lua", has_lsp = true, visual = false }))
    for _, case in ipairs({
      { "Go to Definition", "Snacks.picker.lsp_definitions" },
      { "Go to Implementation", "Snacks.picker.lsp_implementations" },
      { "Go to Type Definition", "Snacks.picker.lsp_type_definitions" },
      { "Find References", "Snacks.picker.lsp_references" },
      { "Rename Symbol", "vim.lsp.buf.rename" },
      { "Format Document", "LazyVim.format" },
    }) do
      assert(items[case[1]], case[1] .. ": item missing")
      calls = {}
      items[case[1]].cmd()
      eq(calls, { case[2] }, case[1] .. " cmd calls")
    end
  end)

  _G.Snacks, _G.LazyVim, vim.lsp.buf.rename = saved.Snacks, saved.LazyVim, saved.rename
  snacks.picker = {}
  for _, name in ipairs(PLUGINS) do
    package.loaded[name] = nil
  end
  if not ok then
    error(err, 0)
  end
end)

-- open_at_mouse(true): the visual-mode right-click path

local LINES = { "line1", "line2", "line3", "line4", "line5" }

-- Runs fn(buf) in a fresh scratch buffer holding LINES, with getmousepos() pointing at the current window.
-- The stub menu's record, package.loaded, the clipboard and getmousepos are reset afterwards.
local function in_scratch_buffer(fn)
  local buf = vim.api.nvim_create_buf(false, true)
  local saved_getmousepos = vim.fn.getmousepos
  local ok, err = pcall(function()
    vim.api.nvim_set_current_buf(buf)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, LINES)
    vim.fn.getmousepos = function()
      local win = vim.api.nvim_get_current_win()
      return { winid = win, winrow = 1, wincol = 1, line = 1, column = 1, screenrow = 1, screencol = 1 }
    end
    fn(buf)
  end)
  vim.fn.getmousepos = saved_getmousepos
  opened = {}
  clipboard["+"], clipboard["*"] = nil, nil
  for _, name in ipairs(PLUGINS) do
    package.loaded[name] = nil
  end
  vim.api.nvim_buf_delete(buf, { force = true })
  if not ok then
    error(err, 0)
  end
end

-- What a right-click on a selection does. Earlier selection: line 5, ended, so it is the previous visual
-- area that `gv` from inside Visual mode would swap to. Current selection: lines 1-2 linewise, still in
-- Visual mode when an x-mode mapping (like the plugin's <RightMouse>) calls open_at_mouse(true). The
-- named item's cmd then runs straight away, the way nvzone/menu runs it on a click. Returns the mode and
-- the '< '> rows right after open_at_mouse, and the buffer lines after the cmd.
local function right_click_selection(buf, item_name)
  local seen, inner_err = {}, nil
  vim.cmd("normal! 5GV\27")
  vim.keymap.set("x", "<Plug>(test-context-menu)", function()
    local ok, err = pcall(function()
      M.open_at_mouse(true)
      seen.mode = vim.api.nvim_get_mode().mode
      seen.marks = { vim.api.nvim_buf_get_mark(buf, "<")[1], vim.api.nvim_buf_get_mark(buf, ">")[1] }
      eq(#opened, 1, "menu.open calls")
      eq(opened[1].opts, { mouse = true }, "menu.open opts")
      if item_name then
        local item = by_name(opened[1].items)[item_name]
        assert(item, item_name .. ": item missing from the visual menu")
        item.cmd()
      end
    end)
    if not ok then
      inner_err = err
    end
  end, { buffer = buf })
  vim.api.nvim_feedkeys(vim.keycode("1GVj<Plug>(test-context-menu)"), "x", false)
  vim.cmd("normal! \27")
  if inner_err then
    error(inner_err, 0)
  end
  assert(seen.mode, "the x-mode mapping never ran: no Visual selection on lines 1-2")
  seen.lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  return seen
end

test("open_at_mouse(true) leaves Visual mode with '< and '> on the current selection", function()
  in_scratch_buffer(function(buf)
    local seen = right_click_selection(buf, nil)
    assert(
      not vim.tbl_contains({ "v", "V", "\22" }, seen.mode:sub(1, 1)),
      ("mode after open_at_mouse(true): expected to have left Visual mode, got %q"):format(seen.mode)
    )
    eq(seen.marks, { 1, 2 }, "'< and '> rows after open_at_mouse(true)")
  end)
end)

test("visual menu Copy yanks the current selection into +, not the previous visual area", function()
  in_scratch_buffer(function(buf)
    local seen = right_click_selection(buf, "Copy")
    eq(vim.fn.getreg("+"), "line1\nline2\n", "+ register")
    eq(vim.fn.getregtype("+"), "V", "+ register type")
    eq(seen.lines, LINES, "buffer after Copy")
  end)
end)

test("visual menu Cut deletes the current selection into +, not the previous visual area", function()
  in_scratch_buffer(function(buf)
    local seen = right_click_selection(buf, "Cut")
    eq(seen.lines, { "line3", "line4", "line5" }, "buffer after Cut")
    eq(vim.fn.getreg("+"), "line1\nline2\n", "+ register")
  end)
end)

test("visual menu Paste replaces the current selection with the + register", function()
  in_scratch_buffer(function(buf)
    vim.fn.setreg("+", { "pasted" }, "V")
    local seen = right_click_selection(buf, "Paste")
    eq(seen.lines, { "pasted", "line3", "line4", "line5" }, "buffer after Paste")
  end)
end)

test("normal menu Paste puts the + register below the cursor line and leaves the last selection alone", function()
  in_scratch_buffer(function(buf)
    vim.fn.setreg("+", { "pasted" }, "V")
    vim.cmd("normal! 1GVj\27")
    vim.api.nvim_win_set_cursor(0, { 3, 0 })
    local paste = by_name(M.items({ ft = "lua", has_lsp = false, visual = false })).Paste
    assert(paste, "Paste: item missing from the normal menu")
    paste.cmd()
    eq(
      vim.api.nvim_buf_get_lines(buf, 0, -1, false),
      { "line1", "line2", "line3", "pasted", "line4", "line5" },
      "buffer after Paste"
    )
  end)
end)

if failed > 0 then
  os.exit(1)
end
