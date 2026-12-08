-- lualine theme for the matteblack colorscheme (LazyVim's lualine uses theme = "auto", which resolves
-- lualine.themes.<colors_name>). Tokyonight's theme provides the structure; the colours are the palette.
local theme = require("lualine.themes._tokyonight").get("night")

local accent, fg, bg, bg_alt, border = "#e68e0d", "#bebebe", "#121212", "#0e0e0e", "#333333"

local function mode(a_bg)
  return {
    a = { bg = a_bg, fg = bg },
    b = { bg = border, fg = a_bg },
  }
end

return vim.tbl_deep_extend("force", theme, {
  normal = vim.tbl_deep_extend("force", mode(accent), { c = { bg = bg_alt, fg = "#8a8a8d" } }),
  insert = mode("#FFC107"),
  command = mode("#f59e0b"),
  visual = mode("#c678dd"),
  replace = mode("#D35F5F"),
  terminal = mode(fg),
  inactive = {
    a = { bg = bg_alt, fg = accent },
    b = { bg = bg_alt, fg = border, gui = "bold" },
    c = { bg = bg_alt, fg = border },
  },
})
