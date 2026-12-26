-- What git is in the middle of in a worktree, such as a rebase stopped by a
-- conflict, read from the files it goes on from: no command tells it without
-- looking at every file of the worktree.

local worktree = require("gin.worktree")

local M = {}

---@class gin.Operation
---@field kind "rebase"|"am"|"merge"|"cherry-pick"|"revert"|"bisect"
---@field step? integer
---@field total? integer
---@field branch? string the branch rebased
---@field onto? string the commit rebased onto

---The directory holding what git keeps of the worktree at `root` alone.
---@param host gin.Host
---@param root string
---@return string
function M.directory(host, root)
  local path = root .. "/.git"
  local link = host.is_file(path) and (host.read_file(path) or ""):match("^gitdir: ([^\n]*)")
  return link and worktree.absolute(link, root) or path
end

---@param host gin.Host
---@param root string
---@return gin.Operation?
function M.read(host, root)
  local dir = M.directory(host, root) .. "/"
  local function read(name)
    local content = host.is_file(dir .. name) and host.read_file(dir .. name)
    return content and content:match("^[^\n]*") or nil
  end
  if read("rebase-merge/end") or read("rebase-merge/head-name") then
    return {
      kind = "rebase",
      step = tonumber(read("rebase-merge/msgnum")),
      total = tonumber(read("rebase-merge/end")),
      branch = (read("rebase-merge/head-name") or ""):match("^refs/heads/(.+)$"),
      onto = read("rebase-merge/onto"),
    }
  elseif read("rebase-apply/last") then
    return {
      kind = read("rebase-apply/applying") and "am" or "rebase",
      step = tonumber(read("rebase-apply/next")),
      total = tonumber(read("rebase-apply/last")),
      branch = (read("rebase-apply/head-name") or ""):match("^refs/heads/(.+)$"),
      onto = read("rebase-apply/onto"),
    }
  end
  local todo = (read("sequencer/todo") or ""):match("^%l+")
  if read("MERGE_HEAD") then
    return { kind = "merge" }
  elseif read("CHERRY_PICK_HEAD") or todo == "pick" then
    return { kind = "cherry-pick" }
  elseif read("REVERT_HEAD") or todo == "revert" then
    return { kind = "revert" }
  elseif read("BISECT_LOG") then
    return { kind = "bisect" }
  end
  return nil
end

---What the bisection going on in the worktree at `root` calls a commit
---before the change looked for, and one after it.
---@param host gin.Host
---@param root string
---@return { good: string, bad: string }
function M.terms(host, root)
  local path = M.directory(host, root) .. "/BISECT_TERMS"
  local content = host.is_file(path) and host.read_file(path) or ""
  local bad, good = content:match("^([^\n]+)\n([^\n]+)")
  return { good = good or "good", bad = bad or "bad" }
end

---@param operation gin.Operation
---@return string
function M.label(operation)
  local label = operation.kind:upper()
  if operation.step and operation.total then
    label = ("%s %d/%d"):format(label, operation.step, operation.total)
  end
  return label
end

return M
