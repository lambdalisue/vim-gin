-- What a rebase sets aside of the worktree and what becomes of it: git puts
-- the changes back by itself, but none of them staged, and leaves them in the
-- stash without a failure when they conflict.
--
-- A record of it is in the git directory of the worktree from before the
-- rebase starts until all is put back, so that neither an editor that dies nor
-- a rebase ended elsewhere loses it. A copy of the record goes with the rebase,
-- which tells it from any other.

local operation = require("gin.operation")

local M = {}

---@class gin.Aside
---@field head? string the commit HEAD was at before
---@field autostash? string the commit git set the changes aside in
---@field index? string the files as they were staged, as a tree
---@field staged? string what was staged, as a patch
---@field fixup? string a commit made for the rebase alone, to be taken back with it
---@field text? string the record of it
---@field done? boolean whether it was put back already
---@field taken_on? boolean whether the user took the rebase on from the status, which puts this back then
---@field giving_up? boolean whether the rebase is being given up along with its message

---Per host, per worktree root: what this editor is at work with, and will put
---back itself.
---@type table<gin.Host, table<string, gin.Aside>>
local at_work = setmetatable({}, { __mode = "k" })

---@param ctx gin.ActionContext
---@return table<string, gin.Aside>
local function working(ctx)
  at_work[ctx.host] = at_work[ctx.host] or {}
  return at_work[ctx.host]
end

---@param ctx gin.ActionContext
---@param argv string[]
---@return string? printed nil when git failed
local function ask(ctx, argv)
  local result = ctx.gin.git(argv, { cwd = ctx.meta.parsed.root }) --[[@as gin.RunResult]]
  return result.code == 0 and result.stdout or nil
end

---@param ctx gin.ActionContext
---@param argv string[]
---@return string?
local function ask_id(ctx, argv)
  return (ask(ctx, argv) or ""):match("%x+")
end

---@param ctx gin.ActionContext
---@return string?
local function head(ctx)
  return ask_id(ctx, { "rev-parse", "--verify", "--quiet", "HEAD" })
end

---@param ctx gin.ActionContext
---@param name string
---@return string
local function path_of(ctx, name)
  return operation.directory(ctx.host, ctx.meta.parsed.root) .. "/" .. name
end

local RECORD, COPY = "gin-aside", "rebase-merge/gin-aside"

---@param ctx gin.ActionContext
---@param name string
---@return string?
local function read(ctx, name)
  local path = path_of(ctx, name)
  return ctx.host.is_file(path) and ctx.host.read_file(path) or nil
end

---@param ctx gin.ActionContext
---@param kept gin.Aside
local function record(ctx, kept)
  local ids = { kept.head or "-", kept.autostash or "-", kept.index or "-", kept.fixup or "-" }
  kept.text = table.concat(ids, " ") .. "\n" .. (kept.staged or "")
  ctx.host.write_file(path_of(ctx, RECORD), kept.text)
end

---@param text string
---@return gin.Aside
local function parse(text)
  local head_id, autostash, index, fixup, staged = text:match("^(%S+) (%S+) (%S+) (%S+)\n(.*)$")
  local function id(word)
    return word ~= "-" and word or nil
  end
  return {
    head = id(head_id),
    autostash = id(autostash),
    index = id(index),
    fixup = id(fixup),
    staged = staged ~= "" and staged or nil,
    text = text,
  }
end

---Nothing of `kept` is left to put back.
---@param ctx gin.ActionContext
---@param kept gin.Aside
local function forget(ctx, kept)
  local root = ctx.meta.parsed.root
  if working(ctx)[root] == kept then
    working(ctx)[root] = nil
  end
  if kept.text and read(ctx, RECORD) == kept.text then
    ctx.host.delete_file(path_of(ctx, RECORD))
  end
end

---What git set aside for the rebase going on.
---@param ctx gin.ActionContext
---@return string?
local function autostash(ctx)
  return (read(ctx, "rebase-merge/autostash") or ""):match("%x+")
end

