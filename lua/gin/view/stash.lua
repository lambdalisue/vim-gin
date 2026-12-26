-- The changes put away, as git stash list prints them. An entry is known by
-- its commit: the number git gives it moves with every other one made or
-- dropped, and is looked up only as it is acted on.

local action = require("gin.action")
local commits = require("gin.view.commits")
local marker = require("gin.marker")
local support = require("gin.view.support")

local actions = {}

---The name each entry acted on has now, the last one first, so that dropping
---one leaves the names of the others as they are.
---@param ctx gin.ActionContext
---@return string[]
local function names(ctx)
  local wanted = {}
  for _, id in ipairs(commits.ids(ctx)) do
    wanted[id] = true
  end
  local found, i = {}, 0
  local listed = support.query(ctx, { "reflog", "show", "--format=%H", "refs/stash", "--" })
  for id in listed.stdout:gmatch("%x+") do
    if wanted[id] then
      table.insert(found, 1, ("stash@{%d}"):format(i))
    end
    i = i + 1
  end
  if #found == 0 then
    error("gin: the stash is gone already", 0)
  end
  return found
end

---@param ctx gin.ActionContext
---@return string
local function name(ctx)
  local found = names(ctx)
  return found[#found]
end

action.openers(actions, "show", "show what the stash holds", function(ctx, opener)
  local id = action.entry(ctx)[1]
  local argv = { "--first-parent", id }
  -- The files git did not track are kept in a commit of their own.
  if support.query(ctx, { "rev-parse", "--verify", "--quiet", id .. "^3" }).code == 0 then
    argv[#argv + 1] = id .. "^3"
  end
  support.open(ctx, "show", argv, opener)
end)

action.openers(
  actions,
  "diff",
  "show how the stash differs from the files now",
  function(ctx, opener)
    support.open(ctx, "diff", { action.entry(ctx)[1] }, opener)
  end
)

for word, def in pairs({
  ["apply"] = { "bring the changes back, keeping the stash", "apply" },
  ["apply:index"] = { "bring the changes back, those staged staged again", "apply", "--index" },
  ["pop"] = { "bring the changes back and drop the stash", "pop" },
  ["pop:index"] = {
    "bring the changes back, those staged staged again, and drop the stash",
    "pop",
    "--index",
  },
}) do
  actions[word] = {
    desc = def[1],
    changes = true,
    fn = function(ctx)
      support.change(
        ctx,
        { support.join({ "stash", def[2], "--quiet" }, { def[3] }, { name(ctx) }) }
      )
    end,
  }
end

actions.drop = {
  desc = "drop the stashes, once confirmed",
  changes = true,
  fn = function(ctx)
    local found = names(ctx)
    local question = #found == 1 and "gin: drop " .. commits.name(ctx, commits.ids(ctx)[1]) .. "?"
      or ("gin: drop %d stashes?"):format(#found)
    if not ctx.host.confirm(question) then
      return
    end
    local commands = {}
    for i, one in ipairs(found) do
      commands[i] = { "stash", "drop", "--quiet", one }
    end
    support.change(ctx, commands)
  end,
}

actions["branch:new"] = {
  desc = "make a branch where the stash was made, bring the changes back there and drop it",
  changes = true,
  fn = function(ctx)
    local branch = ctx.host.input("New branch: ", "")
    if branch then
      support.change(ctx, { { "stash", "branch", branch, name(ctx) } })
    end
  end,
}

support.stash_actions(actions)

actions["yank:stash"] = {
  desc = "yank the names of the stashes",
  fn = function(ctx)
    local found, sorted = names(ctx), {}
    for _, one in ipairs(found) do
      table.insert(sorted, 1, one)
    end
    ctx.host.yank(table.concat(sorted, "\n"))
  end,
}

actions["yank:commit"] = {
  desc = "yank the commit IDs",
  fn = function(ctx)
    ctx.host.yank(table.concat(commits.ids(ctx), "\n"))
  end,
}

---@type gin.View
return {
  title = { "stash", "list" },
  filetype = "gin-stash",
  live = true,
  fetch = marker.reader({ "stash", "list" }, "%gd: %gs"),
  decorate = function(meta)
    meta.entries = meta.data.entries or {}
    support.note_empty(meta, "nothing is stashed")
  end,
  commits = true,
  entries_span_lines = true,
  detail = require("gin.view.commit_detail").detail,
  actions = actions,
  primary = "show",
  secondary = "diff",
  yank = "yank:stash",
}
