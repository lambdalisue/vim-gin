-- Tells which commit each line of git log belongs to. A format of the user's
-- own is run with marks around it, taken away before anything is shown; the
-- formats git has built in take none, and are told by the line that heads
-- each commit.

local M = {}

-- What git takes for a color when it measures text, so that columns and
-- wrapping in the format stay where they were; nothing else prints it. The ID
-- has no such form, and goes to the end, where nothing is measured after it.
local START, START_FORMAT = "\27%[7777m", "%x1b[7777m"
local ID, ID_FORMAT = "\30(.-)\31", "%w()%x1e%H%x1f"

-- How each built-in format heads a commit, but for those that print
-- `commit {id}`.
local HEADS = { oneline = "oneline", reference = "oneline", email = "email", mboxrd = "email" }

local BUILTIN = {
  "oneline",
  "short",
  "medium",
  "full",
  "fuller",
  "reference",
  "email",
  "mboxrd",
  "raw",
}

---@param name string
---@return string?
local function builtin(name)
  for _, known in ipairs(BUILTIN) do
    if known == name then
      return known
    end
  end
  return nil
end

---The last format `argv` gives, as typed, and where.
---@param argv string[]
---@return string?
---@return integer?
local function given(argv)
  local format, at
  for i, word in ipairs(argv) do
    if word == "--" then
      break
    elseif word == "--oneline" then
      format, at = "oneline", i
    elseif word == "--pretty" then
      format, at = "medium", i
    else
      local value = word:match("^%-%-pretty=(.*)$") or word:match("^%-%-format=(.*)$")
      if value then
        format, at = value, i
      end
    end
  end
  return format, at
end

---@param format string
---@return boolean
local function own(format)
  return format:find("^t?format:") ~= nil or format:find("%", 1, true) ~= nil
end

---Whether the configuration may tell more of what `argv` prints.
---@param argv string[]
---@param default? string
---@return boolean
local function needs_config(argv, default)
  local format = given(argv) or default
  return not format or not (own(format) or builtin(format))
end

---@alias gin.MarkerKind "marked"|"commit"|"oneline"|"email"

