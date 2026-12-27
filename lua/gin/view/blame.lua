-- A file with, on each line, the commit that wrote it. The buffer holds the
-- file itself, highlighted as the file; what is told of each line shows
-- before it as virtual text, so that the two never fall apart. The arguments
-- are the commit, if any, the options, `--` and the path.

local action = require("gin.action")
local block = require("gin.view.block")
local blame = require("gin.blame")
local commits = require("gin.view.commits")
local glyph = require("gin.glyph")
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

-- The settings that choose what stands before a line, but for the values that
-- leave it as it is.
local FORMS =
  "^blame[.](date|showemail|coloring|blankboundary|markignoredlines|markunblamablelines)$"
local UNSET = { ["false"] = true, no = true, off = true, none = true, ["0"] = true, [""] = true }

---Whether the configuration, as git prints it, chooses it.
---@param stdout string
---@return boolean
local function configured(stdout)
  local last = {}
  for name, value in stdout:gmatch("([^ \n]+)([^\n]*)") do
    last[name] = value == "" or not UNSET[value:sub(2):lower()]
  end
  for _, chosen in pairs(last) do
    if chosen then
      return true
    end
  end
  return false
end

---@type gin.View
return {
  title = { "blame" },
  filetype = "gin-blame",
  -- What git prints for programs tells what each line stands for. What it
  -- prints for people is asked for as well where the user chose its form.
  fetch = function(gin, parsed, opts, on_exit)
    local _, _, options = split(parsed.argv)
    local results = {}
    local function run(key, argv, color, done)
      gin.git(argv, { cwd = opts.cwd, color = color }, function(result)
        results[key] = result
        done()
      end)
    end
    local function shown()
      if results.shown and results.told then
        on_exit(results.shown, { porcelain = results.told.stdout })
      end
    end
    local function by_git(done)
      run("shown", support.join({ "blame" }, parsed.argv), opts.color, done)
    end
    local formed = blame.formed(options)
    local function own()
      local data = { porcelain = results.told.stdout, own = true }
      local ids = blame.boundaries(blame.parse(data.porcelain))
      if not ids[1] then
        on_exit(results.told, data)
        return
      end
      local stdin = table.concat(ids, "\n") .. "\n"
      gin.git({ "cat-file", "--batch" }, { cwd = opts.cwd, stdin = stdin }, function(result)
        data.boundaries = result.stdout
        on_exit(results.told, data)
      end)
    end
    local function told()
      if formed then
        shown()
      elseif results.config and results.told then
        if configured(results.config.stdout) then
          by_git(shown)
        else
          own()
        end
      end
    end
    -- Rather than in i18n.logOutputEncoding.
    local flags = { "blame", "--porcelain", "--encoding=UTF-8" }
    run("told", support.join(flags, parsed.argv), nil, told)
    if formed then
      by_git(shown)
    else
      run("config", { "config", "--get-regexp", FORMS }, nil, told)
    end
  end,
  decorate = function(meta, host)
    local lines = blame.parse(meta.data.porcelain or "")
    meta.data.porcelain = nil
    local texts, annotations
    if not meta.data.own then
      texts, annotations = blame.split(meta.lines, meta.spans, lines)
    elseif lines[1] then
      texts = {}
      for lnum, line in ipairs(lines) do
        texts[lnum] = (blame.text(line))
      end
      blame.look_past_roots(lines, meta.data.boundaries or "")
      annotations = blame.tell(host, lines, os.time(), glyph.resolve(host))
    end
    if not texts then
      return
    end
    meta.lines, meta.spans = texts, {}
    meta.data.blame, meta.data.annotations = lines, annotations
    meta.data.marked = lines[1] ~= nil and select(2, blame.text(lines[1]))
    for lnum, line in ipairs(lines) do
      meta.entries[lnum] = line.id and { line.id } or false
    end
  end,
  detect = function(meta)
    return meta.data.blame and split(meta.parsed.argv) or nil
  end,
  live = true,
  commits = true,
  blocks = block.commits,
  detail = require("gin.view.commit_detail").detail,
  actions = actions,
  primary = "show",
  secondary = "parent",
  yank = "yank:commit",
}
