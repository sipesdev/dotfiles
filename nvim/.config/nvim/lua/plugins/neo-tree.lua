-- Show hidden and gitignored files in neo-tree, dimmed; H still toggles them.
return {
  {
    "nvim-neo-tree/neo-tree.nvim",
    opts = { filesystem = { filtered_items = { visible = true } } },
  },
}
