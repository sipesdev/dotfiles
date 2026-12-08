-- Matte black: tokyonight night recoloured with the palette from kitty.conf and Doom's matte-black theme
-- (doom/.config/doom/themes/matte-black-theme.el). Change a colour there, change it here.
local blend = require("tokyonight.util").blend

require("tokyonight").load({
  style = "night",
  transparent = true,
  styles = { sidebars = "transparent", floats = "transparent" },
  on_colors = function(colors)
    local bg = "#121212"

    colors.bg = bg
    colors.bg_dark = "#0e0e0e"
    colors.bg_dark1 = "#0a0a0a"
    colors.bg_highlight = "#1c1c1c"
    colors.fg = "#bebebe"
    colors.fg_dark = "#8a8a8d"
    colors.fg_gutter = "#333333"
    colors.comment = "#8a8a8d"
    colors.dark3 = "#515151"
    colors.dark5 = "#6a6a6a"
    colors.terminal_black = "#333333"

    colors.blue = "#7aa2f7"
    colors.blue0 = "#515151"
    colors.blue1 = "#5e81ac"
    colors.blue2 = "#7aa2f7"
    colors.blue5 = "#bebebe"
    colors.blue6 = "#eaeaea"
    colors.blue7 = "#262626"
    colors.cyan = "#eaeaea"
    colors.green = "#FFC107"
    colors.green1 = "#bebebe"
    colors.green2 = "#FFC107"
    colors.magenta = "#c678dd"
    colors.magenta2 = "#e68e0d"
    colors.orange = "#f59e0b"
    colors.purple = "#e68e0d"
    colors.red = "#D35F5F"
    colors.red1 = "#b91c1c"
    colors.teal = "#f59e0b"
    colors.yellow = "#FFC107"

    colors.git.add = "#FFC107"
    colors.git.change = "#e68e0d"
    colors.git.delete = "#D35F5F"
    colors.git.ignore = "#515151"

    -- tokyonight derives these from its own palette before on_colors runs, so they keep the old hues
    colors.bg_visual = "#333333"
    colors.bg_search = "#515151"
    colors.border = "#333333"
    colors.border_highlight = "#e68e0d"
    colors.black = "#0a0a0a"
    colors.bg_popup = "#0e0e0e"
    colors.bg_statusline = "#0e0e0e"
    colors.fg_sidebar = "#8a8a8d"
    colors.fg_float = "#bebebe"
    colors.error = "#b91c1c"
    colors.todo = "#7aa2f7"
    colors.warning = "#FFC107"
    colors.info = "#7aa2f7"
    colors.hint = "#f59e0b"
    colors.diff = {
      add = blend(colors.git.add, 0.25, bg),
      delete = blend(colors.git.delete, 0.25, bg),
      change = blend(colors.git.change, 0.15, bg),
      text = blend(colors.git.change, 0.4, bg),
    }
  end,
  on_highlights = function(highlights)
    highlights.CursorLineNr = { fg = "#e68e0d", bold = true }
    highlights.FloatTitle = vim.tbl_extend("force", highlights.FloatTitle or {}, { fg = "#e68e0d" })
  end,
})

vim.g.colors_name = "matteblack"
