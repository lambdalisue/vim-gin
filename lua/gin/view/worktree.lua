-- The worktrees of the repository, as git worktree list prints them.

local action = require("gin.action")
local quoted = require("gin.quoted")
local refs = require("gin.refs")
local support = require("gin.view.support")
local worktree = require("gin.worktree")
local worktree_detail = require("gin.view.worktree_detail")

local actions = {}

---The worktree of the line, as git tells it.
---@param ctx gin.ActionContext
---@return gin.ListedWorktree
local function listed(ctx)
  return ctx.meta.data.worktrees[action.entry(ctx)[2]]
end

---The name a worktree is told by: that of its branch, or else its path.
---@param found gin.ListedWorktree
---@return string
local function name_of(found)
  return found.branch and found.branch:gsub("^refs/heads/", "") or found.path
end

for _, scope in ipairs({ "cd", "lcd", "tcd" }) do
  actions[scope] = {
    desc = (":%s to the root of the worktree"):format(scope),
    fn = function(ctx)
      local found = listed(ctx)
      ctx.host.cd(scope, found.path)
      -- Unlike a :tcd typed out, a key names neither the scope nor the place.
      ctx.host.echo(("gin: %s to the worktree of %s"):format(scope, name_of(found)))
    end,
  }
end

---@param ctx gin.ActionContext
---@return string
local function id_of(ctx)
  return listed(ctx).id or error("gin: no commit is checked out there", 0)
end

action.openers(actions, "log", "show the log up to the worktree", function(ctx, opener)
  support.open(ctx, "log", { id_of(ctx) }, opener)
end)

action.openers(actions, "show", "show the commit checked out there", function(ctx, opener)
  support.open(ctx, "show", { id_of(ctx) }, opener)
end)

action.openers(actions, "status", "show the status of the worktree", function(ctx, opener)
  require("gin.view").open(ctx.gin, ctx.host, "status", {}, {
    cwd = listed(ctx).path,
    opener = opener,
  })
end)

---@param ctx gin.ActionContext
---@param path string
---@return string
local function absolute(ctx, path)
  return worktree.absolute(path, ctx.meta.parsed.root, ctx.host.realpath)
end

actions.add = {
  desc = "add a worktree of a branch, a new one made at the commit here",
  changes = true,
  fn = function(ctx)
    local branches = {}
    for name in
      support
        .ask(ctx, { "for-each-ref", "--format=%(refname:lstrip=2)", "refs/heads" })
        :gmatch("[^\n]+")
    do
      branches[#branches + 1] = name
    end
    local branch = ctx.host.input("Branch: ", branches)
    if not branch then
      return
    end
    local main = ctx.meta.data.worktrees[1].path
    local default = ("%s/.worktrees/%s"):format(main, (branch:gsub("[/\\]", "-")))
    local path = ctx.host.input(("Path of the worktree of %s: "):format(branch), "dir", default)
    if not path then
      return
    end
    local exists = support.query(ctx, {
      "show-ref",
      "--quiet",
      "--verify",
      "refs/heads/" .. branch,
    }).code == 0
    local start = ctx.entries[1] and listed(ctx).id
    local argv = exists and { absolute(ctx, path), branch }
      or { "-b", branch, absolute(ctx, path), start or nil }
    support.change(ctx, { support.join({ "worktree", "add", "--quiet" }, argv) })
  end,
}

actions.remove = {
  desc = "remove the worktrees, once confirmed when files or commits would be lost",
  changes = true,
  fn = function(ctx)
    action.entry(ctx)
    local commands = {}
    for i, entry in ipairs(ctx.entries) do
      local found = ctx.meta.data.worktrees[entry[2]]
      local argv = { "worktree", "remove", found.path }
      if not found.prunable then
        local lost = {}
        if ctx.gin.git(worktree_detail.UNCOMMITTED, { cwd = found.path }).stdout ~= "" then
          lost[1] = "what is not committed there"
          table.insert(argv, 3, "--force")
        end
        -- The reflog of its HEAD, the only way back to them, goes with it.
        if not found.branch and found.id then
          local holding = { "for-each-ref", "--count=1", "--contains", found.id }
          if support.ask(ctx, holding) == "" then
            lost[#lost + 1] = "the commits no branch or tag has there"
          end
        end
        local question = "gin: remove %s, losing %s?"
        if
          lost[1]
          and not ctx.host.confirm(question:format(found.path, table.concat(lost, " and ")))
        then
          return
        end
      end
      commands[i] = argv
    end
    support.change(ctx, commands)
  end,
}

actions.move = {
  desc = "move the worktree to another directory",
  changes = true,
  fn = function(ctx)
    local from = listed(ctx).path
    local to = ctx.host.input("Move the worktree to: ", "dir", from)
    if to and to ~= from then
      support.change(ctx, { { "worktree", "move", from, absolute(ctx, to) } })
    end
  end,
}

for word, desc in pairs({
  lock = "keep the worktree from being removed or pruned",
  unlock = "let the worktree be removed and pruned again",
}) do
  actions[word] = {
    desc = desc,
    changes = true,
    fn = function(ctx)
      support.change(ctx, { { "worktree", word, listed(ctx).path } })
    end,
  }
end

actions.prune = {
  desc = "forget the worktrees whose directory is gone",
  changes = true,
  fn = function(ctx)
    support.change(ctx, { { "worktree", "prune" } })
  end,
}

actions["yank:path"] = {
  desc = "yank the paths of the worktrees",
  fn = function(ctx)
    action.entry(ctx)
    local paths = {}
    for i, entry in ipairs(ctx.entries) do
      paths[i] = ctx.meta.data.worktrees[entry[2]].path
    end
    ctx.host.yank(table.concat(paths, "\n"))
  end,
}

---@type gin.View
return {
  title = { "worktree", "list" },
  filetype = "gin-worktree",
  live = true,
  fetch = function(gin, parsed, opts, on_exit)
    local command = { "worktree", "list" }
    gin.git(
      support.join(command, parsed.argv),
      { cwd = opts.cwd, color = opts.color },
      function(shown)
        if shown.code ~= 0 then
          on_exit(shown)
          return
        end
        gin.git(support.join(command, { "--porcelain" }), { cwd = opts.cwd }, function(told)
          on_exit(shown, { worktrees = refs.worktrees(told.stdout) })
        end)
      end
    )
  end,
  decorate = function(meta)
    local found, i = meta.data.worktrees or {}, 0
    local entry
    for lnum, line in ipairs(meta.lines) do
      local following = found[i + 1]
      if following and quoted.take(line):sub(1, #following.path) == following.path then
        i = i + 1
        entry = { following.id or false, i }
      end
      meta.entries[lnum] = entry or false
    end
  end,
  commits = true,
  entries_span_lines = true,
  detail = worktree_detail.detail,
  actions = actions,
  primary = "tcd",
  secondary = "log",
  yank = "yank:path",
}
