-- Headless checks for the LazyVim config in nvim/.config/nvim: the matteblack colorscheme, options, the
-- imported extras and the language-server wiring.
--
-- Run from the repo root inside the isolated env (XDG_CONFIG_HOME/nvim linked to nvim/.config/nvim, the
-- XDG data/state/cache dirs and CLAUDE_CONFIG_DIR in a scratch dir), after tests/nvim/bootstrap.lua:
--
--   nvim --headless -c "luafile tests/nvim/check_config.lua"
--
-- Prints "ok - <check>" per passing check. At the first failure prints "FAIL - <check>: <why>" and exits 1;
-- exits 0 when every check passes.

local checks = {} ---@type { name: string, fn: fun() }[]

local function check(name, fn)
  checks[#checks + 1] = { name = name, fn = fn }
end

local function show(v)
  if type(v) == "number" then
    return string.format("0x%06x", v)
  end
  return vim.inspect(v)
end

local function eq(actual, expected)
  if actual ~= expected then
    error(string.format("expected %s, got %s", show(expected), show(actual)), 0)
  end
end

-- The effective definition, links followed.
local function hl(name)
  return vim.api.nvim_get_hl(0, { name = name, link = false })
end

local function contains(list, value)
  return type(list) == "table" and vim.tbl_contains(list, value)
end

-- Resolved opts of a plugin spec, after every spec fragment (LazyVim, extras, lua/plugins) is merged.
local function plugin_opts(name)
  local plugin = require("lazy.core.config").plugins[name]
  if not plugin then
    error("no enabled lazy.nvim spec named " .. name, 0)
  end
  return require("lazy.core.plugin").values(plugin, "opts", false)
end

-- Colorscheme --------------------------------------------------------------------------------------------

check("colorscheme is matteblack", function()
  eq(vim.g.colors_name, "matteblack")
end)

check("Normal fg is #bebebe", function()
  eq(hl("Normal").fg, 0xbebebe)
end)

check("Normal has no bg (transparent, the terminal shows through)", function()
  eq(hl("Normal").bg, nil)
end)

check("CursorLineNr fg is the #e68e0d accent", function()
  eq(hl("CursorLineNr").fg, 0xe68e0d)
end)

check("Visual bg is #333333", function()
  eq(hl("Visual").bg, 0x333333)
end)

check("@keyword fg is #e68e0d", function()
  eq(hl("@keyword").fg, 0xe68e0d)
end)

check("@function fg is #7aa2f7", function()
  eq(hl("@function").fg, 0x7aa2f7)
end)

check("@string fg is #ffc107", function()
  eq(hl("@string").fg, 0xffc107)
end)

check("@type fg is #5e81ac", function()
  eq(hl("@type").fg, 0x5e81ac)
end)

check("@number fg is #f59e0b", function()
  eq(hl("@number").fg, 0xf59e0b)
end)

check("Comment fg is #8a8a8d", function()
  eq(hl("Comment").fg, 0x8a8a8d)
end)

check("lualine theme matteblack has normal.a bg #e68e0d", function()
  eq(require("lualine.themes.matteblack").normal.a.bg, "#e68e0d")
end)

-- Options ------------------------------------------------------------------------------------------------

check("relativenumber is off (absolute line numbers)", function()
  eq(vim.o.relativenumber, false)
end)

-- Extras -------------------------------------------------------------------------------------------------

for _, name in ipairs({
  "claudecode.nvim", -- ai.claudecode
  "nvim-dap", -- dap.core
  "neotest", -- test.core
  "neo-tree.nvim", -- editor.neo-tree
  "inc-rename.nvim", -- editor.inc-rename
  "rustaceanvim", -- lang.rust
  "neotest-vstest", -- lang.dotnet with test.core
}) do
  check("lazy.nvim has an enabled spec for " .. name, function()
    if not require("lazy.core.config").plugins[name] then
      error("no enabled lazy.nvim spec named " .. name, 0)
    end
  end)
end

check("Mason ensure_installed does not list fantomas", function()
  local ensure = plugin_opts("mason.nvim").ensure_installed
  if contains(ensure, "fantomas") then
    error("fantomas is still in mason.nvim opts.ensure_installed: " .. vim.inspect(ensure), 0)
  end
end)

check("nvim-treesitter ensure_installed lists qmljs", function()
  local ensure = plugin_opts("nvim-treesitter").ensure_installed
  if not contains(ensure, "qmljs") then
    error("qmljs missing from nvim-treesitter opts.ensure_installed: " .. vim.inspect(ensure), 0)
  end
end)

-- Language servers ---------------------------------------------------------------------------------------
-- nvim-lspconfig is lazy (BufReadPre/BufNewFile) and no file is open here, so load it by hand. Its LazyVim
-- config runs synchronously: vim.lsp.config/enable for each server, then Mason and mason-lspconfig setup
-- (which prepends Mason's bin dir to PATH and auto-enables Mason-installed servers that are not excluded).

check("nvim-lspconfig loads through lazy.nvim", function()
  require("lazy").load({ plugins = { "nvim-lspconfig" } })
  if not require("lazy.core.config").plugins["nvim-lspconfig"]._.loaded then
    error("nvim-lspconfig did not load", 0)
  end
end)

check("csharp_ls is enabled", function()
  eq(vim.lsp.is_enabled("csharp_ls"), true)
end)

check("csharp_ls cmd launches csharp-ls", function()
  local cmd = vim.lsp.config.csharp_ls.cmd
  if type(cmd) == "table" then
    eq(cmd[1], "csharp-ls")
  elseif type(cmd) == "function" then
    -- nvim-lspconfig's lsp/csharp_ls.lua wraps vim.lsp.rpc.start({ "csharp-ls" }) in a function so the
    -- server runs with cwd = root_dir; a cmd function from anywhere else is not that launcher.
    local source = debug.getinfo(cmd, "S").source
    if not source:match("[/\\]lsp[/\\]csharp_ls%.lua$") then
      error("cmd is a function defined in " .. source .. ", not nvim-lspconfig's lsp/csharp_ls.lua", 0)
    end
  else
    error("cmd is " .. vim.inspect(cmd), 0)
  end
end)

check("csharp-ls resolves to /usr/bin/csharp-ls with Mason's bin dir on PATH", function()
  eq(vim.fn.exepath("csharp-ls"), "/usr/bin/csharp-ls")
end)

check("omnisharp is not enabled", function()
  eq(vim.lsp.is_enabled("omnisharp"), false)
end)

check("fsautocomplete is not enabled", function()
  eq(vim.lsp.is_enabled("fsautocomplete"), false)
end)

-- Terminal palette and blend base ------------------------------------------------------------------------
-- tokyonight builds colors.terminal (vim.g.terminal_color_*) and sets tokyonight.util.bg, the base its blends
-- mix against, from its own palette before on_colors runs, so recolouring in on_colors alone leaves both on
-- tokyonight-night. The terminal colours must be kitty's, so :terminal looks like a Kitty window.

-- kitty.conf from this repo, located from this script (tests/nvim/check_config.lua -> repo root).
local kitty_conf = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h")
  .. "/kitty/.config/kitty/kitty.conf"

-- { [0] = "#333333", ..., [15] = "#ffffff" }: the colorN lines of kitty.conf.
local function kitty_palette()
  local palette = {}
  for line in io.lines(kitty_conf) do
    local n, hex = line:match("^%s*color(%d+)%s+(#%x+)")
    if n then
      palette[tonumber(n)] = hex
    end
  end
  return palette
end

check("terminal colours 0-15 match kitty.conf color0-color15", function()
  local palette = kitty_palette()
  local wrong = {}
  for i = 0, 15 do
    if not palette[i] then
      error("no color" .. i .. " line in " .. kitty_conf, 0)
    end
    local got = vim.g["terminal_color_" .. i]
    if type(got) ~= "string" or got:lower() ~= palette[i]:lower() then
      wrong[#wrong + 1] =
        string.format("terminal_color_%d is %s, kitty color%d is %s", i, vim.inspect(got), i, palette[i])
    end
  end
  if #wrong > 0 then
    error(table.concat(wrong, "; "), 0)
  end
end)

check("tokyonight blends against #121212 (tokyonight.util.bg)", function()
  local bg = require("tokyonight.util").bg
  eq(type(bg) == "string" and bg:lower() or bg, "#121212")
end)

check("tokyonight blends against #bebebe (tokyonight.util.fg)", function()
  local fg = require("tokyonight.util").fg
  eq(type(fg) == "string" and fg:lower() or fg, "#bebebe")
end)

-- Treesitter parsers -------------------------------------------------------------------------------------

for _, lang in ipairs({ "c_sharp", "gitcommit", "qmljs" }) do
  check("treesitter parser " .. lang .. " loads", function()
    local ok, loaded, err = pcall(vim.treesitter.language.add, lang)
    if not ok then
      error("vim.treesitter.language.add raised: " .. tostring(loaded), 0)
    elseif not loaded then
      error("vim.treesitter.language.add returned " .. vim.inspect(loaded) .. ": " .. tostring(err), 0)
    end
  end)
end

-- neo-tree -----------------------------------------------------------------------------------------------
-- Hidden (filtered) items show by default: the state H toggles to. The state below is the filesystem source's,
-- built from neo-tree's defaults merged with the lazy spec opts; it is what the tree renders from and what H
-- (toggle_hidden) flips.

local function neotree_filtered_items()
  require("lazy").load({ plugins = { "neo-tree.nvim" } })
  local state = require("neo-tree.sources.manager").get_state("filesystem")
  if not (state and state.filtered_items) then
    error("neo-tree's filesystem state has no filtered_items: " .. vim.inspect(state and state.filtered_items), 0)
  end
  return state.filtered_items
end

check("neo-tree shows hidden (filtered) items by default: filesystem.filtered_items.visible is true", function()
  eq(neotree_filtered_items().visible, true)
end)

check("neo-tree still filters dotfiles, so H toggles them: filesystem.filtered_items.hide_dotfiles is true", function()
  eq(neotree_filtered_items().hide_dotfiles, true)
end)

check('neo-tree H is still "toggle_hidden"', function()
  require("lazy").load({ plugins = { "neo-tree.nvim" } })
  eq(require("neo-tree").ensure_config().filesystem.window.mappings.H, "toggle_hidden")
end)

-- Runner -------------------------------------------------------------------------------------------------

local function out(line)
  io.stdout:write(line .. "\n")
  io.stdout:flush()
end

local failed = false
for _, c in ipairs(checks) do
  local ok, err = pcall(c.fn)
  if not ok then
    out("FAIL - " .. c.name .. ": " .. tostring(err))
    failed = true
    break
  end
  out("ok - " .. c.name)
end
if failed then
  vim.cmd("cquit 1")
else
  out(("all %d checks passed"):format(#checks))
  vim.cmd("qa!")
end
