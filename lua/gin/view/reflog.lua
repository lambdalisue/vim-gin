-- Where HEAD or a branch was, step by step: the way back to what a rewrite
-- left behind.

local block = require("gin.view.block")
local commits = require("gin.view.commits")
local marker = require("gin.marker")

local actions = {}
commits.add(actions)

---@type gin.View
return {
  title = { "reflog" },
  filetype = "gin-reflog",
  -- With the word, a branch named as another command of git reflog is a
  -- branch still.
  fetch = marker.reader({ "reflog", "show" }, "oneline"),
  decorate = function(meta)
    meta.entries = meta.data.entries or {}
  end,
  commits = true,
  entries_span_lines = true,
  blocks = block.entries,
  detail = require("gin.view.commit_detail").detail,
  actions = actions,
  primary = "show",
  secondary = "log",
  yank = "yank:commit",
}
