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

-- ctx = { ft = string, has_lsp = boolean, visual = boolean, supports = table|nil }, supports being a set of
-- the LSP methods some attached client supports (nil = none). Returns nvzone/menu's built-in tree menu
-- name for neo-tree, else a list of { name, cmd, rtxt } / separator items.
function M.items(ctx)
  if ctx.ft == "neo-tree" then
    return "neo-tree"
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

-- Opens the menu at the mouse. Normal mode first moves the cursor to the click; visual mode leaves Visual
-- mode instead, which sets '< and '> to the selection so Send/Cut/Copy (and their gv) see it.
function M.open_at_mouse(visual)
  require("menu.utils").delete_old_menus()

  if visual then
    vim.cmd.normal({ vim.keycode("<Esc>"), bang = true })
  else
    vim.cmd([[exec "normal! \<RightMouse>"]])
  end

  local buf = vim.api.nvim_win_get_buf(vim.fn.getmousepos().winid)
  local ctx = {
    ft = vim.bo[buf].filetype,
    has_lsp = #vim.lsp.get_clients({ bufnr = buf }) > 0,
    visual = visual,
    supports = supported_methods(buf),
  }
  require("menu").open(M.items(ctx), { mouse = true })
end

return M
