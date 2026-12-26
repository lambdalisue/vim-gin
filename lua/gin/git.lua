local worktree = require("gin.worktree")

local M = {}

-- Effectively forever: the caller asked to block until git finishes.
M.WAIT_FOREVER = 2 ^ 31 - 1

-- What git may not do unless `env` says otherwise: ask in a terminal it
-- shares with the editor, where nobody could tell the question from the
-- screen or answer it.
local UNATTENDED = {
  GIT_EDITOR = "false",
  GIT_SEQUENCE_EDITOR = "false",
  GIT_TERMINAL_PROMPT = "0",
}

-- The settings of single commands come before color.ui.
local COLORLESS =
  { "-c", "color.diff=false", "-c", "color.status=false", "-c", "color.branch=false" }

---@class gin.GitOptions
---@field cwd? string a directory in the worktree to run in; by default the current buffer's or directory's
---@field env? table<string, string> added to the environment git inherits
---@field color? boolean ask git for ANSI colors instead of plain text
---@field stdin? string written to git's standard input, as `git commit -F -` reads it
---@field on_stderr? fun(line: string) called with each line of git's standard error as soon as git prints it

---The directory `path` stands for: itself when it is a directory (such as a
---directory buffer), else the one it is in. Relative paths are taken from
---the current directory.
---@param host gin.Host
---@param path string
---@return string
local function directory_of(host, path)
  local absolute = worktree.absolute(path, host.cwd(), host.realpath)
  return host.is_dir(absolute) and absolute or worktree.dirname(absolute)
end

---The directories a worktree is looked for from, nearest first.
---@param host gin.Host
---@return string[]
local function candidates(host)
  local dirs = {}
  local bufname = host.bufname()
  -- A vim-gin buffer is no file; its name records the worktree it shows.
  local shown = bufname:find("^gin://") and require("gin.bufname").parse(bufname)
  if shown then
    dirs[#dirs + 1] = shown.root
  elseif bufname ~= "" then
    dirs[#dirs + 1] = directory_of(host, host.realpath(bufname))
    dirs[#dirs + 1] = directory_of(host, bufname)
  end
  dirs[#dirs + 1] = host.cwd()
  return dirs
end

---Return the root of the worktree that holds `path`, or of the current
---buffer or directory when `path` is nil.
---@param host gin.Host
---@param path? string
---@return string?
function M.root(host, path)
  if path == nil then
    return worktree.find(candidates(host), host)
  end
  return worktree.find({ directory_of(host, path) }, host)
end

---Return the directory git should run in: the worktree root, or the given or
---current directory when it is in no worktree.
---@param host gin.Host
---@param cwd? string
---@return string
function M.cwd(host, cwd)
  if cwd then
    local given = cwd:sub(1, 1) == "/" and cwd or host.cwd() .. "/" .. cwd
    -- Not normalized: a directory that does not exist must make git fail,
    -- not turn into an existing parent through a `..`.
    if not host.is_dir(given) then
      return given
    end
    return M.root(host, cwd) or given
  end
  return M.root(host) or host.cwd()
end

---Start git with `argv` after the global flags `flags`.
---@param host gin.Host
---@param flags string[]
---@param argv string[]
---@param opts gin.GitOptions
---@param on_exit fun(result: gin.RunResult)
function M.start(host, flags, argv, opts, on_exit)
  local cmd = { "git", "--no-pager", "-c", "color.ui=" .. (opts.color and "always" or "false") }
  for _, list in ipairs({ opts.color and {} or COLORLESS, flags, argv }) do
    for _, a in ipairs(list) do
      cmd[#cmd + 1] = a
    end
  end
  local env = {}
  for _, vars in ipairs({ UNATTENDED, opts.env or {} }) do
    for name, value in pairs(vars) do
      env[name] = value
    end
  end
  host.run(cmd, {
    cwd = M.cwd(host, opts.cwd),
    env = env,
    stdin = opts.stdin,
    on_stderr = opts.on_stderr,
  }, on_exit)
end

---Run git with `argv` to read what it prints, without echoing or firing
---events. With `on_exit` it returns at once and calls it with the result;
---without, it waits and returns the result.
---@param host gin.Host
---@param argv string[]
---@param opts gin.GitOptions
---@param on_exit? fun(result: gin.RunResult)
---@return gin.RunResult?
function M.run(host, argv, opts, on_exit)
  local result
  -- Without the flag, reading may write: git status refreshes the index, and
  -- holds its lock while another git may want it.
  -- Paths outside ASCII are printed as they are, to be read by people and
  -- handed back to git alike.
  local flags = { "--no-optional-locks", "-c", "core.quotePath=false" }
  -- Printed before what a format asks for, a signature would be read as it.
  if not opts.color and not (opts.env and opts.env.GIT_PAGER_IN_USE) then
    flags[#flags + 1], flags[#flags + 2] = "-c", "log.showSignature=false"
  end
  M.start(host, flags, argv, opts, function(r)
    result = r
    if on_exit then
      on_exit(r)
    end
  end)
  if on_exit then
    return nil
  end
  host.wait(M.WAIT_FOREVER, function()
    return result ~= nil
  end)
  return result
end

return M
