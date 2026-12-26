-- Tells which branch or tag each line of git branch and git tag stands for.
-- The lines are the user's own to format, so the refs are asked for apart,
-- with the same arguments, which list them in the same order.

local quoted = require("gin.quoted")

local M = {}

---What an entry of a branch or a tag holds: the ID of its commit, false when
---it names none, its full name, or HEAD for the line of a detached one, the
---name git takes for it alone, and the ref it only stands for, as
---origin/HEAD does.
---@alias gin.RefEntry { [1]: string|false, [2]: string, [3]: string, [4]?: string }

local FORMAT = table.concat({
  "%(if)%(*objecttype)%(then)%(*objecttype)%(else)%(objecttype)%(end)",
  "%(if)%(*objectname)%(then)%(*objectname)%(else)%(objectname)%(end)",
  "%(refname)",
  "%(refname:short)",
  "%(symref)",
}, "%1f")

---The entry of each ref in what git printed with FORMAT.
---@param stdout string
---@return { entry: gin.RefEntry, shown: string[] }[]
function M.parse(stdout)
  local refs = {}
  for line in stdout:gmatch("([^\n]*)\n") do
    local kind, id, name, short, symref = line:match("^(.-)\031(.-)\031(.-)\031(.-)\031(.*)$")
    if kind then
      local detached = name:sub(1, 1) == "("
      refs[#refs + 1] = {
        entry = {
          kind == "commit" and id,
          detached and "HEAD" or name,
          detached and "HEAD" or short,
          symref ~= "" and symref or nil,
        },
        -- With --all, git leaves remotes/ before the remote ones.
        shown = {
          (name:gsub("^refs/heads/", ""):gsub("^refs/tags/", "")),
          (name:gsub("^refs/remotes/", "")),
          (name:gsub("^refs/", "")),
        },
      }
    end
  end
  return refs
end

---Whether `line` starts with the name of `ref`, after the column of marks
---git branch has.
---@param line string without colors
---@param ref { shown: string[] }
---@return boolean
local function names(line, ref)
  local text = line:gsub("^[*+ ] ", "")
  for _, name in ipairs(ref.shown) do
    if text:sub(1, #name) == name and text:sub(#name + 1, #name + 1):find("^%s?$") then
      return true
    end
  end
  return false
end

---The entry of each of `lines`, those of a message under a tag belonging to
---the tag; nil when they do not tell of the same `refs`, as when one was made
---between the two readings. In a format of the user's own (`formatted`),
---whose lines may name nothing, only the numbers are compared.
---@param lines string[] without colors
---@param refs { entry: gin.RefEntry, shown: string[] }[]
---@param formatted? boolean
---@return (gin.RefEntry|false)[]?
function M.pair(lines, refs, formatted)
  if formatted and #lines ~= #refs then
    return nil
  end
  local entries, i = {}, 0
  for lnum, line in ipairs(lines) do
    if refs[i + 1] and (formatted or names(line, refs[i + 1])) then
      i = i + 1
    end
    entries[lnum] = refs[i] and refs[i].entry or false
  end
  return i == #refs and entries or nil
end

---@param argv string[]
---@return boolean
local function formatted(argv)
  for _, word in ipairs(argv) do
    if word == "--" then
      return false
    elseif word == "--format" or word:find("^%-%-format=") then
      return true
    end
  end
  return false
end

---The words of `lists`, then `argv` with `option` as the last of its options.
---@param command string[]
---@param argv string[]
---@param option string
---@return string[]
local function with(command, argv, option)
  local out, added = {}, false
  for _, word in ipairs(command) do
    out[#out + 1] = word
  end
  for _, word in ipairs(argv) do
    if word == "--" and not added then
      out[#out + 1], added = option, true
    end
    out[#out + 1] = word
  end
  if not added then
    out[#out + 1] = option
  end
  return out
end

---@param text string
---@return string[]
local function plain_lines(text)
  local lines = {}
  for line in text:gsub("\27%[[%d;]*[mK]", ""):gmatch("([^\n]*)\n") do
    lines[#lines + 1] = line
  end
  return lines
end

---The `fetch` of a view running the git words `command`, which list refs: the
---`entries` of the data tell the ref of each line, false throughout when the
---two readings never agree.
---@param command string[]
---@return fun(gin: gin.Api, parsed: gin.Bufname, opts: gin.GitOptions, on_exit: fun(result: gin.RunResult, data?: table))
function M.reader(command)
  return function(gin, parsed, opts, on_exit)
    local own = formatted(parsed.argv)
    local function read(again)
      local shown, listed
      local function settle()
        if not shown or not listed then
          return
        end
        if shown.code ~= 0 then
          on_exit(shown)
          return
        end
        local lines = plain_lines(shown.stdout)
        local entries = listed.code == 0 and M.pair(lines, M.parse(listed.stdout), own)
        if not entries and again then
          read(false)
          return
        end
        on_exit(shown, { entries = entries or nil })
      end
      gin.git(
        with(command, parsed.argv, "--no-column"),
        { cwd = opts.cwd, color = opts.color },
        function(result)
          shown = result
          settle()
        end
      )
      gin.git(
        with(command, parsed.argv, "--format=" .. FORMAT),
        { cwd = opts.cwd },
        function(result)
          listed = result
          settle()
        end
      )
    end
    read(true)
  end
end

---A worktree of the repository, as git worktree list tells it.
---@class gin.ListedWorktree
---@field path string
---@field id? string the commit it is at
---@field branch? string the full name of its branch
---@field bare? boolean
---@field locked? string why it is locked, "" when no reason was given
---@field prunable? string why it may be pruned

---What `git worktree list --porcelain` printed.
---@param stdout string
---@return gin.ListedWorktree[]
function M.worktrees(stdout)
  local found = {}
  for line in stdout:gmatch("([^\n]*)\n") do
    local name, value = line:match("^(%S+) ?(.*)$")
    local last = found[#found]
    if name == "worktree" then
      found[#found + 1] = { path = value }
    elseif last and name == "HEAD" then
      last.id = value:find("[^0]") and value or nil
    elseif last and name == "branch" then
      last.branch = value
    elseif last and name == "bare" then
      last.bare = true
    elseif last and (name == "locked" or name == "prunable") then
      last[name] = quoted.take(value)
    end
  end
  return found
end

return M
