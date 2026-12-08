-- luacheck: globals Snacks LazyVim
-- Right-click menu: the item list is built from plain data and closures, so building it needs none of
-- snacks, nvzone/menu or claudecode; they are reached only when an item runs or the menu opens.
local M = {}

local function separator()
  return { name = "separator" }
end

-- ctx = { ft = string, has_lsp = boolean, visual = boolean }. Returns nvzone/menu's built-in tree menu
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
    add("Go to Definition", "gd", function()
      Snacks.picker.lsp_definitions()
    end)
    add("Go to Implementation", "gI", function()
      Snacks.picker.lsp_implementations()
    end)
    add("Go to Type Definition", "gy", function()
      Snacks.picker.lsp_type_definitions()
    end)
    add("Find References", "gr", function()
      Snacks.picker.lsp_references()
    end)
    add("Rename Symbol", "<leader>cr", function()
      vim.lsp.buf.rename()
    end)
    add("Code Actions", "<leader>ca", function()
      vim.lsp.buf.code_action()
    end)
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
  }
  require("menu").open(M.items(ctx), { mouse = true })
end

return M
