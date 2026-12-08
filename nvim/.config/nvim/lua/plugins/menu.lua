-- luacheck: globals Snacks
-- Right-click context menu (nvzone/menu) and VS Code style ctrl+click. The item list is user.menu.
return {
  { "nvzone/volt", lazy = true },
  {
    "nvzone/menu",
    lazy = true,
    init = function()
      vim.keymap.set("n", "<RightMouse>", function()
        require("user.menu").open_at_mouse(false)
      end, { desc = "Context menu" })
      vim.keymap.set("x", "<RightMouse>", function()
        require("user.menu").open_at_mouse(true)
      end, { desc = "Context menu" })
      vim.keymap.set("n", "<C-LeftMouse>", function()
        vim.cmd.normal({ args = { vim.keycode("<LeftMouse>") }, bang = true })
        Snacks.picker.lsp_definitions()
      end, { desc = "Go to definition" })
    end,
  },
}
