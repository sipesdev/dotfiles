-- Tests for user.herdr: which herdr pane holds the Claude for this tab or directory, and focusing it;
-- claiming and releasing this pane's right-clicks.
-- focus_claude runs against a fake `herdr` on PATH (and HERDR_BIN_PATH); route_right_click against a
-- stubbed vim.system.
--
-- Run from the repo root: nvim --clean -l tests/nvim/test_herdr.lua
package.path = "nvim/.config/nvim/lua/?.lua;" .. package.path

-- Keep the whole process away from the live herdr session, including anything that runs at exit
-- (a VimLeavePre release): no inherited pane, tab or parent Neovim, and a socket that does not exist.
vim.env.HERDR_SOCKET_PATH = vim.fn.tempname() .. "-no-server.sock"
vim.env.HERDR_PANE_ID = nil
vim.env.HERDR_TAB_ID = nil
vim.env.NVIM = nil

local failed = 0
local function test(name, fn)
  local ok, err = pcall(fn)
  if not ok then
    failed = failed + 1
    io.stderr:write(("FAIL: %s\n  %s\n"):format(name, tostring(err)))
  end
end

local function eq(actual, expected, what)
  assert(
    vim.deep_equal(actual, expected),
    ("%s: expected %s, got %s"):format(what, vim.inspect(expected), vim.inspect(actual))
  )
end

local ok, H = pcall(require, "user.herdr")
if not ok then
  io.stderr:write(("FAIL: require('user.herdr') loads\n  %s\n"):format(tostring(H)))
  os.exit(1)
end

-- One entry of `herdr agent list`'s .result.agents (the fields the pick reads).
local function agent(name, tab_id, cwd, pane_id)
  return { agent = name, tab_id = tab_id, cwd = cwd, pane_id = pane_id }
end

-- pick_claude_pane

test("a lone claude in another tab with the same cwd is picked", function()
  eq(H.pick_claude_pane({ agent("claude", "t2", "/x", "p5") }, "t1", "/x"), "p5", "pane")
end)

test("a claude in the same tab beats a same-cwd claude in another tab", function()
  local agents = { agent("claude", "t2", "/x", "p5"), agent("claude", "t1", "/z", "p2") }
  eq(H.pick_claude_pane(agents, "t1", "/x"), "p2", "pane")
end)

test("with no claude in the tab the cwd match in another tab is picked", function()
  local agents = { agent("claude", "t2", "/x", "p5"), agent("claude", "t1", "/z", "p2") }
  eq(H.pick_claude_pane(agents, "t9", "/x"), "p5", "pane")
end)

test("a nil tab_id falls back to the cwd match", function()
  local agents = { agent("claude", "t1", "/z", "p2"), agent("claude", "t2", "/x", "p5") }
  eq(H.pick_claude_pane(agents, nil, "/x"), "p5", "pane")
end)

test("of two claudes in the tab the cwd match wins over the first", function()
  local agents = { agent("claude", "t1", "/z", "p2"), agent("claude", "t1", "/x", "p3") }
  eq(H.pick_claude_pane(agents, "t1", "/x"), "p3", "pane")
end)

test("of two claudes in the tab, neither in the cwd, the first is picked", function()
  local agents = { agent("claude", "t1", "/a", "p2"), agent("claude", "t1", "/b", "p3") }
  eq(H.pick_claude_pane(agents, "t1", "/x"), "p2", "pane")
end)

test("a claude in neither the tab nor the cwd is not picked", function()
  eq(H.pick_claude_pane({ agent("claude", "t2", "/z", "p5") }, "t1", "/x"), nil, "pane")
end)

test("non-claude agents are never picked", function()
  eq(H.pick_claude_pane({ agent("codex", "t1", "/x", "p1") }, "t1", "/x"), nil, "codex only")
  local agents = { agent("codex", "t1", "/x", "p1"), agent("claude", "t2", "/x", "p5") }
  eq(H.pick_claude_pane(agents, "t1", "/x"), "p5", "codex in the tab, claude in the cwd")
end)

test("nil and empty agent lists pick nothing", function()
  eq(H.pick_claude_pane(nil, "t1", "/x"), nil, "nil agents")
  eq(H.pick_claude_pane({}, "t1", "/x"), nil, "empty agents")
end)

-- focus_claude

local ENV = { "PATH", "HERDR_BIN_PATH", "HERDR_SOCKET_PATH", "HERDR_PANE_ID", "HERDR_TAB_ID" }

