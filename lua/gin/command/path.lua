-- The commit and the file the arguments of a command name.

local worktree = require("gin.worktree")

local M = {}

---`path`, typed relative to the root or to the current directory or in full,
---relative to the root.
---@param host gin.Host
---@param root string
---@param path string
---@return string
local function within(host, root, path)
  if path:sub(1, 1) ~= "/" then
    if host.is_file(root .. "/" .. path) then
      return path
    end
    local here = worktree.absolute(path, host.cwd(), host.realpath)
    if not host.is_file(here) then
      return path
    end
    path = here
  end
  for _, candidate in ipairs({ path, host.realpath(path) }) do
    if candidate:sub(1, #root + 1) == root .. "/" then
      return candidate:sub(#root + 2)
    end
  end
  error(("gin: %s is not in the worktree at %s"):format(path, root), 0)
end

---The commit and the file `words`, as `[{commit}] [{path}]`, name, of the
---worktree of the current buffer or of the directory `dir`. A word alone is
---a file when there is one of that name, and a commit when git knows it as
---one.
---@param gin gin.Api
---@param host gin.Host
---@param words string[]
---@param dir? string
---@return string root
---@return string? path
---@return string? rev
function M.arguments(gin, host, words, dir)
  local root = gin.root(dir)
  if not root then
    error("gin: not in a Git repository", 0)
  end
  local rev, path
  if words[1] == "--" then
    path = words[2]
  elseif words[2] == "--" then
    rev, path = words[1], words[3]
  elseif words[2] then
    rev, path = words[1], words[2]
  elseif words[1] then
    local word = words[1]
    local found = host.is_file(root .. "/" .. word)
      or host.is_file(worktree.absolute(word, host.cwd(), host.realpath))
    local query = { "rev-parse", "--verify", "--quiet", word .. "^{commit}" }
    if not found and gin.git(query, { cwd = root }).code == 0 then
      rev = word
    else
      path = word
    end
  end
  return root, path and within(host, root, path), rev
end

---The same, with the file of the current buffer when none is named, and
---with the worktree the ++ options of the command name.
---@param gin gin.Api
---@param host gin.Host
---@param words string[]
---@param options? table<string, string|true>
---@return string root
---@return string path
---@return string? rev
function M.file(gin, host, words, options)
  local dir = options and options.worktree
  local root, path, rev = M.arguments(gin, host, words, type(dir) == "string" and dir or nil)
  return root, path or require("gin.expand").path(host), rev
end

---What the current buffer shows of the worktree at `root`: its file, or the
---current directory when it shows none.
---@param host gin.Host
---@param root string
---@return string
function M.current(host, root)
  local ok, path = pcall(require("gin.expand").path, host)
  if ok and path:sub(1, 1) ~= "/" then
    return path
  end
  local cwd = host.realpath(host.cwd())
  return cwd:sub(1, #root + 1) == root .. "/" and cwd:sub(#root + 2) or ""
end

return M
