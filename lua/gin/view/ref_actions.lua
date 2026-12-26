-- What can be done on a line that stands for a ref, in the views of the
-- branches and of the tags.

local action = require("gin.action")
local browse = require("gin.command.browse")
local commits = require("gin.view.commits")
local rewrite = require("gin.view.rewrite")
local support = require("gin.view.support")

local M = {}

---The refs of the lines acted on, once each.
---@param ctx gin.ActionContext
---@return gin.RefEntry[]
function M.refs(ctx)
  action.entry(ctx)
  return ctx.entries --[[@as gin.RefEntry[] ]]
end

---Run `argv`, telling what git says it did in the words it uses: they hold
---the ID of what a deleted ref named, which is the way back to it.
---@param ctx gin.ActionContext
---@param argv string[]
---@param on_exit? fun(result: gin.RunResult)
function M.report(ctx, argv, on_exit)
  support.change(ctx, { argv }, function(result)
    local told = result.stdout:gsub("\n+$", "")
    if result.code == 0 and told ~= "" then
      ctx.host.echo(told)
    end
    if on_exit then
      on_exit(result)
    end
  end)
end

---Add what a branch and a tag have in common to `actions`.
---@param actions table<string, gin.Action>
---@param noun string
function M.add(actions, noun)
  action.openers(actions, "show", "show the commit of the " .. noun, function(ctx, opener)
    support.open(ctx, "show", { M.refs(ctx)[1][3], "--" }, opener)
  end)
  action.openers(actions, "log", "show the log up to the " .. noun, function(ctx, opener)
    support.open(ctx, "log", { M.refs(ctx)[1][3], "--" }, opener)
  end)
  action.openers(
    actions,
    "diff",
    ("show what the %s changed since it left HEAD"):format(noun),
    function(ctx, opener)
      support.open(ctx, "diff", { "HEAD..." .. M.refs(ctx)[1][3] }, opener)
    end
  )
  actions["branch:new"] = {
    desc = ("make a branch at the %s and switch to it"):format(noun),
    changes = true,
    fn = function(ctx)
      commits.new_branch(ctx, M.refs(ctx)[1][3])
    end,
  }
  actions["switch:detach"] = {
    desc = ("switch to the commit of the %s, on no branch"):format(noun),
    changes = true,
    fn = function(ctx)
      support.change(ctx, { { "switch", "--detach", M.refs(ctx)[1][3] } })
    end,
  }
  rewrite.add_joins(actions, function(ctx)
    return M.refs(ctx)[1][3]
  end)
  browse.add(actions, function(ctx)
    return { rev = M.refs(ctx)[1][3], path = "" }
  end)
  actions["yank:" .. noun] = {
    desc = ("yank the names of the %s"):format(noun == "branch" and "branches" or "tags"),
    fn = function(ctx)
      local names = {}
      for i, ref in ipairs(M.refs(ctx)) do
        names[i] = ref[3]
      end
      ctx.host.yank(table.concat(names, "\n"))
    end,
  }
  actions["yank:commit"] = {
    desc = "yank the commit IDs",
    fn = function(ctx)
      local ids = {}
      for _, ref in ipairs(M.refs(ctx)) do
        ids[#ids + 1] = ref[1] or nil
      end
      ctx.host.yank(table.concat(ids, "\n"))
    end,
  }
end

return M