-- Runs fn(herdr) with cwd in a fresh directory and a fake herdr whose `agent list` answers with
-- make_agents(cwd) and which logs every invocation's arguments. env sets HERDR_PANE_ID and
-- HERDR_TAB_ID (nil unsets). vim.notify is captured into herdr.notes. Everything is restored after.
local function with_herdr(env, make_agents, fn)
  local dir = vim.fn.tempname()
  local bin = dir .. "/bin"
  local work = dir .. "/work"
  vim.fn.mkdir(bin, "p")
  vim.fn.mkdir(work, "p")
  local saved_env = {}
  for _, name in ipairs(ENV) do
    saved_env[name] = vim.env[name]
  end
  local saved_cwd = vim.fn.getcwd()
  local saved_notify = vim.notify

  vim.fn.chdir(work)
  local cwd = vim.fn.getcwd()
  local list = dir .. "/agent-list.json"
  local log = dir .. "/calls"
  vim.fn.writefile({
    vim.json.encode({ id = "cli:agent:list", result = { type = "agent_list", agents = make_agents(cwd) } }),
  }, list)
  local shim = bin .. "/herdr"
  vim.fn.writefile({
    "#!/bin/sh",
    ("printf '%%s\\n' \"$*\" >> '%s'"):format(log),
    ('if [ "$1 $2" = "agent list" ]; then cat \'%s\'; fi'):format(list),
  }, shim)
  vim.fn.setfperm(shim, "rwxr-xr-x")

  vim.env.PATH = bin .. ":" .. saved_env.PATH
  vim.env.HERDR_BIN_PATH = shim
  vim.env.HERDR_SOCKET_PATH = dir .. "/no-server.sock"
  vim.env.HERDR_PANE_ID = env.pane
  vim.env.HERDR_TAB_ID = env.tab
  local herdr = { notes = {} }
  function herdr.calls()
    return vim.fn.filereadable(log) == 1 and vim.fn.readfile(log) or {}
  end
  vim.notify = function(msg, level)
    table.insert(herdr.notes, { msg = msg, level = level })
  end

  local ok, err = pcall(fn, herdr)

  vim.notify = saved_notify
  vim.fn.chdir(saved_cwd)
  for _, name in ipairs(ENV) do
    vim.env[name] = saved_env[name]
  end
  vim.fn.delete(dir, "rf")
  if not ok then
    error(err, 0)
  end
end

