-- A file in the index between what it is compared with and the file of the
-- worktree, to choose by hunk or by line what the next commit takes.

local edit = require("gin.view.edit")
local panes = require("gin.view.panes")

local actions = {}
panes.actions(actions, "the commit", "WORKTREE")

---@type gin.View
return {
  title = { "patch" },
  filetype = "gin-patch",
  editable = true,
  content = true,
  fetch = edit.fetch,
  detect = edit.detect,
  write = function(gin, host, bufnr, parsed)
    edit.write(gin, host, bufnr, parsed)
    panes.leave(host, bufnr, panes.status_of(host, parsed.root))
  end,
  actions = actions,
  keys = panes.KEYS,
}
