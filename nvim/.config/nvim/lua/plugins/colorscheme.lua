-- The matte-black palette lives in colors/matteblack.lua (tokyonight night with the colours from
-- kitty/.config/kitty/kitty.conf).
return {
  { "LazyVim/LazyVim", opts = { colorscheme = "matteblack" } },
  { "folke/tokyonight.nvim", lazy = true },
}
