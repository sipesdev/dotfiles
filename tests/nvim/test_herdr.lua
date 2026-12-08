-- Tests for user.herdr: which herdr pane holds the Claude for this tab or directory, and focusing it.
-- focus_claude runs against a fake `herdr` on PATH (and HERDR_BIN_PATH); HERDR_SOCKET_PATH points at a
-- socket that does not exist, so even a real herdr binary could not reach the live session.
--
-- Run from the repo root: nvim --clean -l tests/nvim/test_herdr.lua
package.path = "nvim/.config/nvim/lua/?.lua;" .. package.path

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

if failed > 0 then
  os.exit(1)
end