test("focus_claude outside herdr (no HERDR_PANE_ID) warns, returns false and runs no herdr command", function()
  with_herdr({ pane = nil, tab = "t1" }, function(cwd)
    return { agent("claude", "t1", cwd, "p3") }
  end, function(herdr)
    eq(H.focus_claude(), false, "return value")
    eq(#herdr.notes, 1, "vim.notify call count")
    eq(herdr.notes[1].level, vim.log.levels.WARN, "notify level")
    eq(herdr.calls(), {}, "herdr invocations")
  end)
end)

test("focus_claude focuses the claude picked for HERDR_TAB_ID and the cwd", function()
  with_herdr({ pane = "p1", tab = "t1" }, function(cwd)
    return {
      agent("codex", "t1", cwd, "p4"),
      agent("claude", "t2", cwd, "p5"),
      agent("claude", "t1", "/elsewhere", "p2"),
      agent("claude", "t1", cwd, "p3"),
    }
  end, function(herdr)
    eq(H.focus_claude(), true, "return value")
    eq(herdr.calls(), { "agent list", "agent focus p3" }, "herdr invocations")
  end)
end)

test("focus_claude with no claude in the tab or cwd says so and focuses nothing", function()
  with_herdr({ pane = "p1", tab = "t1" }, function(cwd)
    return { agent("codex", "t1", cwd, "p4"), agent("claude", "t2", "/elsewhere", "p5") }
  end, function(herdr)
    eq(H.focus_claude(), false, "return value")
    eq(herdr.calls(), { "agent list" }, "herdr invocations")
    eq(
      vim.tbl_map(function(note)
        return note.msg
      end, herdr.notes),
      { "No Claude pane in this herdr tab or directory" },
      "notifications"
    )
  end)
end)

-- route_right_click

local ROUTE_ENV = { "HERDR_PANE_ID", "NVIM", "HERDR_SOCKET_PATH" }
local PANE = "w9:p7"
local NESTED = "/run/user/1000/nvim.4242.0"

local function route_argv(target)
  return { "herdr", "pane", "input", "--pane", PANE, "--right-click", target }
end

-- Runs fn(R, sys) against R, a freshly loaded user.herdr (the claim is module state, so each run starts
-- with nothing claimed), with vim.system replaced by a recorder and HERDR_PANE_ID / NVIM set from env
-- (nil unsets). Each vim.system call answers with the exit code in sys.code at the time of the call,
-- initially `code`; "throw" raises the way the real vim.system does when herdr is not on PATH. sys.calls
-- holds { argv, opts, timeout } per call (timeout is what :wait() got); sys.notes the vim.notify calls.
-- vim.system, vim.notify, the env and package.loaded are restored afterwards.
local function with_system(env, code, fn)
  local saved_env = {}
  for _, name in ipairs(ROUTE_ENV) do
    saved_env[name] = vim.env[name]
  end
  local saved_system, saved_notify = vim.system, vim.notify
  local sys = { calls = {}, notes = {}, code = code }

  vim.env.HERDR_SOCKET_PATH = vim.fn.tempname() .. "-no-server.sock"
  vim.env.HERDR_PANE_ID = env.pane
  vim.env.NVIM = env.nvim
  vim.system = function(argv, opts)
    local call = { argv = argv, opts = opts }
    table.insert(sys.calls, call)
    if sys.code == "throw" then
      error("vim/_core/system:324: ENOENT: no such file or directory (cmd): 'herdr'", 0)
    end
    local exit_code = sys.code
    return {
      wait = function(_, timeout)
        call.timeout = timeout
        return { code = exit_code, signal = 0, stdout = "", stderr = "" }
      end,
    }
  end
  vim.notify = function(msg, level)
    table.insert(sys.notes, { msg = msg, level = level })
  end

  local ok, err = pcall(function()
    package.loaded["user.herdr"] = nil
    fn(require("user.herdr"), sys)
  end)

  package.loaded["user.herdr"] = H
  vim.system, vim.notify = saved_system, saved_notify
  for _, name in ipairs(ROUTE_ENV) do
    vim.env[name] = saved_env[name]
  end
  if not ok then
    error(err, 0)
  end
end

-- The --right-click target of every vim.system call, in order.
local function routed(sys)
  return vim.tbl_map(function(call)
    return call.argv[#call.argv]
  end, sys.calls)
end

test("route_right_click('pane') in a herdr pane runs herdr pane input for this pane and returns true", function()
  with_system({ pane = PANE, nvim = nil }, 0, function(R, sys)
    eq(R.route_right_click("pane"), true, "return value")
    eq(#sys.calls, 1, "vim.system call count")
    eq(sys.calls[1].argv, route_argv("pane"), "argv")
    eq(sys.calls[1].opts, { text = true }, "vim.system opts")
    eq(sys.calls[1].timeout, 1000, "wait() timeout in ms")
  end)
end)

test("route_right_click('herdr') after a successful 'pane' claim hands the pane back to herdr", function()
  with_system({ pane = PANE, nvim = nil }, 0, function(R, sys)
    eq(R.route_right_click("pane"), true, "claim return value")
    eq(R.route_right_click("herdr"), true, "release return value")
    eq(#sys.calls, 2, "vim.system call count")
    eq(sys.calls[2].argv, route_argv("herdr"), "release argv")
    eq(sys.calls[2].opts, { text = true }, "release vim.system opts")
    eq(sys.calls[2].timeout, 1000, "release wait() timeout in ms")
  end)
end)

test("route_right_click('herdr') with nothing claimed by this process runs nothing and returns false", function()
  with_system({ pane = PANE, nvim = nil }, 0, function(R, sys)
    eq(R.route_right_click("herdr"), false, "return value")
    eq(sys.calls, {}, "vim.system calls")
    eq(sys.notes, {}, "notifications")
  end)
end)

test("a second route_right_click('herdr') after a release runs nothing: the release clears the claim", function()
  with_system({ pane = PANE, nvim = nil }, 0, function(R, sys)
    eq(R.route_right_click("pane"), true, "claim return value")
    eq(R.route_right_click("herdr"), true, "first release return value")
    eq(R.route_right_click("herdr"), false, "second release return value")
    eq(routed(sys), { "pane", "herdr" }, "routed targets")
  end)
end)

test("a failed claim (non-zero exit or vim.system throwing) is not a claim: a later 'herdr' runs nothing", function()
  for _, failure in ipairs({ { "exit 1", 1 }, { "vim.system throws", "throw" } }) do
    with_system({ pane = PANE, nvim = nil }, failure[2], function(R, sys)
      eq(R.route_right_click("pane"), false, failure[1] .. ": claim return value")
      sys.code = 0
      eq(R.route_right_click("herdr"), false, failure[1] .. ": release return value")
      eq(routed(sys), { "pane" }, failure[1] .. ": routed targets")
    end)
  end
end)

test("a failed release keeps the claim: the next 'herdr' runs again and returns true", function()
  with_system({ pane = PANE, nvim = nil }, 0, function(R, sys)
    eq(R.route_right_click("pane"), true, "claim return value")
    sys.code = 1
    eq(R.route_right_click("herdr"), false, "failed release return value")
    sys.code = 0
    eq(R.route_right_click("herdr"), true, "retried release return value")
    eq(routed(sys), { "pane", "herdr", "herdr" }, "routed targets")
  end)
end)

test("claiming twice then releasing twice releases once: the claim is a flag, not a counter", function()
  with_system({ pane = PANE, nvim = nil }, 0, function(R, sys)
    eq(R.route_right_click("pane"), true, "first claim return value")
    eq(R.route_right_click("pane"), true, "second claim return value")
    eq(R.route_right_click("herdr"), true, "first release return value")
    eq(R.route_right_click("herdr"), false, "second release return value")
    local releases = vim.tbl_filter(function(target)
      return target == "herdr"
    end, routed(sys))
    eq(#releases, 1, "--right-click herdr runs")
  end)
end)

test("route_right_click returns false when herdr exits non-zero, without a notification", function()
  with_system({ pane = PANE, nvim = nil }, 1, function(R, sys)
    eq(R.route_right_click("pane"), false, "return value")
    eq(#sys.calls, 1, "vim.system call count")
    eq(sys.notes, {}, "notifications")
  end)
end)

test("route_right_click outside herdr (HERDR_PANE_ID unset or empty) runs nothing, returns false, is silent", function()
  for _, case in ipairs({ { "unset", nil }, { "empty", "" } }) do
    with_system({ pane = case[2], nvim = nil }, 0, function(R, sys)
      eq(R.route_right_click("pane"), false, "HERDR_PANE_ID " .. case[1] .. ": return value")
      eq(sys.calls, {}, "HERDR_PANE_ID " .. case[1] .. ": vim.system calls")
      eq(sys.notes, {}, "HERDR_PANE_ID " .. case[1] .. ": notifications")
    end)
  end
end)

test("route_right_click in a Neovim nested in another's :terminal (NVIM set) runs nothing and returns false", function()
  with_system({ pane = PANE, nvim = NESTED }, 0, function(R, sys)
    eq(R.route_right_click("pane"), false, "return value")
    eq(sys.calls, {}, "vim.system calls")
  end)
end)

test("route_right_click raises on a target other than pane or herdr, in or out of herdr, and runs nothing", function()
  -- Otherwise pcall would count calling a missing function as the expected error.
  eq(type(H.route_right_click), "function", "type(route_right_click)")
  local envs = {
    { "in a herdr pane", { pane = PANE, nvim = nil } },
    { "HERDR_PANE_ID unset", { pane = nil, nvim = nil } },
    { "NVIM set", { pane = PANE, nvim = NESTED } },
  }
  local targets = { { '"mouse"', "mouse" }, { '"Pane"', "Pane" }, { '""', "" }, { "nil", nil } }
  local bad = {}
  for _, env in ipairs(envs) do
    for _, target in ipairs(targets) do
      with_system(env[2], 0, function(R, sys)
        local case = ("target %s, %s"):format(target[1], env[1])
        if pcall(R.route_right_click, target[2]) then
          table.insert(bad, case .. ": did not raise")
        end
        if #sys.calls > 0 then
          table.insert(bad, case .. ": ran vim.system")
        end
      end)
    end
  end
  eq(bad, {}, "bad-target cases that did not just raise")
end)

test("route_right_click returns false silently when vim.system throws (herdr not on PATH)", function()
  with_system({ pane = PANE, nvim = nil }, "throw", function(R, sys)
    local ok, result = pcall(R.route_right_click, "pane")
    assert(ok, "route_right_click raised: " .. tostring(result))
    eq(result, false, "return value")
    eq(sys.notes, {}, "notifications")
  end)
end)

if failed > 0 then
  os.exit(1)
end
