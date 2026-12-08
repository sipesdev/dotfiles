-- Tests for user.menu: the right-click menu's item list. Building it is pure: the plugins it drives
-- (snacks, nvzone/menu, claudecode) are reached only inside the item closures.
--
-- Run from the repo root: nvim --clean -l tests/nvim/test_menu.lua
package.path = "nvim/.config/nvim/lua/?.lua;" .. package.path

-- Under --clean none of these plugins exist, so a build-time require would only fail as
-- module-not-found. Stubbing them makes such a require succeed and show up in package.loaded,
-- which is what the purity test checks.
local PLUGINS = { "snacks", "menu", "menu.utils", "claudecode" }
local snacks = { picker = {} }
package.preload.snacks = function()
  return snacks
end
package.preload.menu = function()
  return { open = function() end }
end
package.preload["menu.utils"] = function()
  return { delete_old_menus = function() end }
end
package.preload.claudecode = function()
  return {}
end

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

if failed > 0 then
  os.exit(1)
end
