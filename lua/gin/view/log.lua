-- The history, in the user's own format.

local block = require("gin.view.block")
local commits = require("gin.view.commits")
local marker = require("gin.marker")

local actions = {}
commits.add(actions)

---@type gin.View
return {
  title = { "log" },
  filetype = "gin-log",
  fetch = marker.reader({ "log" }),
  decorate = function(meta)
    meta.entries = meta.data.entries or {}
  end,
  commits = true,
  entries_span_lines = true,
  blocks = block.entries,
  detail = require("gin.view.commit_detail").detail,
  actions = actions,
  primary = "show",
  secondary = "diff",
  yank = "yank:commit",
}
