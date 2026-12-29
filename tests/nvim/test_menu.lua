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

-- Each method-gated LSP item and the method a client must support for it to show. Format Document is not
-- gated: it goes through LazyVim.format/conform, so it shows whenever a client is attached.
local GATED = {
  { "Go to Definition", "textDocument/definition" },
  { "Go to Implementation", "textDocument/implementation" },
  { "Go to Type Definition", "textDocument/typeDefinition" },
  { "Find References", "textDocument/references" },
  { "Rename Symbol", "textDocument/rename" },
  { "Code Actions", "textDocument/codeAction" },
}
local FULL = {}
for _, gated in ipairs(GATED) do
  FULL[gated[2]] = true
end

local CTXS = {
  { has_lsp = true, visual = false, supports = FULL },
  { has_lsp = false, visual = false },
  { has_lsp = false, visual = true },
  { has_lsp = true, visual = true, supports = FULL },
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

test("lsp buffer supporting every method, normal mode: LSP actions, separator, Paste, separator, Add File", function()
  eq(names(M.items({ has_lsp = true, visual = false, supports = FULL })), {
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
  eq(names(M.items({ has_lsp = false, visual = false })), { "Paste", "separator", "Add File to Claude" }, "item names")
end)

test("no lsp, visual mode: Send Selection to Claude, Cut, Copy come before Paste", function()
  eq(
    names(M.items({ has_lsp = false, visual = true })),
    { "Send Selection to Claude", "Cut", "Copy", "Paste", "separator", "Add File to Claude" },
    "item names"
  )
end)

test("lsp buffer, visual mode: the LSP group and its separator come before the selection items", function()
  eq(names(M.items({ has_lsp = true, visual = true, supports = FULL })), {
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

local function fake_tree(commands, mappings)
  local state = { winid = vim.api.nvim_get_current_win(), commands = {}, resolved_mappings = {}, ran = {} }
  for _, command in ipairs(commands) do
    state.commands[command] = function(received)
      table.insert(state.ran, { command = command, own_state = received == state, config = received.config })
    end
  end
  for key, text in pairs(mappings or {}) do
    state.resolved_mappings[key] = { text = text }
  end
  return state
end

local function run_item(item)
  item.cmd()
  vim.wait(20)
  vim.api.nvim_feedkeys("", "x", false)
end

test("neo-tree: Delete runs neo-tree's delete command on the clicked tree's state", function()
  local tree = fake_tree({ "delete" })
  run_item(by_name(M.items({ tree = tree })).Delete)
  eq(tree.ran, { { command = "delete", own_state = true, config = {} } }, "commands run")
end)

test("neo-tree: an item runs as key input, not inside a scheduled callback", function()
  local tree = fake_tree({ "fuzzy_finder" })
  by_name(M.items({ tree = tree }))["Fuzzy Finder"].cmd()
  vim.wait(20)
  eq(#tree.ran, 0, "commands run before the typeahead is read")
  vim.api.nvim_feedkeys("", "x", false)
  eq(#tree.ran, 1, "commands run once it is read")
end)

test("neo-tree: Rename and Rename Basename run different commands", function()
  local tree = fake_tree({ "rename", "rename_basename" })
  local items = by_name(M.items({ tree = tree }))
  run_item(items["Rename"])
  run_item(items["Rename Basename"])
  eq({ tree.ran[1].command, tree.ran[2].command }, { "rename", "rename_basename" }, "commands run")
end)

test("neo-tree: an item shows only when the clicked source has its command", function()
  local with = by_name(M.items({ tree = fake_tree({ "refresh", "toggle_hidden", "fuzzy_finder" }) }))
  local without = by_name(M.items({ tree = fake_tree({ "refresh" }) }))
  eq({ with["Toggle Hidden"] ~= nil, with["Fuzzy Finder"] ~= nil }, { true, true }, "source with the commands")
  eq({ without["Toggle Hidden"], without["Fuzzy Finder"] }, {}, "source without the commands")
  assert(without.Refresh, "Refresh missing from the source that has it")
end)

test("neo-tree: rtxt is the shortest key the clicked source maps to the command", function()
  local tree = fake_tree({ "open", "delete" }, { ["<cr>"] = "open", l = "open", d = "buffer_delete" })
  local items = by_name(M.items({ tree = tree }))
  eq(items.Open.rtxt, "l", "Open rtxt")
  eq(items.Delete.rtxt, nil, "Delete rtxt where d deletes the buffer instead")
end)

test("neo-tree: the menu is the tree's own, with none of the editing items", function()
  local items = by_name(M.items({ tree = fake_tree({ "open" }), has_lsp = true, visual = true, supports = FULL }))
  eq({ items["Paste"], items["Go to Definition"], items["Add File to Claude"] }, {}, "editing items")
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
  local items = by_name(M.items({ has_lsp = true, visual = true, supports = FULL }))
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
  M.items({ tree = fake_tree({ "delete" }) })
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
    local items = by_name(M.items({ has_lsp = true, visual = false, supports = FULL }))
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

-- LSP items gated on what the attached clients support

local NON_LSP = { "Paste", "separator", "Add File to Claude" }

test("a client without textDocument/implementation (pyright) drops Go to Implementation, rest in order", function()
  local supports = vim.deepcopy(FULL)
  supports["textDocument/implementation"] = nil
  eq(names(M.items({ has_lsp = true, visual = false, supports = supports })), {
    "Go to Definition",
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

test("each gated LSP item shows exactly when its own method is supported", function()
  local bad = {}
  for _, gated in ipairs(GATED) do
    local got = names(M.items({ has_lsp = true, visual = false, supports = { [gated[2]] = true } }))
    local want = vim.list_extend({ gated[1], "Format Document", "separator" }, NON_LSP)
    if not vim.deep_equal(got, want) then
      table.insert(bad, ("only %s: expected %s, got %s"):format(gated[2], vim.inspect(want), vim.inspect(got)))
    end
  end
  eq(bad, {}, "method-to-item mismatches")
end)

test("has_lsp with an empty supports set shows only Format Document from the LSP block", function()
  eq(
    names(M.items({ has_lsp = true, visual = false, supports = {} })),
    vim.list_extend({ "Format Document", "separator" }, NON_LSP),
    "item names"
  )
end)

test("has_lsp with supports nil behaves like an empty supports set", function()
  eq(
    names(M.items({ has_lsp = true, visual = false, supports = nil })),
    vim.list_extend({ "Format Document", "separator" }, NON_LSP),
    "item names"
  )
end)

test("has_lsp false shows no LSP items even with every method in supports", function()
  eq(names(M.items({ has_lsp = false, visual = false, supports = FULL })), NON_LSP, "normal mode")
  eq(
    names(M.items({ has_lsp = false, visual = true, supports = FULL })),
    { "Send Selection to Claude", "Cut", "Copy", "Paste", "separator", "Add File to Claude" },
    "visual mode"
  )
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
    local paste = by_name(M.items({ has_lsp = false, visual = false })).Paste
    assert(paste, "Paste: item missing from the normal menu")
    paste.cmd()
    eq(
      vim.api.nvim_buf_get_lines(buf, 0, -1, false),
      { "line1", "line2", "line3", "pasted", "line4", "line5" },
      "buffer after Paste"
    )
  end)
end)

test("open_at_mouse offers the LSP items that any attached client supports (the union)", function()
  -- Two clients with disjoint support. Only supports_method is answered; the call itself is not checked.
  local function client(id, methods)
    return {
      id = id,
      name = "fake-" .. id,
      stop = function() end,
      supports_method = function(_, method)
        return methods[method] == true
      end,
    }
  end
  local a = client(1, { ["textDocument/definition"] = true, ["textDocument/references"] = true })
  local b = client(2, { ["textDocument/implementation"] = true })
  local saved_get_clients = vim.lsp.get_clients
  vim.lsp.get_clients = function()
    return { a, b }
  end
  local ok, err = pcall(in_scratch_buffer, function(buf)
    right_click_selection(buf, nil)
    eq(names(opened[1].items), {
      "Go to Definition",
      "Go to Implementation",
      "Find References",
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
  vim.lsp.get_clients = saved_get_clients
  if not ok then
    error(err, 0)
  end
end)

if failed > 0 then
  os.exit(1)
end
