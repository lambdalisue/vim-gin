-- A file as it is in a commit, highlighted as the file itself would be. Its
-- arguments are the commit and the path.

local index = require("gin.index")
local support = require("gin.view.support")

local actions = {}

support.file_action(actions, function(ctx)
  return ctx.meta.parsed.argv[2], ctx.first
end)

---@type gin.View
return {
  title = { "file" },
  filetype = "gin-file",
  content = true,
  -- With the `optional` parameter, as a pane beside another version of the
  -- file, one the commit lacks is empty.
  fetch = function(gin, parsed, _, on_exit)
    local rev, path = parsed.argv[1], parsed.argv[2] or ""
    index.cat(gin, parsed.root, rev .. ":" .. path, path, function(result)
      if result.code ~= 0 and parsed.params.optional and result.stderr:find("^fatal: ") then
        result = { code = 0, stdout = "", stderr = "" }
      end
      on_exit(result)
    end)
  end,
  detect = function(meta)
    return meta.parsed.argv[2]
  end,
  actions = actions,
}
