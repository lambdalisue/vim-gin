-- What the statusline of a vim-gin view shows, as parts the host lays out:
-- the view, how many commits are selected, what the line under the cursor
-- stands for, and the worktree.

local commit = require("gin.commit")
local selection = require("gin.selection")
local view = require("gin.view")

local M = {}

---@class gin.StatuslineHere
---@field root string the name of the worktree's directory
---@field branch string the branch checked out, as gin.component tells
---@field traffic string
---@field state string

---@class gin.StatuslineParts
---@field view string
---@field editable boolean a buffer to edit and hand back to git
---@field selected integer the commits selected in its worktree
---@field tally? string what the lines of the view come to
---@field commit? gin.CommitSummary the commit of the line under the cursor
---@field here? gin.StatuslineHere the worktree, when asked for with `gin`

---The parts of the statusline of `bufnr`, or nil when it is no view, or one
---not read yet. With `gin`, the state of the worktree is told as well, and
---git is asked in the background for what is not known yet. `lnum` is the line
---of the cursor in the window drawn, which may not be the one the host takes
---for the buffer when several show it.
---@param host gin.Host
---@param bufnr integer
---@param gin? gin.Api
---@param lnum? integer
---@return gin.StatuslineParts?
function M.parts(host, bufnr, gin, lnum)
  local meta = view.meta(host, bufnr)
  if not meta then
    return nil
  end
  local root = meta.parsed.root
  local def = view.get(meta.view)
  lnum = lnum or host.line(bufnr)
  local here
  if gin then
    here = { root = root:match("([^/]+)/*$") or root }
    for _, name in ipairs({ "branch", "traffic", "state" }) do
      here[name] = gin.component(name)
    end
  end
  return {
    view = meta.view,
    editable = def.editable == true,
    tally = def.tally and def.tally(meta, require("gin.glyph").resolve(host)) or nil,
    selected = #selection.list(host, root),
    commit = lnum and commit.at(host, meta, lnum, gin) or nil,
    here = here,
  }
end

return M
