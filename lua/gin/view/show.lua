-- One or more commits with their diffs, as git show prints them.

local action = require("gin.action")
local block = require("gin.view.block")
local commits = require("gin.view.commits")
local diff = require("gin.diff")
local marker = require("gin.marker")
local support = require("gin.view.support")

local actions = {}
commits.add(actions)

support.jump_actions(actions, function(ctx)
  local id = action.entry(ctx)[1]
  return { old = { kind = "rev", rev = id .. "^" }, new = { kind = "rev", rev = id } }
end)

---The parents of the commit `id`, or its children among the ancestors of
---every branch, tag and HEAD.
---@param ctx gin.ActionContext
---@param which "parent"|"child"
---@param id string
---@return string[]
local function relatives(ctx, which, id)
  local argv = { "rev-list", "--parents", "--no-walk", id }
  if which == "child" then
    argv = support.join(
      { "rev-list", "--parents", "--ancestry-path", "--exclude=refs/stash", "--all" },
      { "HEAD", "^" .. id }
    )
  end
  local ids = {}
  for line in support.ask(ctx, argv):gmatch("[^\n]+") do
    local commit, parents = line:match("^(%x+) ?(.*)$")
    for parent in parents:gmatch("%x+") do
      if which == "parent" then
        ids[#ids + 1] = parent
      elseif parent == id then
        ids[#ids + 1] = commit
      end
    end
  end
  return ids
end

-- The parent's new side is the old side of the commit shown, and the
-- child's old side is its new side.
for name, side in pairs({ parent = "old", child = "new" }) do
  action.openers(
    actions,
    name,
    ("show the %s, or a log of them when there are several"):format(name),
    function(ctx, opener)
      local ids = relatives(ctx, name, action.entry(ctx)[1])
      if not ids[1] then
        error("gin: the commit has no " .. name, 0)
      elseif ids[2] then
        support.open(ctx, "log", support.join({ "--no-walk" }, ids), opener)
        return
      end
      local from, lnum = ctx.meta.data.diff, ctx.first
      support.open(ctx, "show", { ids[1] }, opener, function(meta)
        return diff.counterpart(from, lnum, meta.data.diff, side)
          or math.min(lnum, math.max(#meta.lines, 1))
      end)
    end
  )
end

---@type gin.View
return {
  title = { "show" },
  filetype = "gin-show",
  fetch = marker.reader(support.diff_command("show")),
  decorate = function(meta)
    meta.entries = meta.data.entries or {}
    support.decorate_diff(meta)
  end,
  commits = true,
  marks_heads = true,
  blocks = block.together(block.entries, block.files),
  detail = require("gin.view.detail").either({
    require("gin.view.file_detail").of_diff,
    require("gin.view.commit_detail").detail,
  }),
  actions = actions,
  primary = "jump",
  yank = "yank:commit",
}
