-- :GinChaperon: the three panes that resolve the conflicts of a file.

local conflict = require("gin.conflict")
local index = require("gin.index")
local texts = require("gin.text")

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

---What the file `path` in conflict of the worktree at `root` holds; an error
---where there is no conflict in its text to resolve.
---@param gin gin.Api
---@param host gin.Host
---@param root string
---@param path string
---@return string
function M.read(gin, host, root, path)
  local stages = gin.git({ "--literal-pathspecs", "ls-files", "--unmerged", "--", path }, {
    cwd = root,
  }).stdout
  if stages == "" then
    error(("gin: %s is in no conflict"):format(path), 0)
  end
  local file = root .. "/" .. path
  if host.is_link(file) then
    error(("gin: %s is a symbolic link; take one side of it as a whole"):format(path), 0)
  end
  local content = host.is_file(file) and host.read_file(file)
  if not content then
    error(("gin: neither side has %s; stage it, or take it from a commit"):format(path), 0)
  end
  if content:find("\0", 1, true) then
    error(("gin: %s is a binary file; take one side of it as a whole"):format(path), 0)
  end
  return content
end

---Open the panes for `path` of the worktree at `root`: what the two sides
---have of it, and the file to edit between them.
---@param gin gin.Api
---@param host gin.Host
---@param root string
---@param path string
---@param params? table<string, string> how to read the text, as gin.text tells
function M.open(gin, host, root, path, params)
  local content = M.read(gin, host, root, path)
  local found = conflict.parse(split(content))[1]
  local labels = found and found.labels or { ours = "", theirs = "" }
  local view = require("gin.view")
  params = params or {}
  if params.enc then
    local versions = { content }
    for stage = 1, 3 do
      versions[#versions + 1] = index.text(gin, root, (":%d:%s"):format(stage, path))
    end
    params = texts.agreed(host, versions, params)
    for _, text in ipairs(versions) do
      texts.read_whole(host, text, params)
    end
  end
  -- In a conflict of the first line the mark stands after a marker, where it
  -- is part of a line. Every pane then has it in its lines, also when read
  -- again, so that taking a side neither loses the mark nor doubles it.
  local _, bom = texts.without_bom(content)
  local function name(view_name, argv, optional)
    local own = { enc = params.enc, optional = optional }
    if not bom then
      own.bom = true
    end
    return view.name(gin, host, view_name, argv, { cwd = root, params = own })
  end
  local function side(title, stage, label)
    return {
      path = name("file", { ":" .. stage, path }, true),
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
