-- :GinPatch: the three panes that stage a file by hunk or by line.

local index = require("gin.index")
local texts = require("gin.text")

local M = {}

---Open the panes for `path` of the worktree at `root`: the file in `rev`, the
---last commit by default, the index, and the worktree.
---@param gin gin.Api
---@param host gin.Host
---@param root string
---@param path string
---@param rev? string
---@param params? table<string, string> how to read the text, as gin.text tells
function M.open(gin, host, root, path, rev, params)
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
  params = params or {}
  if params.enc or params.ff then
    local file = host.read_file(root .. "/" .. path) or ""
    local before = index.text(gin, root, rev .. ":" .. path)
    params = texts.agreed(host, { file, before, index.text(gin, root, ":0:" .. path) }, params)
    -- What is taken from a side goes into the index.
    texts.read_whole(host, before, params)
    texts.check_file(host, file, params)
  end
  local function name(view_name, argv, optional)
    return view.name(gin, host, view_name, argv, {
      cwd = root,
      params = { enc = params.enc, ff = params.ff, optional = optional },
    })
  end
  local args = texts.file_args(host, root .. "/" .. path, params)
  if host.misread(root .. "/" .. path, args) then
    error(("gin: %s holds edits, and was read otherwise; write it first"):format(path), 0)
  end
  require("gin.view.panes").open(host, {
    path = name("file", { rev, path }, true),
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
    args = args,
    editable = true,
  }, "patch")
end

return M
