-- Headless end-to-end checks that the LazyVim config in nvim/.config/nvim starts a language server for each
-- configured language on a real fixture project: C# (csharp_ls, plus a textDocument/implementation round
-- trip), Python (pyright), TypeScript (vtsls) and Rust (rust-analyzer through rustaceanvim).
--
-- Run from the repo root inside the isolated env (XDG_CONFIG_HOME/nvim linked to nvim/.config/nvim, the
-- XDG data/state/cache dirs and CLAUDE_CONFIG_DIR in a scratch dir), after tests/nvim/bootstrap.lua:
--
--   nvim --headless -c "luafile tests/nvim/check_lsp.lua"
--
-- Prints "ok - <check>" per passing check. At the first failure prints "FAIL - <check>: <why>" and exits 1;
-- exits 0 when every check passes. Each server gets up to 90 s to attach.

local TIMEOUT_MS = 90000

-- Fixtures live in Neovim's own temp dir, which Neovim deletes on exit.
local root = vim.fn.tempname()

local function write(rel, lines)
  local path = root .. "/" .. rel
  vim.fn.mkdir(vim.fs.dirname(path), "p")
  vim.fn.writefile(lines, path)
  return path
end

local ISHAPE = "interface IShape { double Area(); }"

local cs_dir = root .. "/cs"
write("cs/Fixture.csproj", {
  '<Project Sdk="Microsoft.NET.Sdk">',
  "  <PropertyGroup>",
  "    <TargetFramework>net10.0</TargetFramework>",
  "  </PropertyGroup>",
  "</Project>",
})
local ishape_cs = write("cs/IShape.cs", { ISHAPE })
write("cs/Square.cs", { "class Square : IShape { public double Area() { return 1.0; } }" })

local py_dir = root .. "/py"
local main_py = write("py/main.py", { "def main() -> None:", '    print("fixture")' })

local function python_project(rel, imports)
  write(rel .. "/pyproject.toml", { "[project]", 'name = "fixture"', 'version = "0.1.0"' })
  local lines = vim.tbl_map(function(module)
    return "import " .. module
  end, imports)
  return write(rel .. "/app.py", lines)
end

local venv_dir = root .. "/pyvenv"
local member_py = python_project("pyvenv/member", { "only_in_venv", "not_installed" })

local linked_dir = root .. "/linked"
local linked_py = python_project("linked/member", { "only_in_linked_venv", "not_installed" })

local late_dir = root .. "/late"
local late_py = python_project("late/member", { "only_in_outer_venv", "only_in_nearer_venv", "not_installed" })

local picked_dir = root .. "/picked"
local picked_py = python_project("picked", { "only_in_project_venv", "only_in_picked_venv", "not_installed" })
local same_pick_dir = root .. "/same-pick"
local same_pick_py =
  python_project("same-pick", { "only_in_other_project_venv", "only_in_picked_venv", "not_installed" })
local venv_picks = root .. "/venv-picks.json"

local ts_dir = root .. "/ts"
write("ts/package.json", { '{ "name": "fixture", "version": "1.0.0", "private": true }' })
local main_ts = write("ts/main.ts", { "export const answer: number = 42;" })

local rs_dir = root .. "/rs"
write("rs/Cargo.toml", { "[package]", 'name = "fixture"', 'version = "0.1.0"', 'edition = "2021"' })
local main_rs = write("rs/src/main.rs", { "fn main() {", '    println!("fixture");', "}" })

local checks = {} ---@type { name: string, fn: fun() }[]

