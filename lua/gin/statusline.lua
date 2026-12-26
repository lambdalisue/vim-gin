-- What the statusline of a vim-gin view shows, as parts the host lays out:
-- the view, how many commits are selected, and the worktree.

local view = require("gin.view")
local selection = require("gin.selection")

local M = {}

---@class gin.StatuslineHere
---@field root string the name of the worktree's directory

---@class gin.StatuslineParts
---@field view string
---@field editable boolean a buffer to edit and hand back to git
---@field selected integer the commits selected in its worktree
---@field here? gin.StatuslineHere the worktree, when asked for with `here`

---The parts of the statusline of `bufnr`, or nil when it is no view, or one
---not read yet. With `here`, the worktree is told as well.
---@param host gin.Host
---@param bufnr integer
---@param here? boolean
---@return gin.StatuslineParts?
function M.parts(host, bufnr, here)
  local meta = view.meta(host, bufnr)
  if not meta then
    return nil
  end
  local root = meta.parsed.root
  return {
    view = meta.view,
    editable = view.get(meta.view).editable == true,
    selected = #selection.list(host, root),
    here = here and { root = root:match("([^/]+)/*$") or root } or nil,
  }
end

return M
