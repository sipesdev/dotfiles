-- Keymaps are automatically loaded on the VeryLazy event
-- Default keymaps that are always set: https://github.com/LazyVim/LazyVim/blob/main/lua/lazyvim/config/keymaps.lua
-- Add any additional keymaps here

-- VS Code style clipboard keys. Ctrl+Q takes over Visual-block now that Ctrl+V is paste, and terminal mode is left
-- alone so lazygit and shells keep their own Ctrl+C / Ctrl+V.
vim.keymap.set("x", "<C-c>", '"+y', { desc = "Copy to clipboard" })
vim.keymap.set("n", "<C-c>", '"+yy', { desc = "Copy line to clipboard" })
vim.keymap.set("n", "<C-v>", '"+P', { desc = "Paste from clipboard" })
vim.keymap.set("x", "<C-v>", '"+P', { desc = "Replace selection with clipboard" })
vim.keymap.set("i", "<C-v>", "<C-r><C-o>+", { desc = "Paste from clipboard" })
vim.keymap.set("c", "<C-v>", "<C-r>+", { desc = "Paste from clipboard" })