local function check(name, fn)
  checks[#checks + 1] = { name = name, fn = fn }
end

-- :cd into the fixture root first (servers that fall back to the cwd for their root, and csharp-ls, which
-- looks for the .sln/.csproj from its cwd), then edit the file the way a user would.
local function open(dir, file)
  vim.cmd.cd(vim.fn.fnameescape(dir))
  vim.cmd.edit(vim.fn.fnameescape(file))
  return vim.api.nvim_get_current_buf()
end

local function client_names(buf)
  return table.concat(
    vim.tbl_map(function(c)
      return c.name
    end, vim.lsp.get_clients({ bufnr = buf })),
    ", "
  )
end

-- Waits until an initialized client called `name` is attached to `buf`.
local function wait_client(buf, name)
  local client
  local ok = vim.wait(TIMEOUT_MS, function()
    client = vim.lsp.get_clients({ bufnr = buf, name = name })[1]
    return client ~= nil and client.initialized == true and not client:is_stopped()
  end, 200)
  if not ok then
    error(
      string.format(
        "no initialized %s client attached to %s within %d s (filetype=%q, vim.lsp.is_enabled(%q)=%s, attached: [%s])",
        name,
        vim.api.nvim_buf_get_name(buf),
        TIMEOUT_MS / 1000,
        vim.bo[buf].filetype,
        name,
        tostring(vim.lsp.is_enabled(name)),
        client_names(buf)
      ),
      0
    )
  end
  return client
end

local function make_venv(rel, module)
  local venv = root .. "/" .. rel
  local created = vim.system({ "python", "-m", "venv", "--without-pip", venv }):wait()
  if created.code ~= 0 then
    error("python -m venv failed: " .. created.stderr, 0)
  end
  vim.fn.writefile({}, vim.fn.glob(venv .. "/lib/python*/site-packages") .. "/" .. module .. ".py")
  return venv
end

local function expect_unresolved_imports(buf, modules)
  local function pyright_messages()
    local messages = {}
    for _, d in ipairs(vim.diagnostic.get(buf)) do
      if d.source == "Pyright" then
        messages[#messages + 1] = d.message
      end
    end
    return messages
  end
  vim.wait(20000, function()
    return #pyright_messages() > 0
  end, 200)
  local expected = vim.tbl_map(function(module)
    return ('Import "%s" could not be resolved'):format(module)
  end, modules)
  if not vim.deep_equal(pyright_messages(), expected) then
    error("expected " .. vim.inspect(expected) .. ", got " .. vim.inspect(pyright_messages()), 0)
  end
end

local function locations(result)
  if result == nil then
    return {}
  end
  if result.uri or result.targetUri then
    return { result }
  end
  return result
end

-- Preconditions ------------------------------------------------------------------------------------------

check("lazy.nvim is loaded (the LazyVim config ran)", function()
  if not pcall(require, "lazy") then
    error("require('lazy') failed: no LazyVim config on this runtimepath", 0)
  end
end)

check("venv-selector remembers its picks in the fixture dir, not in ~/.cache", function()
  require("venv-selector.config").user_settings.cache.file = venv_picks
end)

-- C# -----------------------------------------------------------------------------------------------------

local cs_buf, cs_client

check("csharp_ls attaches to IShape.cs in a .csproj project", function()
  cs_buf = open(cs_dir, ishape_cs)
  cs_client = wait_client(cs_buf, "csharp_ls")
end)

check("csharp_ls textDocument/implementation on IShape.Area returns Square.cs", function()
  local params = {
    textDocument = { uri = vim.uri_from_bufnr(cs_buf) },
    -- 0-based; the fixture line is ASCII, so the byte column equals the UTF-16/UTF-8/UTF-32 one.
    position = { line = 0, character = ISHAPE:find("Area", 1, true) - 1 },
  }
  -- csharp-ls answers before it has finished loading the project, so ask again until the deadline.
  local deadline = vim.uv.hrtime() + TIMEOUT_MS * 1e6
  local last = "no response"
  while true do
    local remaining = math.floor((deadline - vim.uv.hrtime()) / 1e6)
    if remaining <= 0 then
      break
    end
    local resp, err = cs_client:request_sync("textDocument/implementation", params, math.min(remaining, 20000), cs_buf)
    if resp == nil then
      last = "request failed: " .. tostring(err)
    elseif resp.err then
      last = "error response: " .. vim.inspect(resp.err)
    else
      for _, loc in ipairs(locations(resp.result)) do
        if (loc.uri or loc.targetUri):match("/Square%.cs$") then
          return
        end
      end
      last = "result: " .. vim.inspect(resp.result)
    end
    vim.wait(1000)
  end
  error(string.format("no location in Square.cs within %d s; last %s", TIMEOUT_MS / 1000, last), 0)
end)

-- Python -------------------------------------------------------------------------------------------------

check("pyright attaches to main.py", function()
  wait_client(open(py_dir, main_py), "pyright")
end)

check("pyright resolves imports from the nearest .venv at or above the project root", function()
  make_venv("pyvenv/.venv", "only_in_venv")
  local buf = open(venv_dir, member_py)
  wait_client(buf, "pyright")
  expect_unresolved_imports(buf, { "not_installed" })
end)

check("pyright uses a symlinked .venv and passes over a nearer one with no interpreter", function()
  local venv = make_venv("linked/env", "only_in_linked_venv")
  assert(vim.uv.fs_symlink(venv, linked_dir .. "/.venv"))
  vim.fn.mkdir(linked_dir .. "/member/.venv", "p")
  local buf = open(linked_dir, linked_py)
  wait_client(buf, "pyright")
  expect_unresolved_imports(buf, { "not_installed" })
end)

check("pyright uses a nearer .venv created later after :lsp restart", function()
  make_venv("late/.venv", "only_in_outer_venv")
  local buf = open(late_dir, late_py)
  local before = wait_client(buf, "pyright")
  expect_unresolved_imports(buf, { "only_in_nearer_venv", "not_installed" })

  make_venv("late/member/.venv", "only_in_nearer_venv")
  vim.cmd.lsp("restart")
  local stopped = vim.wait(TIMEOUT_MS, function()
    return vim.lsp.get_client_by_id(before.id) == nil
  end, 200)
  if not stopped then
    error(":lsp restart did not stop the running pyright client", 0)
  end
  wait_client(buf, "pyright")
  expect_unresolved_imports(buf, { "only_in_outer_venv", "not_installed" })
end)

check("pyright keeps venv-selector picks remembered from an earlier session over each project's .venv", function()
  make_venv("picked/.venv", "only_in_project_venv")
  make_venv("same-pick/.venv", "only_in_other_project_venv")
  local chosen = make_venv("chosen", "only_in_picked_venv")
  local pick = { value = chosen .. "/bin/python", type = "venv" }
  local picks = {
    [assert(vim.uv.fs_realpath(picked_dir))] = pick,
    [assert(vim.uv.fs_realpath(same_pick_dir))] = pick,
  }
  vim.fn.writefile({ vim.json.encode(picks) }, venv_picks)

  local buf = open(picked_dir, picked_py)
  wait_client(buf, "pyright")
  expect_unresolved_imports(buf, { "only_in_project_venv", "not_installed" })

  local other_buf = open(same_pick_dir, same_pick_py)
  wait_client(other_buf, "pyright")
  expect_unresolved_imports(other_buf, { "only_in_other_project_venv", "not_installed" })
end)

-- TypeScript ---------------------------------------------------------------------------------------------

check("vtsls attaches to main.ts in a package.json project", function()
  wait_client(open(ts_dir, main_ts), "vtsls")
end)

-- Rust ---------------------------------------------------------------------------------------------------

check("rust-analyzer attaches to src/main.rs in a Cargo project", function()
  wait_client(open(rs_dir, main_rs), "rust-analyzer")
end)

-- Runner -------------------------------------------------------------------------------------------------

local function out(line)
  io.stdout:write(line .. "\n")
  io.stdout:flush()
end

local function run()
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
end

local function start()
  vim.schedule(function()
    local ok, err = pcall(run)
    if not ok then
      out("FAIL - runner: " .. tostring(err))
      vim.cmd("cquit 1")
    end
  end)
end

-- -c commands run before VimEnter. Run after it, from the event loop, so the session is in the state a user
-- opening a file is in (v:vim_did_enter = 1: vim.lsp.enable re-fires FileType for already open buffers).
if vim.v.vim_did_enter == 1 then
  start()
else
  vim.api.nvim_create_autocmd("VimEnter", { once = true, callback = start })
end
