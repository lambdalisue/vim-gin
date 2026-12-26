-- :GinChaperon: the three panes that resolve the conflicts of a file.

local conflict = require("gin.conflict")

local M = {}

---@param text string
---@return string[]
local function split(text)
  local lines = {}
  for line in (text:gsub("([^\n])$", "%1\n")):gmatch("([^\n]*)\n") do
    lines[#lines + 1] = line
  end
  return lines
end

---Open the panes for `path` of the worktree at `root`: what the two sides
---have of it, and the file to edit between them.
---@param gin gin.Api
---@param host gin.Host
---@param root string
---@param path string
function M.open(gin, host, root, path)
  local stages = gin.git({ "--literal-pathspecs", "ls-files", "--unmerged", "--", path }, {
    cwd = root,
  }).stdout
  if stages == "" then
    error(("gin: %s is in no conflict"):format(path), 0)
  end
  local content = host.is_file(root .. "/" .. path) and host.read_file(root .. "/" .. path)
  if not content then
    error(("gin: neither side has %s; stage it, or take it from a commit"):format(path), 0)
  end
  local found = conflict.parse(split(content))[1]
  local labels = found and found.labels or { ours = "", theirs = "" }
  local view = require("gin.view")
  local function name(view_name, argv, params)
    return view.name(gin, host, view_name, argv, { cwd = root, params = params })
  end
  local function side(title, stage, label)
    return {
      path = name("file", { ":" .. stage, path }, { optional = true }),
      title = title,
      about = label ~= "" and label .. "  read-only" or "read-only",
    }
  end
  require("gin.view.panes").open(host, side("OURS", 2, labels.ours), {
    path = name("chaperon", { path }),
    title = "OUTPUT",
    about = "edit; :w writes the file",
    editable = true,
  }, side("THEIRS", 3, labels.theirs), "chaperon")
end

return M
