-- :GinPatch: the three panes that stage a file by hunk or by line.

local M = {}

---Open the panes for `path` of the worktree at `root`: the file in `rev`, the
---last commit by default, the index, and the worktree.
---@param gin gin.Api
---@param host gin.Host
---@param root string
---@param path string
---@param rev? string
function M.open(gin, host, root, path, rev)
  if host.is_link(root .. "/" .. path) then
    error(("gin: %s is a symbolic link, staged as a whole"):format(path), 0)
  end
  if host.is_dir(root .. "/" .. path) then
    error(("gin: %s is a directory"):format(path), 0)
  end
  local view = require("gin.view")
  if rev then
    local query = { "rev-parse", "--verify", "--quiet", rev .. "^{commit}" }
    if gin.git(query, { cwd = root }).code ~= 0 then
      error(("gin: %s names no commit"):format(rev), 0)
    end
  end
  rev = rev or "HEAD"
  local function name(view_name, argv, params)
    return view.name(gin, host, view_name, argv, { cwd = root, params = params })
  end
  require("gin.view.panes").open(host, {
    path = name("file", { rev, path }, { optional = true }),
    title = rev,
    about = "read-only",
  }, {
    path = name("patch", { path }),
    title = "INDEX",
    about = "edit; :w stages it",
    editable = true,
  }, {
    path = root .. "/" .. path,
    title = "WORKTREE",
    about = "the file itself",
    editable = true,
  }, "patch")
end

return M
