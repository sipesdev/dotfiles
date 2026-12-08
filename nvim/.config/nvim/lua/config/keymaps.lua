-- Keymaps are automatically loaded on the VeryLazy event
-- Default keymaps that are always set: https://github.com/LazyVim/LazyVim/blob/main/lua/lazyvim/config/keymaps.lua
-- Add any additional keymaps here

-- VS Code style clipboard keys. Ctrl+Q takes over Visual-block now that Ctrl+V is paste, and terminal mode is left
-- alone so lazygit and shells keep their own Ctrl+C / Ctrl+V. Ctrl+Z no longer suspends (:suspend still does), and
-- Kitty's own Ctrl+Shift+Z is unmapped in kitty.conf so that key reaches Neovim.
vim.keymap.set("x", "<C-c>", '"+y', { desc = "Copy to clipboard" })
vim.keymap.set("n", "<C-c>", '"+yy', { desc = "Copy line to clipboard" })
vim.keymap.set("n", "<C-v>", '"+P', { desc = "Paste from clipboard" })
vim.keymap.set("x", "<C-v>", '"+P', { desc = "Replace selection with clipboard" })
vim.keymap.set("i", "<C-v>", "<C-r><C-o>+", { desc = "Paste from clipboard" })
vim.keymap.set("c", "<C-v>", "<C-r>+", { desc = "Paste from clipboard" })
vim.keymap.set("n", "<C-z>", "u", { desc = "Undo" })
vim.keymap.set("i", "<C-z>", "<C-o>u", { desc = "Undo" })
vim.keymap.set("x", "<C-z>", "<Esc>u", { desc = "Undo" })
vim.keymap.set("n", "<C-S-z>", "<C-r>", { desc = "Redo" })
vim.keymap.set("i", "<C-S-z>", "<C-o><C-r>", { desc = "Redo" })
vim.keymap.set("x", "<C-S-z>", "<Esc><C-r>", { desc = "Redo" })

-- Neovim syncs 'scrollbind' windows only from the current window, but the wheel scrolls the window under the
-- pointer, so over the unfocused side of a diff only that side moved. Focus a scroll-bound window first.
local wheel_descs = {
  ["<ScrollWheelDown>"] = "Scroll down (keeps diff sides in step)",
  ["<ScrollWheelUp>"] = "Scroll up (keeps diff sides in step)",
}
for key, desc in pairs(wheel_descs) do
  vim.keymap.set("n", key, function()
    local winid = vim.fn.getmousepos().winid
    if winid ~= 0 and winid ~= vim.api.nvim_get_current_win() and vim.wo[winid].scrollbind then
      vim.api.nvim_set_current_win(winid)
    end
    vim.api.nvim_feedkeys(vim.keycode(key), "n", false)
  end, { desc = desc })
end
