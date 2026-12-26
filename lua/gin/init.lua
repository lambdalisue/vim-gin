-- The public Lua API of vim-gin, for its own features and for other plugins,
-- bound to the running editor. The editor is first reached on the first call,
-- so requiring this module needs no editor. See gin.api for the functions.

return require("gin.api").new(function()
  return require("gin.host")
end)
