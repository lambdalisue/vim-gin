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
    local status
    for _, buf in ipairs(host.buffers()) do
      local found = require("gin.bufname").parse(buf.name)
      if found and found.params.view == "status" and found.root == parsed.root then
        status = buf.bufnr
      end
    end
    panes.leave(host, bufnr, status)
  end,
  actions = actions,
  keys = panes.KEYS,
}
