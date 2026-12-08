-- Headless checks for the VS Code style clipboard keys in the LazyVim config in nvim/.config/nvim
-- (lua/config/keymaps.lua): Ctrl+C copies to and Ctrl+V pastes from the system clipboard (the "+" register) in
-- Normal, Visual, Insert and Command-line mode, without taking Ctrl+Q, a buffer's own <C-c><C-c> or the keys
-- of a :terminal (lazygit, shells). Also the mouse wheel in Normal mode: over an unfocused scroll-bound window (a
-- side-by-side diff) it focuses that window first, so every scroll-bound window follows; elsewhere it scrolls the
-- window under the pointer and leaves focus alone, as the default wheel does. And VS Code style undo / redo:
-- Ctrl+Z undoes and Ctrl+Shift+Z redoes in Normal, Visual and Insert mode, leaving the terminal (shell job control)
-- and the command line alone.
--
-- Run from the repo root inside the isolated env (XDG_CONFIG_HOME/nvim linked to nvim/.config/nvim, the
-- XDG data/state/cache dirs and CLAUDE_CONFIG_DIR in a scratch dir), after tests/nvim/bootstrap.lua:
--
--   nvim --headless -c "luafile tests/nvim/check_keymaps.lua"
--
-- Prints "ok - <check>" per passing check. At the first failure prints "FAIL - <check>: <why>" and exits 1;
-- exits 0 when every check passes.
--
-- The clipboard is an in-memory provider (g:clipboard with Lua copy/paste functions), installed before anything
-- touches the clipboard, so no check reads or writes the real Wayland clipboard. LazyVim loads
-- lua/config/keymaps.lua (and restores clipboard=unnamedplus) on VeryLazy, which headless Neovim never fires, so
-- setup() fires it, with the same guards as check_integrations.lua: it refuses to run without a throwaway
-- CLAUDE_CONFIG_DIR (claudecode.nvim starts on VeryLazy and writes an IDE lock there), keeps cord.nvim (Discord
-- presence, a machine-wide pipe) from loading, and clears HERDR_PANE_ID so nothing drives the herdr session.
--
-- Most checks feed keys with nvim_feedkeys(..., "x"), which hands Neovim the whole sequence at once. The
-- <C-c><C-c> check instead types its keys one at a time through the main loop, KEY_GAP_MS apart, because
-- whether a prefix mapping waits for the second key only shows when the keys arrive separately. The wheel checks
-- send nvim_input_mouse() events and also wait for the main loop, the only place mouse input is handled. The undo
-- / redo checks type their keys too: nvim_input() is the path the TUI uses for a key it read from the terminal
-- (with the Kitty keyboard protocol, Ctrl+Shift+Z arrives as "<C-S-z>"), and typed keys leave the real mode in
-- place to read afterwards.

vim.env.HERDR_PANE_ID = nil
vim.env.HERDR_TAB_ID = nil

-- In-memory clipboard ---------------------------------------------------------------------------------------

-- clip["+"] / clip["*"]: { lines = string[], regtype = string }, what the system clipboard would hold.
local clip = {} ---@type table<string, { lines: string[], regtype: string }>
-- Number of copies to the "+" provider since the last reset_clip().
local plus_copies = 0

local function copier(reg)
  return function(lines, regtype)
    clip[reg] = { lines = vim.deepcopy(lines), regtype = regtype }
    if reg == "+" then
      plus_copies = plus_copies + 1
    end
  end
end

local function paster(reg)
  return function()
    local c = clip[reg] or { lines = { "" }, regtype = "v" }
    return { c.lines, c.regtype }
  end
end

vim.g.clipboard = {
  name = "check_keymaps",
  copy = { ["+"] = copier("+"), ["*"] = copier("*") },
  paste = { ["+"] = paster("+"), ["*"] = paster("*") },
  cache_enabled = 0,
}
-- Reload the provider in case anything loaded it before this script (see :help clipboard-tool).
vim.g.loaded_clipboard_provider = nil
vim.cmd("runtime autoload/provider/clipboard.vim")

-- Puts `text` on the clipboard as a clipboard tool hands it over ("new\n" -> { "new", "" }) and zeroes the copy
-- counter.
local function reset_clip(text, regtype)
  local lines = vim.split(text, "\n", { plain = true })
  clip = { ["+"] = { lines = lines, regtype = regtype }, ["*"] = { lines = vim.deepcopy(lines), regtype = regtype } }
  plus_copies = 0
