-- The worktree and what the next commit takes of it. The index is edited
-- here as the list of a diff editor is: each file has a box telling how much
-- of its change is taken.

local action = require("gin.action")
local glyph = require("gin.glyph")
local paused = require("gin.view.paused")
local status = require("gin.status")
local support = require("gin.view.support")

local actions = {}

---The paths of the lines acted on.
---@param ctx gin.ActionContext
---@return gin.StatusPath[]
local function paths_of(ctx)
  local paths = {}
  for lnum = ctx.first, ctx.last do
    paths[#paths + 1] = ctx.meta.data.paths[lnum]
  end
  if #paths == 0 then
    action.nothing(ctx, "gin: no path on this line")
  end
  return paths
end

---The names of `found` in the worktree and the index, both of a rename.
---@param found gin.StatusPath
---@return string[]
local function names_of(found)
  return { found.path, found.x ~= "C" and found.y ~= "C" and found.old or nil }
end

---@param paths gin.StatusPath[]
---@return string[]
local function all_names(paths)
  local names = {}
  for _, found in ipairs(paths) do
    names = support.join(names, names_of(found))
  end
  return names
end

support.file_action(actions, function(ctx)
  return paths_of(ctx)[1].path
end)

---@param ctx gin.ActionContext
---@param opener string
---@param flags string[]
---@param found gin.StatusPath
local function open_diff(ctx, opener, flags, found)
  local names = { found.path, found.old }
  support.open(ctx, "diff", support.join(flags, support.pathspecs(names)), opener)
end

action.openers(
  actions,
  "diff",
  "show what is not staged of the file, or what is when all of it is",
  function(ctx, opener)
    local found = paths_of(ctx)[1]
    if found.untracked or found.ignored then
      support.open_file(ctx, found.path, opener)
    else
      open_diff(ctx, opener, found.taken == "all" and { "--cached" } or {}, found)
    end
  end
)

for name, def in pairs({
  ["diff:cached"] = { "show what is staged of the file", "--cached" },
  ["diff:HEAD"] = { "show all of the change of the file since the last commit", "HEAD" },
}) do
  action.openers(actions, name, def[1], function(ctx, opener)
    open_diff(ctx, opener, { def[2] }, paths_of(ctx)[1])
  end)
end

action.openers(actions, "edit:index", "edit the file as it is staged", function(ctx, opener)
  support.open(ctx, "edit", { paths_of(ctx)[1].path }, opener)
end)

---The command that stages all of the change of `paths`. The old path of a
---rename staged already is gone from both the worktree and the index, which
---git add would refuse to look for.
---@param paths gin.StatusPath[]
---@return string[]
local function stage(paths)
  local names = {}
  for _, found in ipairs(paths) do
    names = support.join(names, { found.path, found.y == "R" and found.old or nil })
  end
  return support.join({ "add", "--all" }, support.pathspecs(names))
end

---@param paths gin.StatusPath[]
---@return string[]
local function unstage(paths)
  return support.join({ "reset", "--quiet" }, support.pathspecs(all_names(paths)))
end

actions.toggle = {
  desc = "leave out the files wholly staged, and stage the others wholly",
  changes = true,
  fn = function(ctx)
    local staged, others = {}, {}
    for _, found in ipairs(paths_of(ctx)) do
      table.insert(found.taken == "all" and staged or others, found)
    end
    local commands = {}
    if #staged > 0 then
      commands[#commands + 1] = unstage(staged)
    end
    if #others > 0 then
      commands[#commands + 1] = stage(others)
    end
    support.change(ctx, commands)
  end,
}

actions.stage = {
  desc = "stage all of the change of the files",
  changes = true,
  fn = function(ctx)
    support.change(ctx, { stage(paths_of(ctx)) })
  end,
}

actions["stage:intent-to-add"] = {
  desc = "tell git of untracked files without staging what they hold",
  changes = true,
  fn = function(ctx)
    local names = all_names(paths_of(ctx))
    support.change(ctx, { support.join({ "add", "--intent-to-add" }, support.pathspecs(names)) })
  end,
}

actions.unstage = {
  desc = "leave the files out of the next commit",
  changes = true,
  fn = function(ctx)
    support.change(ctx, { unstage(paths_of(ctx)) })
  end,
}

actions.patch = {
  desc = "choose in three panes what of the file to stage, or how to resolve its conflicts",
  changes = true,
  fn = function(ctx)
    local found = paths_of(ctx)[1]
    if found.path:sub(-1) == "/" then
      error("gin: choose a file rather than a directory", 0)
    end
    local parsed = ctx.meta.parsed
    local enc = parsed.params.enc
    local params = type(enc) == "string" and { enc = enc } or {}
    if found.conflict then
      local chaperon = require("gin.command.chaperon")
      chaperon.open(ctx.gin, ctx.host, parsed.root, found.path, params)
    else
      local patch = require("gin.command.patch")
      patch.open(ctx.gin, ctx.host, parsed.root, found.path, nil, params)
    end
  end,
}

paused.add(actions)

---Whether git has a commit to go back to.
---@param ctx gin.ActionContext
---@return boolean
local function has_head(ctx)
  return support.query(ctx, { "rev-parse", "--verify", "--quiet", "HEAD" }).code == 0
end

---Refuse to write `names` over what git does not know, as that would go
---unasked: a file put where one was renamed or taken out of the index, a
---directory where a file was, or a file where the directory of one was.
---@param ctx gin.ActionContext
---@param names string[]
local function refuse_in_the_way(ctx, names)
  local root = ctx.meta.parsed.root .. "/"
  local function refuse(name)
    error(("gin: %s is in the way, and git does not keep it; move it away first"):format(name), 0)
  end
  local others = support.ask(
    ctx,
    support.join({ "ls-files", "--others", "--directory", "-z" }, support.pathspecs(names))
  )
  if others ~= "" then
    refuse((others:match("^[^%z]+")))
  end
  local written = {}
  for _, name in ipairs(names) do
    written[name] = true
  end
  ---Whether git knows the files in the directory `name`, and all of them are
  ---to be written again.
  local function goes_too(name)
    local within =
      support.ask(ctx, support.join({ "ls-files", "--cached", "-z" }, support.pathspecs({ name })))
    for file in within:gmatch("[^%z]+") do
      if file == name or not written[file] then
        return false
      end
    end
    return within ~= ""
  end
  for _, name in ipairs(names) do
    if ctx.host.is_dir(root .. name) and not goes_too(name) then
      refuse(name)
    end
    local parent = name:match("^(.*)/")
    while parent do
      local file = ctx.host.is_link(root .. parent) or ctx.host.is_file(root .. parent)
      if file and not written[parent] then
        refuse(parent)
      end
      parent = parent:match("^(.*)/")
    end
  end
end

---Refuse `names` when a pathspec of one takes a file that is not among them,
---as where a directory gave way to a file of its name.
---@param ctx gin.ActionContext
---@param names string[]
local function refuse_others_within(ctx, names)
  local given = {}
  for _, name in ipairs(names) do
    given[name] = true
  end
  local listings = { support.join({ "ls-files", "--cached", "-z" }, support.pathspecs(names)) }
  if has_head(ctx) then
    listings[2] = support.join(
      { "--literal-pathspecs", "ls-tree", "-r", "--name-only", "--full-tree", "-z", "HEAD", "--" },
      names
    )
  end
  for _, argv in ipairs(listings) do
    for name in support.ask(ctx, argv):gmatch("[^%z]+") do
      if not given[name] then
        error(("gin: %s would be discarded too; choose it as well"):format(name), 0)
      end
    end
  end
end

---Refuse to discard what is a repository of its own: git would leave it as
---it is without a word.
---@param ctx gin.ActionContext
---@param paths gin.StatusPath[]
local function refuse_repositories(ctx, paths)
  for _, found in ipairs(paths) do
    local marker = ctx.meta.parsed.root .. "/" .. found.path .. ".git"
    if found.untracked and (ctx.host.is_dir(marker) or ctx.host.is_file(marker)) then
      error(("gin: %s is a repository of its own; delete it yourself"):format(found.path), 0)
    end
  end
  local listed = support.ask(
    ctx,
    support.join({ "ls-files", "--stage", "-z" }, support.pathspecs(all_names(paths)))
  )
  for entry in listed:gmatch("[^%z]+") do
    local submodule = entry:match("^160000 [^\t]*\t(.*)$")
    if submodule then
      error(("gin: %s is a submodule; discard its changes in there"):format(submodule), 0)
    end
  end
end

---Refuse what cannot be discarded of `paths`, then ask before it is lost:
---git has no way back to it.
---@param ctx gin.ActionContext
---@param paths gin.StatusPath[]
---@param what string
---@param written string[] the names git writes the files of again
---@return boolean
local function confirm_discard(ctx, paths, what, written)
  for _, found in ipairs(paths) do
    if found.conflict then
      error(("gin: %s is in conflict; resolve it instead"):format(found.path), 0)
    elseif found.ignored then
      error(("gin: %s is ignored, and no change"):format(found.path), 0)
    end
  end
  refuse_repositories(ctx, paths)
  if #written > 0 then
    refuse_in_the_way(ctx, written)
  end
  local name = #paths == 1 and paths[1].path or (#paths .. " files")
  if #paths == 1 and paths[1].untracked then
    return ctx.host.confirm(("gin: delete %s, which git does not keep?"):format(name))
  end
  return ctx.host.confirm(("gin: discard %s of %s?"):format(what, name))
end

---`names` without those within another of them, which a pathspec takes as
---well: git refuses to be told of both sides of a move between a file and a
---directory of its name.
---@param names string[]
---@return string[]
local function outermost(names)
  local given, kept = {}, {}
  for _, name in ipairs(names) do
    given[name] = true
  end
  for _, name in ipairs(names) do
    local parent = name:match("^(.*)/")
    while parent and not given[parent] do
      parent = parent:match("^(.*)/")
    end
    if not parent then
      kept[#kept + 1] = name
    end
  end
  return kept
end

actions.discard = {
  desc = "make the files what the last commit has, once confirmed, deleting new ones",
  changes = true,
  fn = function(ctx)
    local paths = paths_of(ctx)
    local tracked, untracked = {}, {}
    for _, found in ipairs(paths) do
      table.insert(found.untracked and untracked or tracked, found)
    end
    if #tracked > 0 then
      refuse_others_within(ctx, all_names(tracked))
    end
    if not confirm_discard(ctx, paths, "every change", all_names(tracked)) then
      return
    end
    local commands = {}
    if #tracked > 0 then
      commands[#commands + 1] = support.join(
        has_head(ctx) and { "restore", "--source=HEAD", "--staged", "--worktree" }
          or { "rm", "--quiet", "-r", "--force" },
        support.pathspecs(outermost(all_names(tracked)))
      )
    end
    if #untracked > 0 then
      commands[#commands + 1] = support.join(
        { "clean", "--quiet", "--force", "-d" },
        support.pathspecs(all_names(untracked))
      )
    end
    support.change(ctx, commands)
  end,
}

actions["discard:worktree"] = {
  desc = "make the files what is staged of them, once confirmed",
  changes = true,
  fn = function(ctx)
    local paths = paths_of(ctx)
    for _, found in ipairs(paths) do
      if found.untracked then
        error(("gin: nothing of %s is staged; discard deletes it"):format(found.path), 0)
      end
    end
    local names = {}
    for _, found in ipairs(paths) do
      names[#names + 1] = found.path
    end
    if confirm_discard(ctx, paths, "what is not staged", names) then
      support.change(ctx, { support.join({ "restore", "--worktree" }, support.pathspecs(names)) })
    end
  end,
}

support.stash_actions(actions)

actions.stash = {
  desc = "stash every change of the files, staged or not",
  changes = true,
  fn = function(ctx)
    local names = support.pathspecs(all_names(paths_of(ctx)))
    support.change(ctx, {
      support.join({ "stash", "push", "--quiet", "--include-untracked" }, names),
    })
  end,
}

actions.commit = {
  desc = "commit what is staged",
  changes = true,
  fn = function(ctx)
    support.commit(ctx, { "commit" })
  end,
}

---Whether to go on rewriting the last commit.
---@param ctx gin.ActionContext
---@return boolean
local function may_amend(ctx)
  return support.may_rewrite(ctx, { support.ask(ctx, { "rev-parse", "--verify", "HEAD" }) })
end

actions["commit:amend"] = {
  desc = "make the last commit again with what is staged, editing its message",
  changes = true,
  fn = function(ctx)
    if may_amend(ctx) then
      support.commit(ctx, { "commit", "--amend" })
    end
  end,
}

actions.amend = {
  desc = "join what is staged to the last commit, its message kept",
  changes = true,
  fn = function(ctx)
    if support.query(ctx, { "diff", "--cached", "--quiet" }).code == 0 then
      error("gin: nothing is staged to join to the last commit", 0)
    end
    if may_amend(ctx) then
      support.commit(ctx, { "commit", "--amend", "--no-edit" })
    end
  end,
}

actions["yank:path"] = {
  desc = "yank the paths",
  fn = function(ctx)
    local names = {}
    for _, found in ipairs(paths_of(ctx)) do
      names[#names + 1] = found.path
    end
    ctx.host.yank(table.concat(names, "\n"))
  end,
}

---The glyph of the box of a file by how much of its change is staged.
---@param glyphs gin.Glyphs
---@param taken "all"|"part"|"none"
---@return string
local function box(glyphs, taken)
  return taken == "all" and glyphs.checked or taken == "part" and glyphs.partial or ""
end

---@type gin.View
return {
  fetch = function(gin, parsed, opts, on_exit, host)
    gin.git(support.join({ "status", "--short", "--branch" }, parsed.argv), opts, function(result)
      paused.fetch(gin, host, parsed.root, function(stopped, about)
        on_exit(result, { stopped = stopped, about = about })
      end)
    end)
  end,
  title = { "status" },
  filetype = "gin-status",
  line_items = true,
  live = true,
  decorate = function(meta, host)
    meta.data.paths = status.parse(meta.lines)
    if meta.data.stopped then
      local conflicts = 0
      for _, found in pairs(meta.data.paths) do
        conflicts = conflicts + (found.conflict and 1 or 0)
      end
      meta.data.banner = paused.banner(host, meta.data.stopped, meta.data.about, conflicts)
    end
    local glyphs = glyph.resolve(host)
    if glyphs.checked == "" and glyphs.partial == "" then
      return
    end
    -- Beside the text rather than in it, for a search or a yank to pass by.
    meta.data.annotations = {}
    -- As wide with no box shown, so that staging moves no text.
    local blank = (" "):rep(math.max(host.width(glyphs.checked), host.width(glyphs.partial)))
    for lnum = 1, #meta.lines do
      local found = meta.data.paths[lnum]
      local mark = found and box(glyphs, found.taken) or ""
      meta.data.annotations[lnum] = { { text = mark ~= "" and mark or blank, style = { fg = 5 } } }
    end
  end,
  tally = function(meta, glyphs)
    local count, total = { all = 0, part = 0, none = 0 }, 0
    for _, found in pairs(meta.data.paths) do
      count[found.taken] = count[found.taken] + 1
      total = total + 1
    end
    if total == 0 then
      return "clean"
    end
    local words = {}
    for _, taken in ipairs({ "all", "part" }) do
      if count[taken] > 0 then
        words[#words + 1] = glyph.lead(box(glyphs, taken)) .. count[taken]
      end
    end
    words[#words + 1] = (#words > 0 and "of " or "")
      .. total
      .. (total == 1 and " file" or " files")
    return table.concat(words, "  ")
  end,
  detail = require("gin.view.file_detail").of_status,
  actions = actions,
  primary = "diff",
  secondary = "file",
  yank = "yank:path",
}
