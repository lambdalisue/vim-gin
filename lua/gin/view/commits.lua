-- What can be done on a line that stands for a commit, in every view of them.

local action = require("gin.action")
local browse = require("gin.command.browse")
local selection = require("gin.selection")
local rewrite = require("gin.view.rewrite")
local support = require("gin.view.support")
local view = require("gin.view")

local M = {}

---@param ctx gin.ActionContext
---@return string
local function id_of(ctx)
  return action.entry(ctx)[1]
end

---The commits acted on, once each, from the top line down.
---@param ctx gin.ActionContext
---@return string[]
function M.ids(ctx)
  action.entry(ctx)
  local ids, seen = {}, {}
  for _, entry in ipairs(ctx.entries) do
    if not seen[entry[1]] then
      seen[entry[1]] = true
      ids[#ids + 1] = entry[1]
    end
  end
  return ids
end

---The commit `id` in a few words, for a question.
---@param ctx gin.ActionContext
---@param id string
---@return string
function M.name(ctx, id)
  return support.ask(ctx, { "log", "--no-walk", "--format=%h %s", id })
end

---What a diff of the commit `id` alone compares it with: its first parent,
---or nothing at all for a commit without one.
---@param ctx gin.ActionContext
---@param id string
---@return string
local function before(ctx, id)
  if support.query(ctx, { "rev-parse", "--verify", "--quiet", id .. "^" }).code == 0 then
    return id .. "^"
  end
  return support.ask(ctx, { "hash-object", "-t", "tree", "/dev/null" })
end

---The local branches, all or those at the commit `id`.
---@param ctx gin.ActionContext
---@param id? string
---@return string[]
function M.branches(ctx, id)
  local argv = { "for-each-ref", "--format=%(refname:lstrip=2)", "refs/heads" }
  if id then
    argv[#argv + 1] = "--points-at=" .. id
  end
  local names = {}
  for name in support.ask(ctx, argv):gmatch("[^\n]+") do
    names[#names + 1] = name
  end
  return names
end

---Ask for the name of a new branch, and make and switch to it at `start`.
---@param ctx gin.ActionContext
---@param start string
function M.new_branch(ctx, start)
  local name = ctx.host.input("New branch: ", "")
  if name then
    support.change(ctx, { { "switch", "--create", name, start } })
  end
end

---@param actions table<string, gin.Action>
local function add_views(actions)
  action.openers(actions, "show", "show the commit", function(ctx, opener)
    support.open(ctx, "show", { id_of(ctx) }, opener)
  end)
  action.openers(
    actions,
    "diff",
    "show the diff of the commit, or from the one selected last to it",
    function(ctx, opener)
      local id = id_of(ctx)
      local other
      for _, selected in ipairs(selection.list(ctx.host, ctx.meta.parsed.root)) do
        other = selected ~= id and selected or other
      end
      support.open(ctx, "diff", { other or before(ctx, id), id }, opener)
    end
  )
  action.openers(actions, "log", "show the log up to the commit", function(ctx, opener)
    support.open(ctx, "log", { id_of(ctx) }, opener)
  end)
end

---@param actions table<string, gin.Action>
local function add_names(actions)
  actions["branch:new"] = {
    desc = "make a branch at the commit and switch to it",
    changes = true,
    fn = function(ctx)
      M.new_branch(ctx, id_of(ctx))
    end,
  }
  actions["branch:set"] = {
    desc = "move a branch to the commit",
    changes = true,
    fn = function(ctx)
      local id = id_of(ctx)
      local name = ctx.host.input("Move branch here: ", M.branches(ctx))
      if name then
        support.change(ctx, { { "branch", "--force", name, id } })
      end
    end,
  }
  for name, def in pairs({
    ["tag:new"] = { "tag the commit", {} },
    ["tag:new:annotated"] = { "tag the commit with a message", { "--annotate" } },
  }) do
    actions[name] = {
      desc = def[1],
      changes = true,
      fn = function(ctx)
        local id = id_of(ctx)
        local tag = ctx.host.input("New tag: ", "")
        if tag then
          support.change(ctx, { support.join({ "tag" }, def[2], { tag, id }) })
        end
      end,
    }
  end
end

---@param actions table<string, gin.Action>
local function add_moves(actions)
  actions.switch = {
    desc = "switch to the branch at the commit, or to the commit itself without one",
    changes = true,
    fn = function(ctx)
      local id = id_of(ctx)
      local branches = M.branches(ctx, id)
      ---@type string?
      local name = branches[1]
      if branches[2] then
        name = ctx.host.input("Switch to: ", branches)
        if not name then
          return
        end
      end
      support.change(ctx, { name and { "switch", name } or { "switch", "--detach", id } })
    end,
  }
  actions["switch:detach"] = {
    desc = "switch to the commit itself, on no branch",
    changes = true,
    fn = function(ctx)
      support.change(ctx, { { "switch", "--detach", id_of(ctx) } })
    end,
  }
  for name, def in pairs({
    ["reset"] = { "move the current branch to the commit, keeping the files", "--mixed" },
    ["reset:soft"] = {
      "move the current branch to the commit, keeping the index and the files",
      "--soft",
    },
  }) do
    actions[name] = {
      desc = def[1],
      changes = true,
      fn = function(ctx)
        support.change(ctx, { { "reset", "--quiet", def[2], id_of(ctx) } })
      end,
    }
  end
  actions["reset:hard"] = {
    desc = "move the current branch and every file to the commit, once confirmed",
    changes = true,
    fn = function(ctx)
      local id = id_of(ctx)
      local question = "gin: reset to %s, losing every change not committed?"
      if ctx.host.confirm(question:format(M.name(ctx, id))) then
        support.change(ctx, { { "reset", "--quiet", "--hard", id } })
      end
    end,
  }
end

---@param actions table<string, gin.Action>
local function add_commits(actions)
  actions.commit = {
    desc = "commit what is staged",
    changes = true,
    fn = function(ctx)
      support.commit(ctx, { "commit" })
    end,
  }
  for name, def in pairs({
    ["cherry-pick"] = { "make the selected commits, or else those here, again on HEAD", {} },
    ["cherry-pick:no-commit"] = {
      "stage what the selected commits, or else those here, change",
      { "--no-commit" },
    },
  }) do
    actions[name] = {
      desc = def[1],
      changes = true,
      fn = function(ctx)
        local root = ctx.meta.parsed.root
        local ids = selection.list(ctx.host, root)
        ids = support.in_order(ctx, #ids > 0 and ids or M.ids(ctx))
        support.change(ctx, { support.join({ "cherry-pick" }, def[2], ids) }, function(result)
          if result.code == 0 then
            selection.clear(ctx.host, root)
            view.show_selected_of(ctx.host, root)
          end
        end)
      end,
    }
  end
  actions.revert = {
    desc = "commit the opposite of the commits",
    changes = true,
    fn = function(ctx)
      local ids, merges = {}, 0
      for _, id in ipairs(support.in_order(ctx, M.ids(ctx))) do
        table.insert(ids, 1, id)
        local second = { "rev-parse", "--verify", "--quiet", id .. "^2" }
        merges = merges + (support.query(ctx, second).code == 0 and 1 or 0)
      end
      if merges > 0 and merges < #ids then
        error("gin: git reverts merges and other commits apart; choose one kind", 0)
      end
      -- All at once, so that the rest go on after a conflict in one.
      local mainline = merges > 0 and { "--mainline=1" } or {}
      support.change(ctx, { support.join({ "revert" }, mainline, ids) })
    end,
  }
end

---Add to `actions` what can be done on a commit.
---@param actions table<string, gin.Action>
function M.add(actions)
  add_views(actions)
  add_names(actions)
  add_moves(actions)
  add_commits(actions)
  rewrite.add(actions, M.ids)
  rewrite.add_joins(actions, id_of)
  browse.add(actions, function(ctx)
    return { rev = id_of(ctx), commit = true }
  end)
  action.select(actions)
  actions["yank:commit"] = {
    desc = "yank the commit IDs",
    fn = function(ctx)
      ctx.host.yank(table.concat(M.ids(ctx), "\n"))
    end,
  }
  actions["yank:short"] = {
    desc = "yank the abbreviated commit IDs",
    fn = function(ctx)
      local short = {}
      for i, id in ipairs(M.ids(ctx)) do
        short[i] = support.ask(ctx, { "rev-parse", "--short", id })
      end
      ctx.host.yank(table.concat(short, "\n"))
    end,
  }
end

return M
