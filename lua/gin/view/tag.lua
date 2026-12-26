-- The tags, as git tag prints them.

local ref_actions = require("gin.view.ref_actions")
local refs = require("gin.refs")
local support = require("gin.view.support")

local actions = {}
ref_actions.add(actions, "tag")

---@param ref gin.RefEntry
---@return string
local function name_of(ref)
  return (ref[2]:gsub("^refs/tags/", ""))
end

actions.delete = {
  desc = "delete the tags here, telling the ID each had",
  changes = true,
  fn = function(ctx)
    local names = {}
    for i, ref in ipairs(ref_actions.refs(ctx)) do
      names[i] = name_of(ref)
    end
    ref_actions.report(ctx, support.join({ "tag", "--delete" }, names))
  end,
}

actions.push = {
  desc = "push the tags",
  changes = true,
  fn = function(ctx)
    local names = {}
    for name in support.ask(ctx, { "remote" }):gmatch("[^\n]+") do
      names[#names + 1] = name
    end
    if not names[1] then
      error("gin: no remote to push to", 0)
    end
    local remote = names[2] and ctx.host.input("Push to: ", names) or names[1]
    local tags = {}
    for i, ref in ipairs(ref_actions.refs(ctx)) do
      tags[i] = ref[2]
    end
    if remote then
      ctx.gin.command(support.join({ "push", remote }, tags), { cwd = ctx.meta.parsed.root })
    end
  end,
}

---@type gin.View
return {
  title = { "tag" },
  filetype = "gin-tag",
  fetch = refs.reader({ "tag", "--list" }),
  decorate = function(meta)
    meta.entries = meta.data.entries or {}
  end,
  commits = true,
  entries_span_lines = true,
  detail = require("gin.view.ref_detail").detail,
  actions = actions,
  primary = "show",
  secondary = "log",
  yank = "yank:tag",
}
