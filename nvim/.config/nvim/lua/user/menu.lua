-- luacheck: globals Snacks LazyVim
-- Right-click menu: the item list is built from plain data and closures, so building it needs none of
-- snacks, nvzone/menu or claudecode; they are reached only when an item runs or the menu opens.
local M = {}

local function separator()
  return { name = "separator" }
end

-- The methods behind the gated LSP items; open_at_mouse probes only these.
local GATED_METHODS = {
  "textDocument/definition",
  "textDocument/implementation",
  "textDocument/typeDefinition",
  "textDocument/references",
  "textDocument/rename",
  "textDocument/codeAction",
}

---@alias user.TreeAction { [1]: string, [2]: string|user.TreeAction[], hl?: string } label, neo-tree command or submenu

-- nvzone/menu's own tree menu calls commands neo-tree lacks.
---@type user.TreeAction[][]
local TREE_GROUPS = {
  {
    { "Open", "open" },
    { "Open in Vertical Split", "open_vsplit" },
    { "Open in Horizontal Split", "open_split" },
    { "Open in New Tab", "open_tabnew" },
  },
  {
    { "New File", "add" },
    { "New Folder", "add_directory" },
    { "Delete", "delete", hl = "ExRed" },
    { "File Details", "show_file_details" },
    { "Rename", "rename" },
    { "Rename Basename", "rename_basename" },
    { "Copy", "copy_to_clipboard" },
    { "Cut", "cut_to_clipboard" },
    { "Paste", "paste_from_clipboard" },
  },
  {
    { "Toggle Hidden", "toggle_hidden" },
    { "Refresh", "refresh" },
    {
      "Sort by...",
      {
        { "Created Date", "order_by_created" },
        { "Diagnostic Severity", "order_by_diagnostics" },
        { "Git Status", "order_by_git_status" },
        { "Modified Date", "order_by_modified" },
        { "Name", "order_by_name" },
        { "Size", "order_by_size" },
        { "Type", "order_by_type" },
      },
    },
    { "Fuzzy Finder", "fuzzy_finder" },
    { "Fuzzy Finder Directory", "fuzzy_finder_directory" },
    { "Fuzzy Sorter", "fuzzy_sorter" },
  },
}

local function shortest_keys(state)
  local keys = {}
  for key, mapping in vim.spairs(state.resolved_mappings) do
    local shown = keys[mapping.text]
    if not shown or #key < #shown then
      keys[mapping.text] = key
    end
  end
  return keys
end

-- neo-tree's fuzzy popups only start in Insert mode when a key opens them, not a scheduled callback.
local function as_keypress(state, run)
  return vim.schedule_wrap(function()
    vim.api.nvim_set_current_win(state.winid)
    vim.keymap.set("n", "<Plug>(tree-menu-action)", run)
    vim.api.nvim_feedkeys(vim.keycode("<Plug>(tree-menu-action)"), "m", false)
  end)
end

local function tree_actions(state, keys, entries)
  local items = {}
  for _, entry in ipairs(entries) do
    local label, command = entry[1], entry[2]
    if type(command) == "table" then
      table.insert(items, { name = label, items = tree_actions(state, keys, command) })
    elseif state.commands[command] then
      local function run()
        state.config = {}
        state.commands[command](state)
      end
      table.insert(items, { name = label, rtxt = keys[command], hl = entry.hl, cmd = as_keypress(state, run) })
    end
  end
  return items
end

local function path_action(state, name, run, hl)
  local function run_on_path()
    local node = state.tree:get_node()
    if node.type ~= "message" then
      run(node.path)
    end
  end
  return { name = name, hl = hl, cmd = as_keypress(state, run_on_path) }
end

local function copy_as(modifiers)
  return function(path)
    local text = vim.fn.fnamemodify(path, modifiers)
    vim.fn.setreg('"', text)
    vim.fn.setreg("+", text)
  end
end

local function open_terminal(path)
  local dir = vim.fn.isdirectory(path) == 1 and path or vim.fs.dirname(path)
  Snacks.terminal.open(nil, { cwd = dir })
end

local function tree_items(state)
  local keys, items = shortest_keys(state), {}
  for _, group in ipairs(TREE_GROUPS) do
    vim.list_extend(items, tree_actions(state, keys, group))
    table.insert(items, separator())
  end
  table.insert(items, path_action(state, "Copy Absolute Path", copy_as(":p")))
  table.insert(items, path_action(state, "Copy Relative Path", copy_as(":~:.")))
  table.insert(items, path_action(state, "Open in Terminal", open_terminal, "ExBlue"))
  return items
end