---`argv` with the marks in its format, and how to tell the commits in what it
---prints. `config` holds format.pretty and the formats of the user (pretty.*),
---and `default` the format of a command that has one of its own, whatever is
---configured.
---@param argv string[]
---@param config table<string, string>
---@param default? string
---@return string[]
---@return gin.MarkerKind
function M.prepare(argv, config, default)
  local format, at = given(argv)
  format = format or default or config["format.pretty"] or "medium"
  local followed = {}
  while not own(format) and not builtin(format) and not followed[format] do
    followed[format] = true
    format = config["pretty." .. format:lower()] or format
  end
  if not own(format) then
    return argv, HEADS[format] or "commit"
  end
  local separated = format:match("^format:(.*)$")
  local body = separated or format:match("^tformat:(.*)$") or format
  local marked = ("--pretty=%s:%s%s%s"):format(
    separated and "format" or "tformat",
    START_FORMAT,
    body,
    ID_FORMAT
  )
  local out = at and {} or { marked }
  for i, word in ipairs(argv) do
    out[#out + 1] = i == at and marked or word
  end
  return out, "marked"
end

---What follows the graph on a line that starts a commit; nil for another.
---@param line string
---@return string?
local function after_node(line)
  local before, rest = line:match("^([|/\\_ ]*)[*<>o=+^-][-.| ]* (.*)$")
  -- The graph has no gap as wide as the margin of a message, which may hold
  -- a list.
  if not before or before:find("    ", 1, true) then
    return nil
  end
  return rest
end

---The commit ID in the line heading a commit; nil for another line.
---@param line string without colors
---@param kind gin.MarkerKind
---@param graph boolean
---@return string?
local function head(line, kind, graph)
  local rest = line
  if graph then
    local found = after_node(line)
    if not found then
      return nil
    end
    rest = found
  end
  if kind == "email" then
    return rest:match("^From (%x+) Mon Sep 17 00:00:00 2001$")
  elseif kind == "commit" then
    return rest:match("^commit [<>^+=-]? ?(%x%x%x%x+)%f[%X]")
  end
  return rest:match("^[<>^+=-]? ?(%x%x%x%x+)%f[%X]")
end

---`text` without the marks, and per line the ID of the commit it belongs to,
---as printed; false for a line before any.
---@param text string
---@param kind gin.MarkerKind
---@param graph? boolean whether git drew the graph before each line
---@return string
---@return (string|false)[]
---@return table<integer, true> starts the first line of each commit, as the reflog may name one twice in a row
function M.take(text, kind, graph)
  local lines, ids, starts = {}, {}, {}
  ---@type string|false
  local id = false
  local first = 1
  for raw, stop in text:gmatch("([^\n]*)(\n?)") do
    if raw == "" and stop == "" then
      break
    end
    local line = raw
    local lnum = #ids + 1
    if kind == "marked" then
      if line:find(START) then
        id, first = false, lnum
        starts[lnum] = true
        line = line:gsub(START, "")
      end
      local marked = line:match(ID)
      if marked then
        id = marked:gsub("\27%[[%d;]*m", "")
        for l = first, lnum do
          ids[l] = id
        end
        line = line:gsub(ID, "")
      end
    else
      local plain = line:gsub("\27%[[%d;]*[mK]", "")
      local found = head(plain, kind, graph or false)
      id, starts[lnum] = found or id, found and true
    end
    ids[lnum] = id
    lines[#lines + 1] = line .. stop
  end
  return table.concat(lines), ids, starts
end

-- What tells git that people will read what it prints, though through no
-- terminal: it names the branches and tags of commits only for them.
local FOR_PEOPLE = { GIT_PAGER_IN_USE = "1" }

---@param argv string[]
---@return boolean
local function draws_graph(argv)
  local graph = false
  for _, word in ipairs(argv) do
    if word == "--" then
      break
    elseif word == "--graph" then
      graph = true
    elseif word == "--no-graph" then
      graph = false
    end
  end
  return graph
end

---The full IDs of the abbreviated ones among `ids`, by those.
---@param gin gin.Api
---@param root string
---@param ids (string|false)[]
---@param done fun(full: table<string, string>)
local function resolve(gin, root, ids, done)
  local asked, short = {}, {}
  for _, id in ipairs(ids) do
    if id and #id < 40 and not asked[id] then
      asked[id] = true
      short[#short + 1] = id
    end
  end
  if #short == 0 then
    done({})
    return
  end
  gin.git(
    { "cat-file", "--batch-check=%(objectname) %(objecttype)" },
    { cwd = root, stdin = table.concat(short, "\n") .. "\n" },
    function(result)
      local full, i = {}, 0
      for line in result.stdout:gmatch("([^\n]*)\n") do
        i = i + 1
        full[short[i] or ""] = line:match("^(%x+) commit")
      end
      done(full)
    end
  )
end

---@param stdout string
---@return table<string, string>
local function parse_config(stdout)
  local config, last = {}, nil
  for line in stdout:gmatch("([^\n]*)\n") do
    local name, value = line:match("^(%S*pretty%S*) (.*)$")
    if name then
      config[name], last = value, name
    elseif last then
      config[last] = config[last] .. "\n" .. line
    end
  end
  return config
end

---The `fetch` of a view running the git words `command`, which print commits
---as git log does: the `entries` of the data tell the commit of each line.
---`default` is the format of a command that has one of its own.
---@param command string[]
---@param default? string
---@return fun(gin: gin.Api, parsed: gin.Bufname, opts: gin.GitOptions, on_exit: fun(result: gin.RunResult, data?: table))
function M.reader(command, default)
  return function(gin, parsed, opts, on_exit)
    local function read(config)
      local marked, kind = M.prepare(parsed.argv, config, default)
      local argv = {}
      for _, list in ipairs({ command, marked }) do
        for _, word in ipairs(list) do
          argv[#argv + 1] = word
        end
      end
      gin.git(argv, { cwd = opts.cwd, color = opts.color, env = FOR_PEOPLE }, function(result)
        if result.code ~= 0 then
          on_exit(result)
          return
        end
        local text, ids, starts = M.take(result.stdout, kind, draws_graph(parsed.argv))
        resolve(gin, parsed.root, ids, function(full)
          ---@type (string[]|false)[]
          local entries = {}
          ---@type string[]|false
          local entry = false
          for lnum, id in ipairs(ids) do
            local found = starts[lnum] and id and (#id >= 40 and id or full[id])
            -- What only looked like a commit is a line of the one before.
            entry = found and { found } or entry
            entries[lnum] = entry
          end
          on_exit({ code = 0, stdout = text, stderr = result.stderr }, { entries = entries })
        end)
      end)
    end
    if not needs_config(parsed.argv, default) then
      read({})
      return
    end
    -- Not with --null: Vim cannot tell a null from a newline.
    local query = { "config", "--get-regexp", "^(format[.]pretty|pretty[.].*)$" }
    gin.git(query, { cwd = opts.cwd }, function(result)
      read(result.code == 0 and parse_config(result.stdout) or {})
    end)
  end
end

return M
