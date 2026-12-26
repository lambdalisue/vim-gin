-- Statusline components: short strings about the worktree of the current
-- buffer. Reading one never runs git; it returns what the last refresh found
-- and asks for a refresh, which runs in the background without taking a lock.

local git = require("gin.git")
local operation = require("gin.operation")

local M = {}

-- A component shown longer than this is refreshed when it is next read. Buffer
-- switches, focus and git commands refresh it sooner; this only catches what
-- changes the repository while the editor keeps focus, such as an agent.
local TTL = 30000

---The components, by name, and what each shows.
M.NAMES = {
  branch = "the branch checked out, the one being rebased, or the commit in parentheses",
  upstream = "the branch it is set to push to and pull from",
  traffic = "how far the branch is ahead (↑) of and behind (↓) its upstream",
  state = "what git is in the middle of, such as REBASE 3/7",
  worktree = "the name of the worktree's directory",
  root = "the path of the worktree",
}

---Per host, per worktree root: the values found and when.
---@type table<gin.Host, table<string, { values?: table<string, string>, time?: number, running?: boolean, again?: boolean, scheduled?: boolean, wanted?: boolean }>>
local states = setmetatable({}, { __mode = "k" })

---Per host, per buffer name and directory: the worktree root, or false
---outside any worktree. A statusline reads components on every redraw, and
---looking for the root walks up the directory tree.
---@type table<gin.Host, table<string, string|false>>
local roots = setmetatable({}, { __mode = "k" })

---@param host gin.Host
---@return string?
local function root_of(host)
  roots[host] = roots[host] or {}
  local key = host.bufname() .. "\n" .. host.cwd()
  local root = roots[host][key]
  if root == nil then
    root = git.root(host) or false
    roots[host][key] = root
  end
  return root or nil
end

---@param host gin.Host
---@param root string
local function state(host, root)
  states[host] = states[host] or {}
  local s = states[host][root]
  if not s then
    s = {}
    states[host][root] = s
  end
  return s
end

---@param text string what for-each-ref prints of %(upstream:track)
---@return string
local function traffic(text)
  local ahead, behind = text:match("ahead (%d+)"), text:match("behind (%d+)")
  return (ahead and "↑" .. ahead or "") .. (behind and "↓" .. behind or "")
end

---Find out the components of the worktree at `root`.
---@param gin gin.Api
---@param host gin.Host
---@param root string
---@param done fun(values: table<string, string>)
local function compute(gin, host, root, done)
  local going_on = operation.read(host, root)
  local values = {
    branch = "",
    upstream = "",
    traffic = "",
    state = going_on and operation.label(going_on) or "",
    worktree = root:match("([^/]+)/*$") or root,
    root = root,
  }
  local function line_of(result)
    return result.code == 0 and result.stdout:match("^[^\n]*") or ""
  end
  gin.git({ "symbolic-ref", "--quiet", "HEAD" }, { cwd = root }, function(symbolic)
    local branch = line_of(symbolic):gsub("^refs/heads/", "")
    if branch == "" then
      gin.git({ "rev-parse", "--short", "HEAD" }, { cwd = root }, function(result)
        local id = line_of(result)
        values.branch = going_on and going_on.branch or id ~= "" and "(" .. id .. ")" or ""
        done(values)
      end)
      return
    end
    values.branch = branch
    gin.git({
      "for-each-ref",
      "--format=%(upstream:lstrip=2)%1f%(upstream:track,nobracket)",
      "refs/heads/" .. branch,
    }, { cwd = root }, function(result)
      local upstream, track = line_of(result):match("^(.-)\031(.*)$")
      values.upstream, values.traffic = upstream or "", traffic(track or "")
      done(values)
    end)
  end)
end

---Refresh the components of the worktree at `root` in the background, and
---fire User GinComponentPost when any of them changed. Asked while a refresh
---is running, it refreshes once more after that one, which may have looked
---before the repository changed.
---@param gin gin.Api
---@param host gin.Host
---@param root string
function M.refresh(gin, host, root)
  local s = state(host, root)
  if s.running then
    s.again = true
    return
  end
  s.running = true
  compute(gin, host, root, function(values)
    s.running = false
    s.time = host.now()
    local changed = not s.values
    for name, value in pairs(values) do
      changed = changed or s.values[name] ~= value
    end
    s.values = values
    if changed then
      host.doautocmd("GinComponentPost")
    end
    if s.again then
      s.again = false
      M.refresh(gin, host, root)
    end
  end)
end

---The component `name` for the current buffer's worktree: what the last
---refresh found, "" before that or outside any worktree. When that is
---missing or old, a refresh is scheduled; reading never runs git itself, so
---a statusline may call this freely.
---@param gin gin.Api
---@param host gin.Host
---@param name string
---@return string
function M.get(gin, host, name)
  if not M.NAMES[name] then
    return ""
  end
  local root = root_of(host)
  if not root then
    return ""
  end
  local s = state(host, root)
  -- Only a worktree whose components are read is ever refreshed.
  s.wanted = true
  if not s.running and not s.scheduled and (not s.time or host.now() - s.time >= TTL) then
    -- The statusline may be drawn many times before the refresh starts.
    s.scheduled = true
    host.defer(0, function()
      s.scheduled = false
      M.refresh(gin, host, root)
    end)
  end
  return s.values and s.values[name] or ""
end

-- Switching buffers in quick succession refreshes once in this long.
local TOUCH_INTERVAL = 500

---Refresh the components of the current buffer's worktree now, as after
---switching buffers, unless that was just done; with `force`, as once git
---changed the repository, refresh regardless. A worktree whose components
---were never read is left alone, so that nobody who does not show them pays
---for running git.
---@param gin gin.Api
---@param host gin.Host
---@param force? boolean
function M.touch(gin, host, force)
  -- Every read looks for a root first, found or not, so no roots means no
  -- component was ever read.
  if not roots[host] then
    return
  end
  -- Components read here outside any worktree are wanted in the worktree
  -- made here since.
  local outside = roots[host][host.bufname() .. "\n" .. host.cwd()] == false
  -- A worktree may have been made or removed since the roots were found.
  roots[host] = nil
  local root = root_of(host)
  if not root then
    return
  end
  local s = (states[host] or {})[root]
  if outside then
    s = state(host, root)
    s.wanted = true
  end
  if not s or not s.wanted then
    return
  end
  if not force and s.time and host.now() - s.time < TOUCH_INTERVAL then
    return
  end
  M.refresh(gin, host, root)
end

return M
