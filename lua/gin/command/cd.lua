-- :GinCd, :GinLcd and :GinTcd.

local M = {}

---@param gin gin.Api
---@param host gin.Host
---@param scope "cd"|"lcd"|"tcd"
function M.run(gin, host, scope)
  local root = gin.root()
  if not root then
    error("gin: not in a Git repository", 0)
  end
  host.cd(scope, root)
end

return M
