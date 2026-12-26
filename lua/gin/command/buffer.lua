-- :GinBuffer and gin.buffer(): the raw view of whatever git prints.

local args = require("gin.args")
local view = require("gin.view")

local M = {}

---@type gin.CompletedCommand
M.COMMAND = { name = "GinBuffer", shortest = 4, options = view.OPTIONS }

---@alias gin.BufferOptions gin.ViewOptions

---Open a buffer showing what `git {argv}` prints.
---@param gin gin.Api
---@param host gin.Host
---@param argv string[]
---@param opts gin.BufferOptions
---@return integer bufnr
function M.open(gin, host, argv, opts)
  return view.open(gin, host, "buffer", argv, opts)
end

---Open the buffer for the arguments of `:GinBuffer` as typed.
---@param gin gin.Api
---@param host gin.Host
---@param line string
---@param opts { bang?: boolean, mods?: string }
function M.command(gin, host, line, opts)
  local words = args.split(line, require("gin.expand").expander(host))
  view.command(gin, host, "buffer", words, opts)
end

return M
