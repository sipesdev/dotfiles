-- Installs everything the LazyVim config in nvim/.config/nvim needs: plugins at the commits pinned in
-- lazy-lock.json (Lazy! restore; "sync" would update without the lockfile and rewrite it), every Mason package
-- LazyVim asks for, then every treesitter parser in nvim-treesitter's ensure_installed. mason-lspconfig skips
-- its own ensure_installed when headless, so the package list is rebuilt here the way LazyVim's nvim-lspconfig
-- config does. LazyVim installs parsers asynchronously at startup, and quitting kills a download or compile
-- that is still running, so a session that exits early leaves parsers missing; this script waits for them
-- instead.
--
-- Run from the repo root (`make nvim-bootstrap`), or inside the isolated env (XDG_CONFIG_HOME/nvim linked to
-- nvim/.config/nvim, the XDG data/state/cache dirs and CLAUDE_CONFIG_DIR in a scratch dir):
--
--   nvim --headless -c "luafile tests/nvim/bootstrap.lua"
--
-- Every step runs even when an earlier one failed. A Mason package that fails to install ends the Mason wait
-- a few seconds after the last install stops, not after the timeout; parsers wait up to 600 s. Exits 0 when
-- everything is present; otherwise prints every failure at the end and exits 1.

local TIMEOUT_MS = 600 * 1000
-- how long nothing may be installing before the Mason wait gives up on what is still missing
local IDLE_GRACE_MS = 5 * 1000

local failures = {} ---@type string[]

local function out(line)
  io.stdout:write(line .. "\n")
  io.stdout:flush()
end

local function record(msg)
  failures[#failures + 1] = msg
  out("FAIL - " .. msg)
end

local function opts_of(plugin)
  return require("lazy.core.plugin").values(require("lazy.core.config").plugins[plugin], "opts", false)
end

local function step_plugins()
  out("Lazy! restore")
  vim.cmd("Lazy! restore")
end

-- Same selection as LazyVim's nvim-lspconfig config: servers that are enabled, not mason = false, and known
-- to mason-lspconfig.
local function wanted_packages()
  local wanted = {} ---@type table<string, true>
  for _, name in ipairs(opts_of("mason.nvim").ensure_installed or {}) do
    wanted[name] = true
  end
  for _, name in ipairs(opts_of("mason-lspconfig.nvim").ensure_installed or {}) do
    wanted[name] = true
  end

  local to_package = require("mason-lspconfig.mappings").get_mason_map().lspconfig_to_package
  for server, sopts in pairs(opts_of("nvim-lspconfig").servers or {}) do
    sopts = sopts == true and {} or sopts
    if server ~= "*" and sopts and sopts.enabled ~= false and sopts.mason ~= false and to_package[server] then
      wanted[to_package[server]] = true
    end
  end
  return vim.tbl_keys(wanted)
end

local function step_mason()
  require("lazy").load({ plugins = { "mason.nvim", "mason-lspconfig.nvim", "nvim-lspconfig" } })

  local registry = require("mason-registry")
  local refreshed = false
  registry.refresh(function()
    refreshed = true
  end)
  if not vim.wait(TIMEOUT_MS, function()
    return refreshed
  end, 200) then
    error("the Mason registry did not refresh within " .. TIMEOUT_MS / 1000 .. " s", 0)
  end

  local packages = wanted_packages()
  table.sort(packages)
  out("Mason packages: " .. table.concat(packages, ", "))

  for _, name in ipairs(packages) do
    local ok, pkg = pcall(registry.get_package, name)
    if ok and not pkg:is_installed() and not pkg:is_installing() then
      pkg:install()
    end
  end

  local function missing()
    return vim.tbl_filter(function(name)
      local ok, pkg = pcall(registry.get_package, name)
      return not (ok and pkg:is_installed())
    end, packages)
  end

  -- Mason's own ensure_installed (run from its config) installs concurrently with the loop above, and quitting
  -- terminates anything still running, so also wait until no package is installing.
  local function installing()
    return #vim.tbl_filter(function(pkg)
      return pkg:is_installing()
    end, registry.get_all_packages())
  end

  -- Done when everything is installed and idle. A failed install never becomes installed, so also stop once
  -- nothing has been installing for the grace period (long enough that the async install kick-off is not
  -- mistaken for the end).
  local idle_since ---@type number?
  vim.wait(TIMEOUT_MS, function()
    if installing() > 0 then
      idle_since = nil
      return false
    end
    if #missing() == 0 then
      return true
    end
    idle_since = idle_since or vim.uv.hrtime()
    return (vim.uv.hrtime() - idle_since) / 1e6 >= IDLE_GRACE_MS
  end, 500)

  local left = missing()
  if #left > 0 then
    error("Mason packages not installed: " .. table.concat(left, ", "), 0)
  end
  out("all " .. #packages .. " Mason packages installed")
end

-- install() skips what is installed and, per language, waits for an install LazyVim's startup already began,
-- so calling it is safe alongside that.
local function step_parsers()
  require("lazy").load({ plugins = { "nvim-treesitter" } })
  local TS = require("nvim-treesitter")
  local langs = vim.deepcopy(opts_of("nvim-treesitter").ensure_installed or {})
  table.sort(langs)
  out("Treesitter parsers: " .. table.concat(langs, ", "))

  local ok, err = pcall(function()
    TS.install(langs, { summary = true }):wait(TIMEOUT_MS)
  end)
  if not ok then
    out("treesitter install raised: " .. tostring(err))
  end

  local have = {}
  for _, lang in ipairs(TS.get_installed("parsers")) do
    have[lang] = true
  end
  local lacking = vim.tbl_filter(function(lang)
    return not have[lang]
  end, langs)
  if #lacking > 0 then
    error("treesitter parsers not installed: " .. table.concat(lacking, ", "), 0)
  end
  out("all " .. #langs .. " treesitter parsers installed")
end

for _, s in ipairs({
  { "plugins", step_plugins },
  { "Mason", step_mason },
  { "treesitter", step_parsers },
}) do
  local ok, err = pcall(s[2])
  if not ok then
    record(s[1] .. " step: " .. tostring(err))
  end
end

if #failures > 0 then
  out(("bootstrap failed, %d problem(s):"):format(#failures))
  for _, msg in ipairs(failures) do
    out("  - " .. msg)
  end
  vim.cmd("cquit 1")
else
  out("bootstrap complete")
  vim.cmd("qa!")
end
