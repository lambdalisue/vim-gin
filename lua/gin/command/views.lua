-- The Ex commands that open views, such as :GinStatus. Each takes the ++
-- options of vim-gin, then the arguments of its git command.

local args = require("gin.args")
local view = require("gin.view")

local M = {}

---@class gin.ViewCommand: gin.CompletedCommand
---@field view? string the view its arguments are for, unless it has a `run`
---@field run? fun(gin: gin.Api, host: gin.Host, words: string[], opts: { bang?: boolean, mods?: string })

---The options of a view that reads what git prints: a processor would leave
---the view nothing to act on.
local OPTIONS = { opener = "value", monochrome = "flag", filetype = "value" }

---`path`, typed relative to the root or to the current directory or in full,
---relative to the root.
---@param host gin.Host
---@param root string
---@param path string
---@return string
local function within(host, root, path)
  local worktree = require("gin.worktree")
  if path:sub(1, 1) ~= "/" then
    if host.is_file(root .. "/" .. path) then
      return path
    end
    local here = worktree.absolute(path, host.cwd(), host.realpath)
    if not host.is_file(here) then
      return path
    end
    path = here
  end
  for _, candidate in ipairs({ path, host.realpath(path) }) do
    if candidate:sub(1, #root + 1) == root .. "/" then
      return candidate:sub(#root + 2)
    end
  end
  error(("gin: %s is not in the worktree at %s"):format(path, root), 0)
end

---The commit and the file the arguments `[{commit}] [{path}]` name, the file
---of the current buffer by default. A word alone is a file when there is one
---of that name, and a commit when git knows it as one.
---@param gin gin.Api
---@param host gin.Host
---@param words string[]
---@return string root
---@return string path
---@return string? rev
local function file_arguments(gin, host, words)
  local root = gin.root()
  if not root then
    error("gin: not in a Git repository", 0)
  end
  local rev, path
  if words[1] == "--" then
    path = words[2]
  elseif words[2] == "--" then
    rev, path = words[1], words[3]
  elseif words[2] then
    rev, path = words[1], words[2]
  elseif words[1] then
    local word = words[1]
    local found = host.is_file(root .. "/" .. word)
      or host.is_file(require("gin.worktree").absolute(word, host.cwd(), host.realpath))
    local query = { "rev-parse", "--verify", "--quiet", word .. "^{commit}" }
    if not found and gin.git(query, { cwd = root }).code == 0 then
      rev = word
    else
      path = word
    end
  end
  return root, path and within(host, root, path) or require("gin.expand").path(host), rev
end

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
  GinStatus = { name = "GinStatus", shortest = 5, view = "status", options = OPTIONS },
  GinDiff = { name = "GinDiff", shortest = 4, view = "diff", options = view.OPTIONS },
  GinLog = { name = "GinLog", shortest = 4, view = "log", options = OPTIONS },
  GinShow = { name = "GinShow", shortest = 5, view = "show", options = OPTIONS },
  GinReflog = { name = "GinReflog", shortest = 4, view = "reflog", options = OPTIONS },
  GinBlame = {
    name = "GinBlame",
    shortest = 5,
    options = OPTIONS,
    run = function(gin, host, words, opts)
      local options, rest = args.parse(words)
      args.validate(options, OPTIONS)
      local flags, files = blame_arguments(rest)
      local root, path, rev = file_arguments(gin, host, files)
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
      view.open(gin, host, "blame", argv, {
        cwd = root,
        opener = type(opener) == "string" and opener or nil,
        filetype = type(filetype) == "string" and filetype or nil,
        monochrome = options.monochrome ~= nil,
        mods = opts.mods,
        reload = opts.bang,
        line = line,
      })
    end,
  },
  GinEdit = {
    name = "GinEdit",
    shortest = 4,
    options = { opener = "value" },
    run = function(gin, host, words, opts)
      local options, rest = args.parse(words)
      args.validate(options, { opener = "value" })
      local root, path, rev = file_arguments(gin, host, rest)
      local opener = options.opener
      view.open(gin, host, rev and "file" or "edit", rev and { rev, path } or { path }, {
        cwd = root,
        opener = type(opener) == "string" and opener or nil,
        mods = opts.mods,
        reload = opts.bang,
      })
    end,
  },
  GinPatch = {
    name = "GinPatch",
    shortest = 4,
    options = {},
    run = function(gin, host, words)
      local options, rest = args.parse(words)
      args.validate(options, {})
      local root, path, rev = file_arguments(gin, host, rest)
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
---@param opts { bang?: boolean, mods?: string }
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
