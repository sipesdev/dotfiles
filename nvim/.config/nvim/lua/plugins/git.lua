return {
  {
    "NeogitOrg/neogit",
    cmd = "Neogit",
    dependencies = {
      "nvim-lua/plenary.nvim",
      "dlyongemallo/diffview-plus.nvim",
      "folke/snacks.nvim",
    },
    opts = {
      graph_style = "kitty",
      integrations = { diffview = true, snacks = true },
    },
    keys = {
      { "<leader>gn", "<cmd>Neogit<cr>", desc = "Neogit" },
      {
        "<leader>gN",
        -- the log popup's "all branches" action (b) with its graph, colour and decorate switches pre-set
        function()
          require("neogit").action("log", "log_all_branches", { "--graph", "--color", "--decorate" })()
        end,
        desc = "Commit graph (all branches)",
      },
      {
        "<leader>gw",
        function()
          require("neogit").open({ "worktree" })
        end,
        desc = "Worktrees",
      },
    },
  },
  {
    "dlyongemallo/diffview-plus.nvim",
    cmd = { "DiffviewOpen", "DiffviewFileHistory", "DiffviewClose" },
    keys = {
      { "<leader>gv", "", desc = "+diffview" },
      { "<leader>gvo", "<cmd>DiffviewOpen<cr>", desc = "Diff working tree" },
      { "<leader>gvm", "<cmd>DiffviewOpen origin/HEAD...HEAD<cr>", desc = "Diff branch vs default branch" },
      { "<leader>gvh", "<cmd>DiffviewFileHistory %<cr>", desc = "File history" },
      { "<leader>gvH", "<cmd>DiffviewFileHistory<cr>", desc = "Repo history" },
      { "<leader>gvc", "<cmd>DiffviewClose<cr>", desc = "Close diffview" },
    },
  },
}
