-- luacheck: globals Snacks
-- Right-click context menu (nvzone/menu) and VS Code style ctrl+click. The item list is user.menu.
return {
  { "nvzone/volt", lazy = true },
  {
    "nvzone/menu",
    lazy = true,
    init = function()
      -- herdr shows its own right-click menu over a pane app unless the pane routes right-clicks to the app
      local herdr_group = vim.api.nvim_create_augroup("user_herdr_right_click", { clear = true })
      local routes = { UIEnter = "pane", VimResume = "pane", VimSuspend = "herdr", VimLeavePre = "herdr" }
      for event, target in pairs(routes) do
        vim.api.nvim_create_autocmd(event, {
          group = herdr_group,
          callback = function()
            require("user.herdr").route_right_click(target)
          end,
        })
      end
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