---What the worktree has before a rebase about to start, kept from now on.
---@param ctx gin.ActionContext
---@param fixup? string
---@return gin.Aside
function M.take(ctx, fixup)
  M.save_left(ctx.gin, ctx.host, ctx.meta.parsed.root)
  local staged =
    ask(ctx, { "diff-index", "--cached", "--patch", "--binary", "--no-ext-diff", "HEAD" })
  ---@type gin.Aside
  local kept = {
    head = head(ctx),
    staged = staged ~= "" and staged or nil,
    index = staged ~= "" and ask_id(ctx, { "write-tree" }) or nil,
    fixup = fixup,
  }
  record(ctx, kept)
  working(ctx)[ctx.meta.parsed.root] = kept
  return kept
end

---Tie `kept` to its rebase, which has started.
---@param ctx gin.ActionContext
---@param kept gin.Aside
function M.tie(ctx, kept)
  kept.autostash = autostash(ctx)
  record(ctx, kept)
  ctx.host.write_file(path_of(ctx, COPY), kept.text)
end

---What the worktree had before the rebase going on started; only what git
---itself set aside when vim-gin did not start it.
---@param ctx gin.ActionContext
---@return gin.Aside
function M.find(ctx)
  local copy = read(ctx, COPY)
  local kept = working(ctx)[ctx.meta.parsed.root]
  if copy and kept and kept.text == copy then
    return kept
  end
  return copy and parse(copy) or { autostash = autostash(ctx) }
end

---The user takes the rebase of `kept` on from the status.
---@param ctx gin.ActionContext
---@param kept gin.Aside
function M.take_on(ctx, kept)
  kept.taken_on = true
  if kept.text then
    working(ctx)[ctx.meta.parsed.root] = kept
  end
end

---Whether the files staged now are those that were.
---@param ctx gin.ActionContext
---@param kept gin.Aside
---@return boolean
local function is_staged(ctx, kept)
  return kept.index ~= nil and ask_id(ctx, { "write-tree" }) == kept.index
end

