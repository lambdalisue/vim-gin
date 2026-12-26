-- The actions that make commits of the current branch anew: joining,
-- rewording, dropping and splitting them. Each is one interactive rebase
-- whose list of steps is written here rather than by the user, so that git
-- alone moves the commits, and stops the way the user knows when it must.

local action = require("gin.action")
local operation = require("gin.operation")
local selection = require("gin.selection")
local support = require("gin.view.support")
local todo = require("gin.todo")
local view = require("gin.view")

local M = {}

---@param ctx gin.ActionContext
---@return gin.Operation?
local function going_on(ctx)
  return operation.read(ctx.host, ctx.meta.parsed.root)
end

---@param ctx gin.ActionContext
---@param argv string[]
---@return string?
local function maybe(ctx, argv)
  local result = support.query(ctx, argv)
  return result.code == 0 and result.stdout:match("^[^\n]+") or nil
end

---The first of the commits `ids` made, or the last one before them all when
---they are not on one line; an error unless HEAD has them all.
---@param ctx gin.ActionContext
---@param ids string[]
---@return string
local function oldest(ctx, ids)
  for _, id in ipairs(ids) do
    if support.query(ctx, { "merge-base", "--is-ancestor", id, "HEAD" }).code ~= 0 then
      error(("gin: %s is not in the history of HEAD"):format(id:sub(1, 7)), 0)
    end
  end
  if not ids[2] then
    return ids[1]
  end
  local base = maybe(ctx, support.join({ "merge-base", "--octopus" }, ids))
  return base or error("gin: the commits have no history in common", 0)
end

---Clear the selection of the worktree: a rewrite gives the commits after it
---other IDs.
---@param ctx gin.ActionContext
local function clear_selection(ctx)
  local root = ctx.meta.parsed.root
  selection.clear(ctx.host, root)
  view.show_selected_of(ctx.host, root)
end

---Run an interactive rebase through the commits `ids`, its list of steps
---made anew by `edit`, once the user agreed to it where others may have the
---commits. When the user gives up a message it asks for, everything goes
---back to where it was.
---@param ctx gin.ActionContext
---@param ids string[]
---@param edit fun(text: string): string
---@param on_done? fun() called once it ended or stopped well
function M.run(ctx, ids, edit, on_done)
  local now = going_on(ctx)
  if now then
    error(("gin: %s is going on; continue or abort it first"):format(operation.label(now)), 0)
  end
  local first = oldest(ctx, ids)
  if not support.may_rewrite(ctx, { first }) then
    return
  end
  local parent = maybe(ctx, { "rev-parse", "--verify", "--quiet", first .. "^" })
  local range = parent and parent .. "..HEAD" or "HEAD"
  local merges = support.ask(ctx, { "rev-list", "--count", "--merges", range }) ~= "0"
  local stash = { "rev-parse", "--verify", "--quiet", "refs/stash" }
  local stashed = maybe(ctx, stash)
  local argv = support.join(
    -- What of the user's settings would change the list of steps.
    { "-c", "rebase.abbreviateCommands=false", "-c", "rebase.missingCommitsCheck=ignore" },
    { "rebase", "--interactive", "--autostash", "--no-autosquash" },
    merges and { "--rebase-merges" } or { "--no-rebase-merges" },
    { parent or "--root" }
  )
  local root = ctx.meta.parsed.root
  ctx.gin.command(argv, {
    cwd = root,
    quiet = true,
    edit = function(path, text)
      return path:find("/git%-rebase%-todo$") and edit(text) or nil
    end,
  }, function(result, given_up)
    if result.code ~= 0 then
      if given_up and going_on(ctx) then
        ctx.gin.command({ "rebase", "--abort" }, { cwd = root, quiet = true })
      end
      return
    end
    clear_selection(ctx)
    if maybe(ctx, stash) ~= stashed then
      ctx.host.echo(
        "gin: what was not committed conflicts with the rewritten commits; it waits in :GinStash",
        "WarningMsg"
      )
    end
    if on_done then
      on_done()
    end
  end)
