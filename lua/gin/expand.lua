-- What a bare % stands for in the arguments of vim-gin's commands: the file
-- of the current buffer, as git (running at the worktree root) names it.

local git = require("gin.git")

local M = {}

---The file of the current buffer, relative to its worktree root.
---@param host gin.Host
---@return string
function M.path(host)
  local name = host.bufname()
  if name:find("^gin://") then
    error("gin: % stands for no file in this buffer", 0)
  end
  if name == "" then
    error("gin: % stands for no file, as the buffer has no name", 0)
  end
  local root = git.root(host)
  if root then
    for _, path in ipairs({ name, host.realpath(name) }) do
      if path:sub(1, #root + 1) == root .. "/" then
        return path:sub(#root + 2)
      end
    end
  end
  return name
end

---A function that expands % for `host`, for args.split.
---@param host gin.Host
---@return fun(): string
function M.expander(host)
  return function()
    return M.path(host)
  end
end

return M
