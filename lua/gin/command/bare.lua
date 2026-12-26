local args = require("gin.args")
local bridge = require("gin.bridge")
local git = require("gin.git")

local M = {}

local OPTIONS = { wait = "flag", worktree = "value" }

local POST_DELAY = 100

---One debounced GinCommandPost per host, so commands that finish close
---together refresh listeners once.
local posters = setmetatable({}, { __mode = "k" })

---@param host gin.Host
local function post(host)
  local poster = posters[host]
  if not poster then
    poster = {}
    posters[host] = poster
  end
  if poster.timer then
    host.cancel(poster.timer)
  end
  poster.timer = host.defer(POST_DELAY, function()
    poster.timer = nil
    host.doautocmd("GinCommandPost")
  end)
end

---What `text`, meant for a terminal, leaves on its screen: a line git draws
---again and again, as it tells its progress, as it was drawn last, and no
---escape sequences.
---@param text string
---@return string
local function settled(text)
  local plain = text:gsub("\27%[[%d;?]*[%a]", ""):gsub("\r\n", "\n"):gsub("\r+\n", "\n")
  return (plain:gsub("[^\n]*\r([^\r\n]*)", "%1"))
end

---@param result gin.RunResult
---@return string
local function output(result)
  return (settled(result.stdout .. result.stderr):gsub("\n+$", ""))
end

---@class gin.CommandOptions
---@field cwd? string a directory in the worktree to run in; by default the current buffer's or directory's
---@field env? table<string, string> added to the environment git inherits
---@field wait? boolean return only after git has finished, or has asked for an editor, which it cannot finish without
---@field stdin? string written to git's standard input
---@field on_stderr? fun(line: string) called with each line of git's standard error as soon as git prints it
---@field edit? fun(path: string, text: string): string? given each file git wants edited and what it holds: what it is to hold, or nil to have the user edit it
---@field quiet? boolean echo nothing unless git fails, as for a command whose result shows elsewhere
---@field silent? boolean echo nothing at all, failures included, for a caller that tells them itself

---Run git with `argv` the way :Gin does: echo what it prints, then fire
---User GinCommandPost. What git asks for in the middle, an editor or a
---password, is asked in the running editor. `on_exit` receives the result
---after the echo, and whether the user gave up what git asked for.
---@param host gin.Host
---@param argv string[]
---@param opts gin.CommandOptions
---@param on_exit? fun(result: gin.RunResult, aborted: boolean)
function M.run(host, argv, opts, on_exit)
  local done = false
  local asked = bridge.start(host, argv, {
    cwd = opts.cwd,
    env = opts.env,
    stdin = opts.stdin,
    on_stderr = opts.on_stderr,
    edit = opts.edit,
  }, function(result, aborted)
    done = true
    local text = output(result)
    if text ~= "" and not opts.silent and not (opts.quiet and result.code == 0) then
      host.echo(text, result.code ~= 0 and not aborted and "ErrorMsg" or nil)
    end
    post(host)
    if on_exit then
      on_exit(result, aborted)
    end
  end)

  if opts.wait then
    repeat
      host.wait(git.WAIT_FOREVER, function()
        return done or asked() or bridge.has_ended(host)
      end)
    until done or asked() or not bridge.tell(host)
  end
end

---Run the arguments of `:Gin` as typed: split with shell-like quoting, then
---take the leading ++ options for vim-gin and the rest for git.
---@param host gin.Host
---@param line string
function M.command(host, line)
  local opts, rest = args.parse(args.split(line, require("gin.expand").expander(host)))
  args.validate(opts, OPTIONS)
  local dir = opts.worktree
  M.run(host, rest, { wait = opts.wait ~= nil, cwd = type(dir) == "string" and dir or nil })
end

---An Ex command whose arguments go to git after its own ++ options.
---@class gin.CompletedCommand
---@field name string
---@field shortest integer the length of its shortest abbreviation
---@field options table<string, "flag"|"value"> its ++ options; a "value" one takes `=value`

---@type gin.CompletedCommand
M.COMMAND = { name = "Gin", shortest = 3, options = OPTIONS }

---Offer the ++ options of `command` (`:Gin` by default) for the word under
---the cursor, while only ++ options come before it.
---@param cmdline string
---@param cursorpos integer
---@param command? gin.CompletedCommand
---@return string[]
function M.complete(cmdline, cursorpos, command)
  command = command or M.COMMAND
  local words = args.split_partial(cmdline:sub(1, cursorpos))
  local first
  for i, word in ipairs(words) do
    if #word >= command.shortest and command.name:sub(1, #word) == word then
      first = i + 1
      break
    end
  end
  if not first or not words[first] then
    return {}
  end
  for i = first, #words - 1 do
    if not words[i]:match("^%+%+") then
      return {}
    end
  end
  local prefix, names = words[#words], {}
  if not prefix:match("^%+") then
    return {}
  end
  for name, kind in pairs(command.options) do
    local option = "++" .. name .. (kind == "value" and "=" or "")
    if option:sub(1, #prefix) == prefix then
      names[#names + 1] = option
    end
  end
  table.sort(names)
  return names
end

return M