---Keep the files as they were staged in the stash, the only place left that
---has them when the worktree has others.
---@param ctx gin.ActionContext
---@param kept gin.Aside
---@return boolean stored
local function stash(ctx, kept)
  local message = "staged before the rebase"
  local function commit(...)
    local argv = { "commit-tree", kept.index, "-m", message }
    for _, parent in ipairs({ ... }) do
      argv[#argv + 1], argv[#argv + 2] = "-p", parent
    end
    return ask_id(ctx, argv)
  end
  -- A stash is a commit of the worktree on one of the index.
  local index = kept.index and kept.head and commit(kept.head)
  local worktree = index and commit(kept.head, index)
  return worktree ~= nil
    and ask(ctx, { "stash", "store", "--quiet", "-m", message, worktree }) ~= nil
end

---Whether something was staged since the rebase ended, which neither HEAD nor
---`kept` has: git itself stages new files alone.
---@param ctx gin.ActionContext
---@param kept gin.Aside
---@return boolean
local function is_staged_since(ctx, kept)
  local function changed(from)
    local argv = { "diff-index", "--cached", "--name-status", "--no-renames", from }
    local names = {}
    for status, name in (ask(ctx, argv) or ""):gmatch("(%a)\t([^\n]*)") do
      names[name] = status
    end
    return names
  end
  local others, before = changed(kept.index), changed("HEAD")
  local was = {}
  local listed = ask(ctx, { "ls-tree", "-r", "--name-only", kept.index }) or ""
  for name in listed:gmatch("[^\n]+") do
    was[name] = true
  end
  for name, status in pairs(before) do
    if others[name] and not (status == "A" and was[name]) then
      return true
    end
  end
  return false
end

---Stage again what was staged, `on_done` called after it.
---@param ctx gin.ActionContext
---@param kept gin.Aside
---@param on_done fun()
local function stage(ctx, kept, on_done)
  -- As when git refused to start.
  if is_staged(ctx, kept) then
    on_done()
    return
  end
  local function set_aside(why)
    ctx.host.echo(
      ("gin: what was staged %s; %s"):format(
        why,
        stash(ctx, kept) and "it waits in :GinStash" or "it could not be kept"
      ),
      "WarningMsg"
    )
    on_done()
  end
  if kept.index and is_staged_since(ctx, kept) then
    set_aside("before the rebase would undo what was staged since")
    return
  end
  -- git leaves new files staged, which the patch adds itself.
  ask(ctx, { "read-tree", "-m", "HEAD" })
  ctx.gin.command({ "apply", "--cached", "--whitespace=nowarn" }, {
    cwd = ctx.meta.parsed.root,
    stdin = kept.staged,
    silent = true,
  }, function(result)
    if result.code ~= 0 then
      set_aside("does not fit the rewritten commits")
      return
    end
    on_done()
  end)
end

---Put `kept` back once the rebase ended, whichever way; for one that stopped,
---its record waits.
---@param ctx gin.ActionContext
---@param kept gin.Aside
---@param on_done? fun() called when nothing more is to be put back now
function M.give_back(ctx, kept, on_done)
  on_done = on_done or function() end
  local root = ctx.meta.parsed.root
  if operation.read(ctx.host, root) then
    kept.taken_on = nil
    if working(ctx)[root] == kept then
      working(ctx)[root] = nil
    end
    on_done()
    return
  end
  if kept.done then
    on_done()
    return
  end
  kept.done = true
  local function finish()
    forget(ctx, kept)
    on_done()
  end
  -- git stashes the very commit it set aside.
  local stashed = kept.autostash and ask(ctx, { "stash", "list", "--format=%H" }) or ""
  local conflicts = kept.autostash ~= nil and stashed:find(kept.autostash, 1, true) ~= nil
  if conflicts then
    ctx.host.echo(
      "gin: what was not committed conflicts with the rewritten commits; it waits in :GinStash",
      "WarningMsg"
    )
  end
  if kept.fixup and head(ctx) == kept.fixup then
    ctx.gin.command({ "reset", "--quiet", "--soft", "HEAD^" }, {
      cwd = root,
      quiet = true,
    }, finish)
  elseif kept.staged and not conflicts then
    stage(ctx, kept, finish)
  else
    finish()
  end
end

---Whether the worktree has the files as they were staged.
---@param ctx gin.ActionContext
---@param kept gin.Aside
---@return boolean
local function is_there(ctx, kept)
  local names = ask(ctx, { "diff-tree", "-r", "-z", "--name-only", kept.head, kept.index })
  if not names then
    return false
  end
  local argv = { "--literal-pathspecs", "diff", "--quiet", kept.index, "--" }
  for name in names:gmatch("[^%z]+") do
    argv[#argv + 1] = name
  end
  return ask(ctx, argv) ~= nil
end

---Save what is left of a rebase that vim-gin started and that was ended
---elsewhere, or by nobody as the editor died: git put what was staged back
---unstaged at most. It goes to the stash, as something else may be staged by
---now.
---@param gin gin.Api
---@param host gin.Host
---@param root string
function M.save_left(gin, host, root)
  local ctx = { gin = gin, host = host, meta = { parsed = { root = root } } }
  ---@cast ctx gin.ActionContext
  local text = read(ctx, RECORD)
  if not text or working(ctx)[root] or read(ctx, COPY) == text then
    return
  end
  local kept = parse(text)
  -- Asking git lets other views read meanwhile.
  working(ctx)[root] = kept
  if kept.fixup and head(ctx) == kept.fixup then
    host.echo(
      "gin: what was staged is in the last commit, made to be joined; "
        .. "`git reset --soft HEAD^` stages it again",
      "WarningMsg"
    )
  elseif kept.index and not is_staged(ctx, kept) and not is_there(ctx, kept) then
    host.echo(
      "gin: what was staged before the rebase "
        .. (stash(ctx, kept) and "waits in :GinStash" or "could not be kept"),
      "WarningMsg"
    )
  end
  forget(ctx, kept)
end

return M
