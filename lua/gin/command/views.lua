-- The Ex commands that open views, such as :GinStatus. Each takes the ++
-- options of vim-gin, then the arguments of its git command.

local args = require("gin.args")
local place = require("gin.command.path")
local view = require("gin.view")

local M = {}

---@class gin.ViewCommand: gin.CompletedCommand
---@field view? string the view its arguments are for, unless it has a `run`
---@field run? fun(gin: gin.Api, host: gin.Host, words: string[], opts: gin.ViewCommandOptions)

---How an Ex command was given.
---@class gin.ViewCommandOptions
---@field bang? boolean
---@field mods? string
---@field first? integer the first line of the range, when one was given
---@field last? integer

---The options of a view that reads what git prints: a processor would leave
---the view nothing to act on.
local OPTIONS = { opener = "value", monochrome = "flag", filetype = "value", worktree = "value" }

-- Those of the commands that open files to edit.
local EDIT = { opener = "value", worktree = "value" }
local PANES = { worktree = "value" }

-- The options of git blame that take the word after them as their value.
local VALUED = { ["-L"] = true, ["-S"] = true, ["--contents"] = true, ["--date"] = true }
VALUED["--ignore-rev"], VALUED["--ignore-revs-file"] = true, true

---The options among the arguments of git blame, and the words naming the
---commit and the file.
---@param words string[]
---@return string[]
---@return string[]
local function blame_arguments(words)
  local flags, files = {}, {}
  local i = 1
  while words[i] do
    local word = words[i]
    if word == "--" then
      files[#files + 1], files[#files + 2] = word, words[i + 1]
      break
    elseif word:sub(1, 1) ~= "-" then
      files[#files + 1] = word
    else
      flags[#flags + 1] = word
      if VALUED[word] then
        i = i + 1
        flags[#flags + 1] = words[i]
      end
    end
    i = i + 1
  end
  return flags, files
end

---@type table<string, gin.ViewCommand>
M.COMMANDS = {
  GinStatus = { name = "GinStatus", shortest = 7, view = "status", options = OPTIONS },
  GinDiff = { name = "GinDiff", shortest = 4, view = "diff", options = view.OPTIONS },
  GinLog = { name = "GinLog", shortest = 5, view = "log", options = OPTIONS },
  GinShow = { name = "GinShow", shortest = 5, view = "show", options = OPTIONS },
  GinBranch = { name = "GinBranch", shortest = 6, view = "branch", options = OPTIONS },
  GinTag = { name = "GinTag", shortest = 5, view = "tag", options = OPTIONS },
  GinStash = { name = "GinStash", shortest = 7, view = "stash", options = OPTIONS },
  GinWorktree = { name = "GinWorktree", shortest = 4, view = "worktree", options = OPTIONS },
  GinBrowse = {
    name = "GinBrowse",
    shortest = 6,
    options = require("gin.command.browse").OPTIONS,
    run = function(gin, host, words, opts)
      require("gin.command.browse").run(gin, host, words, opts.first, opts.last)
    end,
  },
  GinReflog = { name = "GinReflog", shortest = 4, view = "reflog", options = OPTIONS },
  GinBlame = {
    name = "GinBlame",
    shortest = 5,
    options = OPTIONS,
    run = function(gin, host, words, opts)
      local options, rest = args.parse(words)
      args.validate(options, OPTIONS)
      local flags, files = blame_arguments(rest)
      local root, path, rev = place.file(gin, host, files, options)
      local argv = { rev }
      for _, word in ipairs(flags) do
        argv[#argv + 1] = word
      end
      argv[#argv + 1], argv[#argv + 2] = "--", path
      local opener, filetype = options.opener, options.filetype
      -- Asked of the file looked at, it is about the line looked at.
      local line
      if not rev and host.bufname() == root .. "/" .. path then
        for _, buf in ipairs(host.buffers()) do
          line = buf.path == host.bufname() and host.line(buf.bufnr) or line
        end
      end
      local number = line
      view.open(gin, host, "blame", argv, {
        cwd = root,
        opener = type(opener) == "string" and opener or nil,
        filetype = type(filetype) == "string" and filetype or nil,
        monochrome = options.monochrome ~= nil,
        mods = opts.mods,
        reload = opts.bang,
        line = number and function(meta)
          return require("gin.blame").row(meta.data.blame or {}, number)
        end or nil,
      })
    end,
  },
  GinEdit = {
    name = "GinEdit",
    shortest = 4,
    options = EDIT,
    run = function(gin, host, words, opts)
      local options, rest = args.parse(words)
      args.validate(options, EDIT)
      local root, path, rev = place.file(gin, host, rest, options)
      local opener = options.opener
      view.open(gin, host, rev and "file" or "edit", rev and { rev, path } or { path }, {
        cwd = root,
        opener = type(opener) == "string" and opener or nil,
        mods = opts.mods,
        reload = opts.bang,
      })
    end,
  },
  GinChaperon = {
    name = "GinChaperon",
    shortest = 5,
    options = PANES,
    run = function(gin, host, words)
      local options, rest = args.parse(words)
      args.validate(options, PANES)
      local root, path = place.file(gin, host, rest, options)
      require("gin.command.chaperon").open(gin, host, root, path)
    end,
  },
  GinPatch = {
    name = "GinPatch",
    shortest = 4,
    options = PANES,
    run = function(gin, host, words)
      local options, rest = args.parse(words)
      args.validate(options, PANES)
      local root, path, rev = place.file(gin, host, rest, options)
      require("gin.command.patch").open(gin, host, root, path, rev)
    end,
  },
}

---`words` with those g:gin_{name}_default_args lists in their place when there
---are none, after those g:gin_{name}_persistent_args lists.
---@param host gin.Host
---@param command string
---@param words string[]
---@return string[]
local function configured(host, command, words)
  local name = command:gsub("^Gin", ""):lower()
  local out = {}
  for _, list in ipairs({
    host.setting_list(name .. "_persistent_args") or {},
    #words > 0 and words or host.setting_list(name .. "_default_args") or {},
  }) do
    for _, word in ipairs(list) do
      out[#out + 1] = word
    end
  end
  return out
end

---Open the view of the Ex command `name` for its arguments as typed.
---@param gin gin.Api
---@param host gin.Host
---@param name string
---@param line string
---@param opts gin.ViewCommandOptions
function M.run(gin, host, name, line, opts)
  local command = M.COMMANDS[name]
  if not command then
    error("gin: unknown command: " .. tostring(name), 0)
  end
  local words = configured(host, name, args.split(line, require("gin.expand").expander(host)))
  if command.run then
    command.run(gin, host, words, opts)
    return
  end
  view.command(gin, host, command.view --[[@as string]], words, {
    bang = opts.bang,
    mods = opts.mods,
    options = command.options,
  })
end

---The view command the command line `cmdline` invokes, if any.
---@param cmdline string
---@return gin.ViewCommand?
function M.find(cmdline)
  for word in cmdline:gmatch("%S+") do
    for _, command in pairs(M.COMMANDS) do
      if #word >= command.shortest and command.name:sub(1, #word) == word then
        return command
      end
    end
  end
  return nil
end

return M
