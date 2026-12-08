-- Claude Code runs in its own herdr pane, so claudecode.nvim only serves the IDE protocol (lock file, MCP
-- server, diffs); the extra's terminal toggles are dropped because there is no terminal to toggle.
return {
  "coder/claudecode.nvim",
  event = "VeryLazy",
  opts = {
    terminal = { provider = "none" },
    diff_opts = { open_in_new_tab = true },
  },
  keys = {
    { "<leader>ac", false },
    { "<leader>ar", false },
    { "<leader>aC", false },
    {
      "<leader>af",
      function()
        require("user.herdr").focus_claude()
      end,
      desc = "Focus Claude pane (herdr)",
    },
    { "<leader>aS", "<cmd>ClaudeCodeStatus<cr>", desc = "Claude status" },
  },
  init = function()
    vim.api.nvim_create_autocmd("User", {
      pattern = "ClaudeCodeSendComplete",
      group = vim.api.nvim_create_augroup("user_claude_send_complete", { clear = true }),
      callback = function()
        require("user.herdr").focus_claude()
      end,
    })
  end,
}
