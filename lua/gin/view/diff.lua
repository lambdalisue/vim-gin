-- The difference between two of the worktree, the index and the commits, as
-- git diff prints it.

local diff = require("gin.diff")
local support = require("gin.view.support")

local actions = {}

support.jump_actions(actions, function(ctx)
  local argv = ctx.meta.parsed.argv
  local parted = false
  for _, word in ipairs(argv) do
    parted = parted or word == "--"
  end
  return diff.sides(argv, function(word)
    return parted
      or support.query(ctx, { "rev-parse", "--verify", "--quiet", word .. "^{tree}" }).code == 0
  end)
end)

---@type gin.View
return {
  command = support.diff_command("diff"),
  title = { "diff" },
  filetype = "gin-diff",
  live = true,
  decorate = function(meta)
    support.decorate_diff(meta)
    support.note_empty(meta, "No file changed.")
  end,
  blocks = require("gin.view.block").files,
  detail = require("gin.view.file_detail").of_diff,
  actions = actions,
  primary = "jump",
}
