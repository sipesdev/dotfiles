-- Finds and focuses the herdr pane running Claude Code for this tab or directory.
local M = {}

-- agents is `herdr agent list`'s .result.agents. Among the claude agents: one in tab_id (preferring this
-- cwd), else one in this cwd. Returns its pane_id.
function M.pick_claude_pane(agents, tab_id, cwd)
  local in_tab, claudes = {}, {}
  for _, entry in ipairs(agents or {}) do
    if entry.agent == "claude" then
      if tab_id and entry.tab_id == tab_id then
        table.insert(in_tab, entry)
      end
      table.insert(claudes, entry)
    end
  end

  for _, entry in ipairs(in_tab) do
    if entry.cwd == cwd then
      return entry.pane_id
    end
  end
  if in_tab[1] then
    return in_tab[1].pane_id
  end
  for _, entry in ipairs(claudes) do
    if entry.cwd == cwd then
      return entry.pane_id
    end
  end
end

local function warn(msg)
  vim.notify(msg, vim.log.levels.WARN)
end

-- Runs herdr with args; returns the completed process or nil (after a notice) when it cannot run or fails.
local function herdr(args)
  local cmd = vim.list_extend({ "herdr" }, args)
  local ok, proc = pcall(vim.system, cmd, { text = true })
  if not ok then
    warn("herdr is not available: " .. tostring(proc))
    return nil
  end
  local result = proc:wait()
  if result.code ~= 0 then
    warn(("herdr %s failed: %s"):format(table.concat(args, " "), vim.trim(result.stderr or "")))
    return nil
  end
  return result
end

-- Focuses the Claude pane for this herdr tab or directory. Returns true when the focus command succeeded.
function M.focus_claude()
  if not vim.env.HERDR_PANE_ID then
    warn("Not running inside herdr")
    return false
  end

  local listed = herdr({ "agent", "list" })
  if not listed then
    return false
  end
  local ok, decoded = pcall(vim.json.decode, listed.stdout)
  if not ok then
    warn("Could not parse herdr agent list")
    return false
  end

  local agents = type(decoded) == "table" and type(decoded.result) == "table" and decoded.result.agents or nil
  local pane_id = M.pick_claude_pane(agents, vim.env.HERDR_TAB_ID, vim.fn.getcwd())
  if not pane_id then
    warn("No Claude pane in this herdr tab or directory")
    return false
  end

  return herdr({ "agent", "focus", pane_id }) ~= nil
end

return M
