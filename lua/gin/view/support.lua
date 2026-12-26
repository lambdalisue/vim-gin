-- What several views share: running git for an action, opening another view
-- from one, and following a line to its file.

local action = require("gin.action")
local diff = require("gin.diff")
local texts = require("gin.text")
local view = require("gin.view")

local M = {}

---The words of every list in turn.
---@param ... string[]
---@return string[]
function M.join(...)
  local argv = {}
  for _, list in ipairs({ ... }) do
    for _, word in ipairs(list) do
      argv[#argv + 1] = word
    end
  end
  return argv
end

-- What the user may have set that git would leave the paths of a diff
-- unreadable by, or hand the diff to a program of its own.
local READABLE = {
  "-c",
  "diff.noprefix=false",
  "-c",
  "diff.mnemonicPrefix=false",
  "-c",
  "diff.relative=false",
  "-c",
  "diff.srcPrefix=a/",
  "-c",
  "diff.dstPrefix=b/",
}

---The git words of a `command` that prints diffs, as gin.diff reads them.
---@param command string
---@return string[]
function M.diff_command(command)
  return M.join(READABLE, { command, "--no-ext-diff" })
end

---A pathspec naming exactly `path`, whatever characters git would take for
---a pattern it has.
---@param path string
---@return string
function M.pathspec(path)
  if path:find("[*?%[\\]") or path:sub(1, 1) == ":" then
    return ":(literal)" .. path
  end
  return path
end

---@param paths string[]
---@return string[]
function M.pathspecs(paths)
  local specs = { "--" }
  for _, path in ipairs(paths) do
    specs[#specs + 1] = M.pathspec(path)
  end
  return specs
end

---Run git for an action and wait for it, in the worktree of the buffer acted
---on.
---@param ctx gin.ActionContext
---@param argv string[]
---@return gin.RunResult
function M.query(ctx, argv)
  return ctx.gin.git(argv, { cwd = ctx.meta.parsed.root }) --[[@as gin.RunResult]]
end

---What git prints for `argv` without the last newline, or an error with what
---it says went wrong.
---@param ctx gin.ActionContext
---@param argv string[]
---@return string
function M.ask(ctx, argv)
  local result = M.query(ctx, argv)
  if result.code ~= 0 then
    error("gin: " .. result.stderr:gsub("\n+$", ""), 0)
  end
  return (result.stdout:gsub("\n$", ""))
end

---The commits `ids` in the order they were made, each after its parents.
---@param ctx gin.ActionContext
---@param ids string[]
---@return string[]
function M.in_order(ctx, ids)
  if not ids[2] then
    return ids
  end
  local wanted, ordered = {}, {}
  for _, id in ipairs(ids) do
    wanted[id] = true
  end
  -- What is before them all need not be gone through.
  local base = M.query(ctx, M.join({ "merge-base", "--octopus" }, ids))
  local since = base.code == 0 and { "--not", base.stdout:match("^%x+") .. "^@" } or {}
  local argv = M.join({ "rev-list", "--topo-order", "--reverse" }, ids, since)
  for id in M.ask(ctx, argv):gmatch("%x+") do
    if wanted[id] then
      ordered[#ordered + 1] = id
    end
  end
  return ordered
end

---Run each of `commands` in turn, quietly, as the views read again show the
---result, up to the first that fails.
---@param ctx gin.ActionContext
---@param commands string[][]
---@param on_exit? fun(result: gin.RunResult) called once, with the last result
function M.change(ctx, commands, on_exit)
  local function step(i)
    ctx.gin.command(commands[i], { cwd = ctx.meta.parsed.root, quiet = true }, function(result)
      if result.code == 0 and commands[i + 1] then
        step(i + 1)
      elseif on_exit then
        on_exit(result)
      end
    end)
  end
  step(1)
end

---Run `git commit`, telling only which commit it made: the views show the
---rest, and more than a line would wait for a key to go on.
---@param ctx gin.ActionContext
---@param argv string[]
function M.commit(ctx, argv)
  ctx.gin.command(argv, { cwd = ctx.meta.parsed.root, quiet = true }, function(result)
    local made = result.code == 0 and result.stdout:match("[^\n]+")
    if made then
      ctx.host.echo(made)
    end
  end)
end

---Add the actions that stash what the worktree has.
---@param actions table<string, gin.Action>
function M.stash_actions(actions)
  for name, def in pairs({
    ["stash:all"] = { "stash every change, new files as well", "--include-untracked" },
    ["stash:keep-index"] = {
      "stash every change, new files as well, leaving what is staged there too",
      "--include-untracked",
      "--keep-index",
    },
    ["stash:staged"] = { "stash what is staged alone", "--staged" },
  }) do
    actions[name] = {
      desc = def[1],
      changes = true,
      fn = function(ctx)
        M.change(ctx, { M.join({ "stash", "push", "--quiet" }, { def[2], def[3] }) })
      end,
    }
  end
end

---Open the view `name` from an action, in the worktree of the buffer acted on.
---@param ctx gin.ActionContext
---@param name string
---@param argv string[]
---@param opener string
---@param line? gin.ViewLine
---@return integer bufnr
function M.open(ctx, name, argv, opener, line)
  return view.open(ctx.gin, ctx.host, name, argv, {
    cwd = ctx.meta.parsed.root,
    opener = opener,
    params = { enc = ctx.meta.parsed.params.enc },
    line = line,
  })
end

---Open the file of the worktree at `path`, relative to its root.
---@param ctx gin.ActionContext
---@param path string
---@param opener string
---@param lnum? integer
---@return integer bufnr
function M.open_file(ctx, path, opener, lnum)
  local file = ctx.meta.parsed.root .. "/" .. path
  local enc = ctx.meta.parsed.params.enc
  local params, args = type(enc) == "string" and { enc = enc } or {}, nil
  local fits, wrong = pcall(texts.check_file, ctx.host, ctx.host.read_file(file) or "", params)
  if fits then
    args = texts.file_args(ctx.host, file, params)
  else
    ctx.host.echo(tostring(wrong), "WarningMsg")
  end
  local bufnr = ctx.host.open(file, { opener = opener, args = args })
  if lnum then
    ctx.host.cursor(bufnr, lnum)
  end
  return bufnr
end

---Add `file` to `actions`, opening the file of the worktree `of` finds for
---the line, at the line it tells.
---@param actions table<string, gin.Action>
---@param of fun(ctx: gin.ActionContext): string?, integer?
function M.file_action(actions, of)
  action.openers(actions, "file", "open the file of the worktree", function(ctx, opener)
    local path, lnum = of(ctx)
    if not path then
      action.nothing(ctx, "gin: no file on this line")
      return
    end
    M.open_file(ctx, path, opener, lnum)
  end)
end

---Whether any of `ids` is in a remote-tracking branch, and so may be known to
---others.
---@param ctx gin.ActionContext
---@param ids string[]
---@return boolean
function M.published(ctx, ids)
  for _, id in ipairs(ids) do
    local argv = { "for-each-ref", "--count=1", "--contains", id, "--format=x", "refs/remotes" }
    if M.ask(ctx, argv) ~= "" then
      return true
    end
  end
  return false
end

---Whether to go on rewriting `ids`: asked only when one of them is in a
---remote-tracking branch, as the reflog brings back any other.
---@param ctx gin.ActionContext
---@param ids string[]
---@return boolean
function M.may_rewrite(ctx, ids)
  return not M.published(ctx, ids)
    or ctx.host.confirm(
      ("gin: %s is in a remote-tracking branch already; rewrite it?"):format(
        #ids == 1 and "the commit" or "one of the commits"
      )
    )
end

---Mark each file section of a diff for folding and following.
---@param meta gin.ViewMeta
function M.decorate_diff(meta)
  local unsigned = false
  for _, word in ipairs(meta.parsed.argv) do
    unsigned = unsigned
      or word:find("^%-%-word%-diff") ~= nil and word ~= "--word-diff=none"
      or word:find("^%-%-color%-words") ~= nil
  end
  local parsed = diff.parse(meta.lines, unsigned)
  meta.data.diff = parsed
  local folds = {}
  for _, file in ipairs(parsed.files) do
    if file.last > file.first then
      folds[#folds + 1] = { file.first, file.last }
    end
  end
  meta.data.folds = folds
end

---Say `note` in gray beside an empty line when git printed nothing, so that
---an empty buffer is not taken for one still being read or gone wrong.
---@param meta gin.ViewMeta
---@param note string
function M.note_empty(meta, note)
  for _, line in ipairs(meta.lines) do
    if line ~= "" then
      return
    end
  end
  meta.lines = { "" }
  meta.data.annotations = { { { text = note, style = { fg = 8 } } } }
end

---The commit or the stage a side of a diff takes its files from; nil for the
---files of the worktree.
---@param ctx gin.ActionContext
---@param side gin.DiffSide
---@return string?
local function rev_of(ctx, side)
  if side.kind == "base" then
    return M.ask(ctx, { "merge-base", side.revs[1], side.revs[2] })
  end
  return side.rev
end

---Open the file a diff line shows, at that line, on the side asked for: by
---default the new one, or the old one for a removed line or file. The files
---of the worktree open themselves, those of the index to be edited there,
---and any other as the commit has them.
---@param ctx gin.ActionContext
---@param opener string
---@param side? "old"|"new"
---@param sides_of fun(ctx: gin.ActionContext): { old: gin.DiffSide, new: gin.DiffSide }
local function jump(ctx, opener, side, sides_of)
  local parsed = ctx.meta.data.diff
  local info = parsed and parsed.lines[ctx.first]
  local file = info and diff.file_at(parsed, ctx.first)
  if not file then
    action.nothing(ctx, "gin: no file on this line")
    return
  end
  if not side then
    side = (info.old and not info.new or file.status == "removed") and "old" or "new"
  end
  if (side == "old" and file.status == "added") or (side == "new" and file.status == "removed") then
    error(("gin: this side has no %s"):format(info.path), 0)
  end
  local lnum = info[side] or 1
  local path = side == "old" and info.from or info.path
  local target = sides_of(ctx)[side]
  if target.kind == "worktree" then
    M.open_file(ctx, path, opener, lnum)
  elseif target.kind == "index" and not file.combined then
    M.open(ctx, "edit", { path }, opener, lnum)
  else
    -- The old side of a conflict is the version of the branch merged into.
    M.open(ctx, "file", { rev_of(ctx, target) or ":2", path }, opener, lnum)
  end
end

---Add jump, jump:old and jump:new (each with its opener variants) to
---`actions`, and file, opening the file of the worktree there.
---@param actions table<string, gin.Action>
---@param sides_of fun(ctx: gin.ActionContext): { old: gin.DiffSide, new: gin.DiffSide }
function M.jump_actions(actions, sides_of)
  action.openers(actions, "jump", "open the file at this line", function(ctx, opener)
    jump(ctx, opener, nil, sides_of)
  end)
  action.openers(
    actions,
    "jump:old",
    "open the file before the change at this line",
    function(ctx, opener)
      jump(ctx, opener, "old", sides_of)
    end
  )
  action.openers(
    actions,
    "jump:new",
    "open the file after the change at this line",
    function(ctx, opener)
      jump(ctx, opener, "new", sides_of)
    end
  )
  M.file_action(actions, function(ctx)
    local info = ctx.meta.data.diff and ctx.meta.data.diff.lines[ctx.first]
    return info and info.path, info and info.new
  end)
end

return M
