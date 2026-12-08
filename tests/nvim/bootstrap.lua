-- Installs everything the LazyVim config in nvim/.config/nvim needs before tests/nvim/check_*.lua run:
-- plugins (Lazy! sync), then every Mason package LazyVim asks for. mason-lspconfig skips its own
-- ensure_installed when headless, so the package list is rebuilt here the way LazyVim's nvim-lspconfig
-- config does.
--
-- Run from the repo root inside the isolated env (XDG_CONFIG_HOME/nvim linked to nvim/.config/nvim, the
-- XDG data/state/cache dirs and CLAUDE_CONFIG_DIR in a scratch dir):
--
--   nvim --headless -c "luafile tests/nvim/bootstrap.lua"
--
-- Waits up to 600 s. Exits 0 when every requested package is installed; otherwise prints the missing names
-- and exits 1.

local TIMEOUT_MS = 600 * 1000

local function out(line)
  io.stdout:write(line .. "\n")
  io.stdout:flush()
end

local function fail(msg)
  out("FAIL - " .. msg)
  vim.cmd("cquit 1")
end

out("Lazy! sync")
vim.cmd("Lazy! sync")

require("lazy").load({ plugins = { "mason.nvim", "mason-lspconfig.nvim", "nvim-lspconfig" } })

local registry = require("mason-registry")
local refreshed = false
registry.refresh(function()
  refreshed = true
end)
if not vim.wait(TIMEOUT_MS, function()
  return refreshed
end, 200) then
  fail("the Mason registry did not refresh within " .. TIMEOUT_MS / 1000 .. " s")
  return
end

local function opts_of(plugin)
  return require("lazy.core.plugin").values(require("lazy.core.config").plugins[plugin], "opts", false)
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
  return vim.tbl_filter(function(pkg)
    return pkg:is_installing()
  end, registry.get_all_packages())
end

vim.wait(TIMEOUT_MS, function()
  return #missing() == 0 and #installing() == 0
end, 500)

local left = missing()
if #left > 0 then
  fail("Mason packages not installed: " .. table.concat(left, ", "))
  return
end
out("all " .. #packages .. " Mason packages installed")
vim.cmd("qa!")