-- ctx = { tree = table|nil, has_lsp = boolean, visual = boolean, supports = table|nil }, tree being the clicked
-- neo-tree window's state (nil = not a tree) and supports a set of the LSP methods some attached client supports
-- (nil = none). Returns a list of { name, cmd, rtxt } / separator items.
function M.items(ctx)
  if ctx.tree then
    return tree_items(ctx.tree)
  end

  local items = {}
  local function add(name, rtxt, cmd)
    table.insert(items, { name = name, cmd = cmd, rtxt = rtxt })
  end

  if ctx.has_lsp then
    local supports = ctx.supports or {}
    -- Each method-gated item shows only when an attached client supports its method.
    local function add_gated(method, name, rtxt, cmd)
      if supports[method] then
        add(name, rtxt, cmd)
      end
    end

    add_gated("textDocument/definition", "Go to Definition", "gd", function()
      Snacks.picker.lsp_definitions()
    end)
    add_gated("textDocument/implementation", "Go to Implementation", "gI", function()
      Snacks.picker.lsp_implementations()
    end)
    add_gated("textDocument/typeDefinition", "Go to Type Definition", "gy", function()
      Snacks.picker.lsp_type_definitions()
    end)
    add_gated("textDocument/references", "Find References", "gr", function()
      Snacks.picker.lsp_references()
    end)
    add_gated("textDocument/rename", "Rename Symbol", "<leader>cr", function()
      vim.lsp.buf.rename()
    end)
    add_gated("textDocument/codeAction", "Code Actions", "<leader>ca", function()
      vim.lsp.buf.code_action()
    end)
    -- Not method-gated: LazyVim.format also formats through conform.
    add("Format Document", "<leader>cf", function()
      LazyVim.format({ force = true })
    end)
    table.insert(items, separator())
  end

  if ctx.visual then
    add("Send Selection to Claude", "<leader>as", function()
      vim.cmd("'<,'>ClaudeCodeSend")
    end)
    add("Cut", nil, function()
      vim.cmd('normal! gv"+d')
    end)
    add("Copy", nil, function()
      vim.cmd('normal! gv"+y')
    end)
  end

  add("Paste", nil, function()
    -- In the visual menu, replace the selection (gv re-selects it); otherwise put below the cursor.
    vim.cmd(ctx.visual and 'normal! gv"+p' or 'normal! "+p')
  end)
  table.insert(items, separator())
  add("Add File to Claude", "<leader>ab", function()
    vim.cmd("ClaudeCodeAdd %")
  end)

  return items
end

-- The gated LSP methods that any client attached to buf supports, as a set.
local function supported_methods(buf)
  local supports = {}
  for _, method in ipairs(GATED_METHODS) do
    for _, client in ipairs(vim.lsp.get_clients({ bufnr = buf })) do
      if client:supports_method(method, buf) then
        supports[method] = true
        break
      end
    end
  end
  return supports
end

-- nvzone/menu acts on button press, so the drag and release of that click would reach the window behind the menu.
local function discard_rest_of_menu_click()
  local press, drag, release = vim.keycode("<LeftMouse>"), vim.keycode("<LeftDrag>"), vim.keycode("<LeftRelease>")
  local listener = vim.api.nvim_create_namespace("user_menu_click")
  local pressed_on_menu = false
  vim.on_key(function(key, typed)
    if typed == press then
      local win = vim.fn.getmousepos().winid
      pressed_on_menu = vim.bo[vim.api.nvim_win_get_buf(win)].filetype == "NvMenu"
      if not pressed_on_menu then
        vim.on_key(nil, listener)
      end
    elseif pressed_on_menu and (key == drag or key == release) then
      pressed_on_menu = key == drag
      return ""
    end
  end, listener)
end

-- Opens the menu at the mouse. Normal mode first moves the cursor to the click; visual mode leaves Visual
-- mode instead, which sets '< and '> to the selection so Send/Cut/Copy (and their gv) see it. A click on a tree
-- always moves the cursor: the tree's items act on the file under it.
function M.open_at_mouse(visual)
  require("menu.utils").delete_old_menus()

  local win = vim.fn.getmousepos().winid
  local buf = vim.api.nvim_win_get_buf(win)
  local on_tree = vim.bo[buf].filetype == "neo-tree"
  if visual then
    vim.cmd.normal({ vim.keycode("<Esc>"), bang = true })
  end
  if on_tree or not visual then
    vim.cmd([[exec "normal! \<RightMouse>"]])
  end

  local ctx = {
    tree = on_tree and require("neo-tree.sources.manager").get_state_for_window(win) or nil,
    has_lsp = #vim.lsp.get_clients({ bufnr = buf }) > 0,
    visual = visual,
    supports = supported_methods(buf),
  }
  require("menu").open(M.items(ctx), { mouse = true })
  discard_rest_of_menu_click()
end

return M
