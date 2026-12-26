-- A file with, on each line, the commit that wrote it. The buffer holds the
-- file itself, highlighted as the file; what git tells of each line shows
-- before it as virtual text, so that the two never fall apart. The arguments
-- are the commit, if any, the options, `--` and the path.

local action = require("gin.action")
local block = require("gin.view.block")
local blame = require("gin.blame")
local commits = require("gin.view.commits")
local support = require("gin.view.support")

local actions = {}
commits.add(actions)

---@param argv string[]
---@return string path
---@return string? rev
---@return string[] options
local function split(argv)
  local rev, options = nil, {}
  for i = 1, #argv - 2 do
    if i == 1 and argv[i]:sub(1, 1) ~= "-" then
      rev = argv[i]
    else
      options[#options + 1] = argv[i]
    end
  end
  return argv[#argv] or "", rev, options
end

support.file_action(actions, function(ctx)
  local line = (ctx.meta.data.blame or {})[ctx.first]
  return (split(ctx.meta.parsed.argv)), line and line.number or ctx.first
end)

action.openers(
  actions,
  "log:file",
  "show the log of the commits that changed the file",
  function(ctx, opener)
    local path, rev = split(ctx.meta.parsed.argv)
    support.open(ctx, "log", support.join({ rev }, support.pathspecs({ path })), opener)
  end
)

action.openers(
  actions,
  "parent",
  "show who wrote the line before the commit that wrote it here",
  function(ctx, opener)
    local id = action.entry(ctx)[1]
    local line = ctx.meta.data.blame[ctx.first]
    if not line.previous then
      error("gin: the file is as old as the line", 0)
    end
    local _, _, options = split(ctx.meta.parsed.argv)
    local before, after = line.previous .. ":" .. line.previous_path, id .. ":" .. line.path
    local changed = support.ask(
      ctx,
      support.join(support.diff_command("diff"), { "--no-color", "--unified=0", before, after })
    )
    support.open(
      ctx,
      "blame",
      support.join({ line.previous }, blame.whole(options), { "--", line.previous_path }),
      opener,
      blame.origin(changed, line.original)
    )
  end
)

---@type gin.View
return {
  title = { "blame" },
  filetype = "gin-blame",
  -- What git prints for people is shown, and what it prints for programs
  -- tells what each line of it stands for.
  fetch = function(gin, parsed, opts, on_exit)
    local results, waiting = {}, 2
    for i, flags in ipairs({ {}, { "--porcelain" } }) do
      local argv = support.join({ "blame" }, flags, parsed.argv)
      gin.git(argv, { cwd = opts.cwd, color = i == 1 and opts.color }, function(result)
        results[i] = result
        waiting = waiting - 1
        if waiting == 0 then
          on_exit(results[1], { porcelain = results[2].stdout })
        end
      end)
    end
  end,
  decorate = function(meta)
    local lines = blame.parse(meta.data.porcelain or "")
    meta.data.porcelain = nil
    local texts, annotations = blame.split(meta.lines, meta.spans, lines)
    if not texts then
      return
    end
    meta.lines, meta.spans = texts, {}
    meta.data.blame, meta.data.annotations = lines, annotations
    for lnum, line in ipairs(lines) do
      meta.entries[lnum] = line.id and { line.id } or false
    end
  end,
  detect = function(meta)
    return meta.data.blame and split(meta.parsed.argv) or nil
  end,
  live = true,
  commits = true,
  scattered_commits = true,
  blocks = block.commits,
  detail = require("gin.view.commit_detail").detail,
  actions = actions,
  primary = "show",
  secondary = "parent",
  yank = "yank:commit",
}