end

-- The "+" clipboard as text plus regtype. Neovim hands a linewise register to the provider with a final "", so
-- a linewise yank of line1..line2 reads "line1\nline2\n", as a clipboard tool would receive it.
local function plus()
  local c = clip["+"]
  return c and { text = table.concat(c.lines, "\n"), regtype = c.regtype }
end

-- Helpers ----------------------------------------------------------------------------------------------------

local checks = {} ---@type { name: string, fn: fun() }[]

local function check(name, fn)
  checks[#checks + 1] = { name = name, fn = fn }
end

local function show(v)
  return vim.inspect(v, { newline = " ", indent = "" })
end

local function eq(actual, expected, what)
  if not vim.deep_equal(actual, expected) then
    error(string.format("%sexpected %s, got %s", what and (what .. ": ") or "", show(expected), show(actual)), 0)
  end
end

-- A fresh scratch buffer in the current window holding `lines`, cursor at (row 1-based, col 0-based), Normal mode.
local function scratch(lines, row, col)
  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_set_current_buf(buf)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.api.nvim_win_set_cursor(0, { row, col })
  return buf
end

local function lines_of(buf)
  return vim.api.nvim_buf_get_lines(buf, 0, -1, false)
end

-- What a probe recorded from inside the fed keys (feedkeys "x" ends Visual, Insert and Command-line mode once the
-- typeahead runs out, so the state right after a key has to be read by a <Cmd> fed after it).
_G.__check_keymaps = {}

local function probe(expr)
  return "<Cmd>lua _G.__check_keymaps.value = " .. expr .. "<CR>"
end

-- Feeds `keys` (key notation) in one go: mappings apply (remap), and the typeahead is executed now.
local function feed(keys)
  _G.__check_keymaps.value = nil
  vim.api.nvim_feedkeys(vim.keycode(keys), "mx", false)
  return _G.__check_keymaps.value
end

local function out(line)
  io.stdout:write(line .. "\n")
  io.stdout:flush()
end

local function abort(err)
  out("FAIL - runner: " .. tostring(err))
  vim.cmd("cquit 1")
end

-- Hands control back to the main loop for `ms` (it reads queued input and runs mappings meanwhile), then carries
-- on. Only inside the runner's coroutine.
local function sleep(ms)
  local co = assert(coroutine.running(), "sleep() outside the runner coroutine")
  vim.defer_fn(function()
    local ok, err = coroutine.resume(co)
    if not ok then
      abort(err)
    end
  end, ms)
  coroutine.yield()
end

-- Time between two typed keys: a quick typist, well inside 'timeoutlen'.
local KEY_GAP_MS = 50
-- Time before the first typed key, for Neovim to settle idle waiting for input (see type_keys).
local FIRST_KEY_DELAY_MS = 200

-- Types `keys` (a list of key notations) the way a person does: each key reaches Neovim on its own, KEY_GAP_MS
-- after the previous one, from a libuv timer (nvim_input is api-fast, so it lands even while Neovim is waiting to
-- resolve a mapping prefix). The first key comes FIRST_KEY_DELAY_MS in, so it arrives while Neovim sits idle
-- waiting for input, as a typed key does: only there does Neovim skip the CTRL-C interrupt when a mapping starts
-- with CTRL-C, and a CTRL-C enqueued while it is busy is taken as an interrupt that a person's keypress would not
-- be. Returns once the last key has been handled.
local function type_keys(keys)
  if vim.o.timeout and vim.o.timeoutlen <= KEY_GAP_MS then
    error(
      string.format("precondition: timeoutlen %d ms is not above the %d ms key gap", vim.o.timeoutlen, KEY_GAP_MS),
      0
    )
  end
  for i, key in ipairs(keys) do
    local timer = assert(vim.uv.new_timer())
    timer:start(FIRST_KEY_DELAY_MS + (i - 1) * KEY_GAP_MS, 0, function()
      timer:close()
      vim.api.nvim_input(key)
    end)
  end
  sleep(FIRST_KEY_DELAY_MS + #keys * KEY_GAP_MS + 100)
end

-- The mapping of `lhs` in `mode` that a key press would use (buffer-local first), or nil.
local function mapping(lhs, mode)
  local m = vim.fn.maparg(lhs, mode, false, true)
  if vim.tbl_isempty(m) then
    return nil
  end
  return m
end

local function unmapped(lhs, mode)
  local m = mapping(lhs, mode)
  if m then
    error(string.format("%s is mapped in %s mode: %s", lhs, mode, show(m.rhs or m.callback)), 0)
  end
end

-- For a check whose scenario needs `lhs` mapped in `mode`: fails, naming the mapping, when it is not, so the
-- check cannot pass for want of a mapping.
local function requires(lhs, mode)
  if not mapping(lhs, mode) then
    error(string.format("precondition: no %s-mode %s mapping", mode, lhs), 0)
  end
end

-- Ctrl+C: copy -----------------------------------------------------------------------------------------------

check('visual linewise <C-c> over lines 1-2 puts "line1\\nline2\\n" (linewise) on +', function()
  scratch({ "line1", "line2", "line3" }, 1, 0)
  reset_clip("SENTINEL", "v")
  feed("Vj<C-c>")
  eq(plus(), { text = "line1\nline2\n", regtype = "V" }, "+ register")
end)

check('visual charwise <C-c> over "ne" in "line1" puts "ne" (charwise) on +', function()
  scratch({ "line1" }, 1, 2)
  reset_clip("SENTINEL", "v")
  feed("vl<C-c>")
  eq(plus(), { text = "ne", regtype = "v" }, "+ register")
end)

check("visual <C-c> leaves Visual mode, as y does", function()
  requires("<C-c>", "x")
  scratch({ "line1" }, 1, 2)
  reset_clip("SENTINEL", "v")
  local mode = feed("vl<C-c>" .. probe("vim.api.nvim_get_mode().mode"))
  eq(mode, "n", "mode right after <C-c>")
end)

check('normal <C-c> on line 2 puts "line2\\n" (linewise) on +', function()
  scratch({ "line1", "line2", "line3" }, 2, 3)
  reset_clip("SENTINEL", "v")
  feed("<C-c>")
  eq(plus(), { text = "line2\n", regtype = "V" }, "+ register")
end)

-- Ctrl+V: paste ----------------------------------------------------------------------------------------------

check('normal <C-v> pastes charwise + "XY" before the cursor', function()
  local buf = scratch({ "line1" }, 1, 1)
  reset_clip("XY", "v")
  feed("<C-v>")
  eq(lines_of(buf), { "lXYine1" }, "buffer")
end)

check('normal <C-v> pastes linewise + "new" above the current line', function()
  local buf = scratch({ "line1", "line2" }, 2, 0)
  reset_clip("new\n", "V")
  feed("<C-v>")
  eq(lines_of(buf), { "line1", "new", "line2" }, "buffer")
end)

check("visual <C-v> replaces the selection with +", function()
  local buf = scratch({ "line1" }, 1, 2)
  reset_clip("XY", "v")
  feed("vl<C-v>")
  eq(lines_of(buf), { "liXY1" }, "buffer")
end)

check("visual <C-v> leaves + unchanged (the replaced text is not copied)", function()
  requires("<C-v>", "x")
  scratch({ "line1" }, 1, 2)
  reset_clip("XY", "v")
  feed("vl<C-v>")
  eq(plus(), { text = "XY", regtype = "v" }, "+ register")
  eq(plus_copies, 0, "copies to + during the paste")
end)

check('insert <C-v> inserts + "XY" at the cursor: "ab" -> "aXYb"', function()
  local buf = scratch({ "ab" }, 1, 1)
  reset_clip("XY", "v")
  feed("i<C-v>")
  eq(lines_of(buf), { "aXYb" }, "buffer")
end)

check("insert <C-v> stays in Insert mode", function()
  scratch({ "ab" }, 1, 1)
  reset_clip("XY", "v")
  local mode = feed("i<C-v>" .. probe("vim.api.nvim_get_mode().mode"))
  eq(mode, "i", "mode right after <C-v>")
end)

check("command-line <C-v> is mapped", function()
  if not mapping("<C-v>", "c") then
    error("no c-mode mapping for <C-v>", 0)
  end
end)

check('command-line <C-v> inserts + "XY" into the command line', function()
  scratch({ "line1" }, 1, 0)
  reset_clip("XY", "v")
  local cmdline = feed(":<C-v>" .. probe("vim.fn.getcmdline()"))
  eq(cmdline, "XY", "command line after <C-v>")
end)

-- Keys that must stay free -----------------------------------------------------------------------------------

check("<C-q> stays unmapped in normal mode (built-in Visual-block alias)", function()
  unmapped("<C-q>", "n")
end)

check("<C-q> stays unmapped in insert mode (built-in literal-insert alias)", function()
  unmapped("<C-q>", "i")
end)

check("with <C-c> mapped, a buffer-local normal <C-c><C-c> (Neogit's submit) still fires, + unchanged", function()
  requires("<C-c>", "n")
  local buf = scratch({ "line1", "line2" }, 1, 0)
  local fired = false
  vim.keymap.set("n", "<C-c><C-c>", function()
    fired = true
  end, { buffer = buf })
  reset_clip("SENTINEL", "v")
  type_keys({ "<C-c>", "<C-c>" })
  eq(fired, true, "buffer-local <C-c><C-c> ran")
  eq(plus(), { text = "SENTINEL", regtype = "v" }, "+ register")
  eq(plus_copies, 0, "copies to + during <C-c><C-c>")
end)

check("<C-c> is not mapped in terminal mode (lazygit, shells)", function()
  unmapped("<C-c>", "t")
end)

check("<C-v> is not mapped in terminal mode (lazygit, shells)", function()
  unmapped("<C-v>", "t")
end)

-- Mouse wheel ------------------------------------------------------------------------------------------------
-- Neovim syncs 'scrollbind' windows from the current window only, and the default wheel scrolls the window under
-- the pointer without making it current, so a wheel over the unfocused side of a diff scrolled that side alone.

-- How long a wheel event gets to be handled by the main loop.
local WHEEL_SETTLE_MS = 200

-- 300 numbered lines ("<prefix> 1" ...). `changed` replaces line 150, so two buffers with the same prefix differ
-- in exactly one line and have the same line count: their scroll-bound toplines then match one for one.
local function numbered(prefix, changed)
  local lines = {}
  for i = 1, 300 do
    lines[i] = prefix .. " " .. i
  end
  if changed then
    lines[150] = "changed"
  end
  return lines
end

-- A new tab page with two side-by-side windows on fresh scratch buffers holding `left` and `right`, the right
-- one current. With `diff`, :diffthis in both (which sets 'scrollbind' and 'cursorbind') and folds off, so the
-- 300 lines overflow the window instead of folding away. The runner closes the tab page after the check.
local function side_by_side(left, right, diff)
  vim.cmd("tabnew")
  local lwin = vim.api.nvim_get_current_win()
  local lbuf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(lbuf, 0, -1, false, left)
  vim.api.nvim_win_set_buf(lwin, lbuf)
  vim.cmd("rightbelow vsplit")
  local rwin = vim.api.nvim_get_current_win()
  local rbuf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(rbuf, 0, -1, false, right)
  vim.api.nvim_win_set_buf(rwin, rbuf)
  if diff then
    for _, win in ipairs({ lwin, rwin }) do
      vim.api.nvim_win_call(win, function()
        vim.cmd("diffthis")
      end)
      vim.wo[win].foldenable = false
    end
  end
  vim.api.nvim_set_current_win(rwin)
  for _, win in ipairs({ lwin, rwin }) do
    if vim.wo[win].scrollbind ~= diff then
      error(
        string.format("setup: 'scrollbind' is %s in a window that should have it %s", vim.wo[win].scrollbind, diff),
        0
      )
    end
  end
  return lwin, rwin
end

local function topline(win)
  return vim.fn.line("w0", win)
end

-- "left" / "right" / the id: which of the pair is current, for messages.
local function current(lwin, rwin)
  local win = vim.api.nvim_get_current_win()
  return win == lwin and "left" or win == rwin and "right" or tostring(win)
end

-- One wheel notch, `dir` "down" or "up", with the pointer in the middle of `win`; returns once the main loop has
-- handled it.
local function wheel(dir, win)
  local pos = vim.fn.win_screenpos(win)
  local row = pos[1] - 1 + math.floor(vim.api.nvim_win_get_height(win) / 2)
  local col = pos[2] - 1 + math.floor(vim.api.nvim_win_get_width(win) / 2)
  vim.api.nvim_input_mouse("wheel", dir, "", 0, row, col)
  sleep(WHEEL_SETTLE_MS)
end

check("diff: wheel down over the unfocused left window focuses it and the right one follows", function()
  requires("<ScrollWheelDown>", "n")
  local lwin, rwin = side_by_side(numbered("line", false), numbered("line", true), true)
  wheel("down", lwin)
  eq(current(lwin, rwin), "left", "current window")
  local top = topline(lwin)
  if top <= 1 then
    error("left topline is " .. top .. ": the wheel did not scroll it", 0)
  end
  eq(topline(rwin), top, "right topline (left is " .. top .. ")")
end)

check("diff: wheel up over the unfocused left window focuses it and the right one follows", function()
  requires("<ScrollWheelUp>", "n")
  local lwin, rwin = side_by_side(numbered("line", false), numbered("line", true), true)
  -- Scroll both sides down from the focused right window first; the keyboard keeps scroll-bound windows in step.
  vim.cmd("normal! 40" .. vim.keycode("<C-e>"))
  local start = topline(rwin)
  if start <= 1 or topline(lwin) ~= start then
    error(string.format("setup: after 40 CTRL-E the toplines are left %d, right %d", topline(lwin), start), 0)
  end
  wheel("up", lwin)
  eq(current(lwin, rwin), "left", "current window")
  local top = topline(lwin)
  if top >= start then
    error(string.format("left topline is %d, not above the starting %d: the wheel did not scroll it", top, start), 0)
  end
  eq(topline(rwin), top, "right topline (left is " .. top .. ")")
end)

check("no scrollbind: wheel down over the unfocused left window scrolls only it and keeps focus right", function()
  local lwin, rwin = side_by_side(numbered("a", false), numbered("b", false), false)
  wheel("down", lwin)
  eq(current(lwin, rwin), "right", "current window")
  local top = topline(lwin)
  if top <= 1 then
    error("left topline is " .. top .. ": the wheel did not scroll it", 0)
  end
  eq(topline(rwin), 1, "right topline")
end)

check("<ScrollWheelDown> / <ScrollWheelUp> are not mapped in visual mode (a focus change would end Visual)", function()
  unmapped("<ScrollWheelDown>", "x")
  unmapped("<ScrollWheelUp>", "x")
end)

check("<ScrollWheelDown> / <ScrollWheelUp> are not mapped in insert mode", function()
  unmapped("<ScrollWheelDown>", "i")
  unmapped("<ScrollWheelUp>", "i")
end)

-- Undo / redo: Ctrl+Z, Ctrl+Shift+Z ---------------------------------------------------------------------------
-- The change to undo is typed, so it is its own undo step; the scratch buffer's initial text is an earlier step,
-- so a Ctrl+Z that undid twice would empty the line instead of restoring it.

local function line()
  return vim.api.nvim_get_current_line()
end

local function mode()
  return vim.api.nvim_get_mode().mode
end

check('normal <C-z> undoes the last change: "one" + "two" -> "one"', function()
  requires("<C-z>", "n")
  scratch({ "one" }, 1, 0)
  type_keys({ "A", "t", "w", "o", "<Esc>" })
  eq(line(), "onetwo", "setup: line after typing Atwo<Esc>")
  type_keys({ "<C-z>" })
  eq(line(), "one", "line after <C-z>")
end)

check('normal <C-S-z> redoes the undone change: "one" -> "onetwo"', function()
  requires("<C-S-z>", "n")
  scratch({ "one" }, 1, 0)
  type_keys({ "A", "t", "w", "o", "<Esc>", "u" })
  eq(line(), "one", "setup: line after typing Atwo<Esc>u")
  type_keys({ "<C-S-z>" })
  eq(line(), "onetwo", "line after <C-S-z>")
end)

-- The Kitty keyboard protocol reports Ctrl+Shift+Z as z with the Ctrl and Shift modifiers; Neovim's TUI hands it
-- on as "<C-S-z>" (or "<S-C-Z>" when the terminal reports the shifted letter). One mapping covers them all only
-- if every spelling is the same key, and it must not be plain Ctrl+Z.
check("Ctrl+Shift+Z is one key in every spelling (<C-S-z>, <C-S-Z>, <S-C-z>, <S-C-Z>) and is not <C-z>", function()
  local key = vim.keycode("<C-S-z>")
  for _, spelling in ipairs({ "<C-S-Z>", "<S-C-z>", "<S-C-Z>" }) do
    eq(vim.keycode(spelling), key, spelling .. " vs <C-S-z>")
  end
  if key == vim.keycode("<C-z>") then
    error("<C-S-z> and <C-z> are the same key: " .. show(key), 0)
  end
end)

check('insert <C-z> undoes the typed "abc" and stays in Insert mode', function()
  requires("<C-z>", "i")
  scratch({ "" }, 1, 0)
  type_keys({ "i", "a", "b", "c" })
  eq({ line(), mode() }, { "abc", "i" }, "setup: { line, mode } after typing iabc")
  type_keys({ "<C-z>" })
  eq({ line(), mode() }, { "", "i" }, "{ line, mode } after <C-z>")
end)

check('insert <C-S-z> after an undo brings "abc" back and stays in Insert mode', function()
  requires("<C-S-z>", "i")
  scratch({ "" }, 1, 0)
  type_keys({ "i", "a", "b", "c", "<C-o>", "u" })
  eq({ line(), mode() }, { "", "i" }, "setup: { line, mode } after typing iabc<C-o>u")
  type_keys({ "<C-S-z>" })
  eq({ line(), mode() }, { "abc", "i" }, "{ line, mode } after <C-S-z>")
end)

check("visual <C-z> leaves Visual mode and undoes the last change", function()
  requires("<C-z>", "x")
  -- Upper case, so a mapping that ran Visual-mode u (lowercase the selection) instead of undo shows.
  scratch({ "ONE" }, 1, 0)
  type_keys({ "A", "T", "W", "O", "<Esc>" })
  eq(line(), "ONETWO", "setup: line after typing ATWO<Esc>")
  type_keys({ "v", "h", "<C-z>" })
  eq({ line(), mode() }, { "ONE", "n" }, "{ line, mode } after v h <C-z>")
end)

check("<C-z> / <C-S-z> are not mapped in terminal mode (shell job control)", function()
  unmapped("<C-z>", "t")
  unmapped("<C-S-z>", "t")
end)

check("<C-z> / <C-S-z> are not mapped in command-line mode", function()
  unmapped("<C-z>", "c")
  unmapped("<C-S-z>", "c")
end)

-- Runner -----------------------------------------------------------------------------------------------------

local function setup()
  local claude_dir = vim.env.CLAUDE_CONFIG_DIR
  if not claude_dir or claude_dir == "" then
    error("CLAUDE_CONFIG_DIR is not set; run inside the isolated env", 0)
  end
  if vim.fs.normalize(claude_dir) == vim.fs.normalize("~/.claude") then
    error("CLAUDE_CONFIG_DIR is ~/.claude; run inside the isolated env", 0)
  end
  if not pcall(require, "lazy") then
    error("require('lazy') failed: no LazyVim config on this runtimepath", 0)
  end

  local cord = require("lazy.core.config").plugins["cord.nvim"]
  if cord and not cord._.loaded then
    require("lazy.core.handler").disable(cord)
  end

  if not vim.g.did_very_lazy then
    -- What lazy.nvim does on UIEnter.
    vim.g.did_very_lazy = true
    vim.api.nvim_exec_autocmds("User", { pattern = "VeryLazy", modeline = false })
  end

  local provider = vim.fn["provider#clipboard#Executable"]()
  if provider ~= "check_keymaps" then
    error("the in-memory clipboard provider is not active (got " .. vim.inspect(provider) .. ")", 0)
  end
end

local function run()
  local ok, err = pcall(setup)
  if not ok then
    out("FAIL - setup: " .. tostring(err))
    vim.cmd("cquit 1")
    return
  end

  local failed = false
  for _, c in ipairs(checks) do
    ok, err = pcall(c.fn)
    -- Back to Normal mode in the first tab page's window, whatever the check left behind. Fed keys ("x") always
    -- end in Normal mode; a check that typed its way into Insert mode left the main loop itself there, and only
    -- typed input gets it out (a <C-\\><C-n> fed from here runs nested, and the next typed key lands in the
    -- Insert mode still running underneath).
    if vim.api.nvim_get_mode().mode ~= "n" then
      type_keys({ "<C-\\><C-n>" })
    end
    vim.cmd("silent! 1tabnext")
    vim.cmd("silent! tabonly!")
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
end

local function start()
  vim.schedule(function()
    -- A coroutine, so a check can sleep() and let the main loop handle typed keys.
    local ok, err = coroutine.resume(coroutine.create(run))
    if not ok then
      abort(err)
    end
  end)
end

-- -c commands run before VimEnter. Run after it, from the event loop, as in a session a user is typing into.
if vim.v.vim_did_enter == 1 then
  start()
else
  vim.api.nvim_create_autocmd("VimEnter", { once = true, callback = start })
end