end

---@param ctx gin.ActionContext
---@return string
local function head(ctx)
  return support.ask(ctx, { "rev-parse", "--verify", "HEAD" })
end

---Join commits, by `command`: those of the lines to the selected one, or
---without one, several lines to the first of them made and one to its
---parent.
---@param ctx gin.ActionContext
---@param ids string[]
---@param command "fixup"|"squash"
local function join(ctx, ids, command)
  local selected = selection.list(ctx.host, ctx.meta.parsed.root)
  if #selected > 1 then
    error(("gin: select one commit to join to, not %d"):format(#selected), 0)
  end
  local target = selected[1]
  if not target and ids[2] then
    target = oldest(ctx, ids)
  elseif not target then
    target = maybe(ctx, { "rev-parse", "--verify", "--quiet", ids[1] .. "^" })
      or error("gin: the first commit has none before it to be joined to", 0)
  end
  local joined, all = {}, { target }
  for _, id in ipairs(ids) do
    if id ~= target then
      joined[#joined + 1], all[#all + 1] = id, id
    end
  end
  if #joined == 0 then
    error("gin: a commit cannot be joined to itself", 0)
  end
  M.run(ctx, all, function(text)
    return todo.join(text, joined, target, command)
  end)
end

---The path of what gin.bridge offers for the messages of a commit being
---split. git removes the directory once the rebase ends.
---@param host gin.Host
---@param root string
---@return string
local function split_file(host, root)
  return operation.directory(host, root) .. "/rebase-merge/gin-split"
end

---The message of the commit being split in the worktree at `root`; nil when
---none is, or the rebase went on to another step.
---@param host gin.Host
---@param root string
---@return string?
function M.split_message(host, root)
  local path = split_file(host, root)
  local content = host.is_file(path) and host.read_file(path)
  if not content then
    return nil
  end
  local step, message = content:match("^(%d*)\n(.*)$")
  local now = operation.read(host, root)
  return now and tostring(now.step or "") == step and message or nil
end

---Stop at the commit of the line, its changes back in the worktree, to be
---staged and committed in parts.
---@param ctx gin.ActionContext
---@param id string
---@param opener string
local function split(ctx, id, opener)
  local parents = support.ask(ctx, { "rev-list", "--parents", "--no-walk", id })
  local _, count = parents:gsub(" ", "")
  if count ~= 1 then
    error(("gin: %s cannot be split"):format(count == 0 and "the first commit" or "a merge"), 0)
  end
  local message = support.ask(ctx, { "log", "-1", "--format=%B", id })
  M.run(ctx, { id }, function(text)
    return todo.set(text, { id }, "edit")
  end, function()
    local root = ctx.meta.parsed.root
    local now = going_on(ctx)
    if not now then
      return
    end
    ctx.host.write_file(split_file(ctx.host, root), (now.step or "") .. "\n" .. message)
    -- New files stay known to git, so that they too can be staged by hunk.
    support.change(ctx, { { "reset", "--quiet", "--intent-to-add", "HEAD^" } }, function(result)
      if result.code == 0 then
        support.open(ctx, "status", {}, opener)
      end
    end)
  end)
end

---Add to `actions` those that make commits anew; `ids_of` tells the commits
---acted on.
---@param actions table<string, gin.Action>
---@param ids_of fun(ctx: gin.ActionContext): string[]
function M.add(actions, ids_of)
  for name, def in pairs({
    fixup = "join the commit to the selected one or else to its parent, whose message is kept",
    squash = "join the commit to the selected one or else to its parent, editing both messages",
  }) do
    actions[name] = {
      desc = def,
      changes = true,
      fn = function(ctx)
        join(ctx, ids_of(ctx), name)
      end,
    }
  end
  actions["fixup:staged"] = {
    desc = "join what is staged to the commit, its message kept",
    changes = true,
    fn = function(ctx)
      local id = ids_of(ctx)[1]
      if support.query(ctx, { "diff", "--cached", "--quiet" }).code == 0 then
        error("gin: nothing is staged to join to the commit", 0)
      end
      if id == head(ctx) then
        if support.may_rewrite(ctx, { id }) then
          support.commit(ctx, { "commit", "--amend", "--no-edit" })
        end
        return
      end
      oldest(ctx, { id })
      if not support.may_rewrite(ctx, { id }) then
        return
      end
      support.change(ctx, { { "commit", "--quiet", "--fixup=" .. id } }, function(result)
        if result.code == 0 then
          local made = head(ctx)
          M.run(ctx, { id, made }, function(text)
            return todo.join(text, { made }, id, "fixup")
          end)
        end
      end)
    end,
  }
  actions.reword = {
    desc = "edit the message of the commit",
    changes = true,
    fn = function(ctx)
      local id = ids_of(ctx)[1]
      if id == head(ctx) and not going_on(ctx) then
        if support.may_rewrite(ctx, { id }) then
          -- Without --only, what is staged would go into the commit.
          support.commit(ctx, { "commit", "--amend", "--only", "--allow-empty" })
        end
        return
      end
      M.run(ctx, { id }, function(text)
        return todo.set(text, { id }, "reword")
      end)
    end,
  }
  actions.drop = {
    desc = "take the commits out of the branch",
    changes = true,
    fn = function(ctx)
      local ids = ids_of(ctx)
      M.run(ctx, ids, function(text)
        return todo.set(text, ids, "drop")
      end)
    end,
  }
  action.openers(
    actions,
    "split",
    "take the commit apart in the status, to commit it in several",
    function(ctx, opener)
      split(ctx, ids_of(ctx)[1], opener)
    end
  )
  for name in pairs(actions) do
    if name:find("^split") then
      actions[name].changes = true
    end
  end
end

---Whether anything of HEAD that is not in `base` is in a remote-tracking
---branch already.
---@param ctx gin.ActionContext
---@param base string
---@return boolean
local function shares_since(ctx, base)
  local count = { "rev-list", "--count", base .. "..HEAD" }
  return support.ask(ctx, count) ~= support.ask(ctx, support.join(count, { "--not", "--remotes" }))
end

---Add to `actions` those that bring the current branch and what `rev_of`
---tells together.
---@param actions table<string, gin.Action>
---@param rev_of fun(ctx: gin.ActionContext): string
function M.add_joins(actions, rev_of)
  for name, def in pairs({
    ["merge"] = { "merge it into the current branch" },
    ["merge:no-ff"] = { "merge it, making a commit even where none is needed", "--no-ff" },
    ["merge:ff-only"] = { "move the current branch up to it, or do nothing", "--ff-only" },
    ["merge:squash"] = { "stage all it changes, as one commit to make", "--squash" },
  }) do
    actions[name] = {
      desc = def[1],
      changes = true,
      fn = function(ctx)
        support.change(ctx, { support.join({ "merge" }, { def[2] }, { rev_of(ctx) }) })
      end,
    }
  end
  for name, def in pairs({
    ["rebase"] = { "make the commits of the current branch again on top of it" },
    ["rebase:interactive"] = {
      "make the commits since it again, by a list of steps to edit",
      "--interactive",
    },
  }) do
    actions[name] = {
      desc = def[1],
      changes = true,
      fn = function(ctx)
        local rev = rev_of(ctx)
        if
          shares_since(ctx, rev)
          and not ctx.host.confirm(
            "gin: some of the commits are in a remote-tracking branch already; rewrite them?"
          )
        then
          return
        end
        support.change(ctx, { support.join({ "rebase" }, { def[2] }, { rev }) }, function(result)
          if result.code == 0 then
            clear_selection(ctx)
          end
        end)
      end,
    }
  end
end

return M
