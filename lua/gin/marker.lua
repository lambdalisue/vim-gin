-- Tells which commit each line of git log belongs to. A format of the user's
-- own is run with marks around it, taken away before anything is shown; the
-- formats git has built in take none, and are told by the line that heads
-- each commit.

local M = {}

-- What git takes for a color when it measures text, so that columns and
-- wrapping in the format stay where they were; nothing else prints it. The ID
-- has no such form: it follows the start, or where something is measured goes
-- to the end, with nothing measured after it.
local START, START_FORMAT = "\27%[7777m", "%x1b[7777m"
local ID_FORMAT = "%x1e%H%x1f"
local FIRST_ID, LAST_ID = START .. "\30(%x+)\31", "\30([^\30\31]*)\31([\27%[%dm]*)$"

-- What git is told to print before the lines of a diff, in place of a space,
-- + and -, so that none of them is taken for a commit.
local INDICATORS = { ["\1"] = " ", ["\2"] = "+", ["\3"] = "-" }
local INDICATE = {
  "--output-indicator-context=\1",
  "--output-indicator-new=\2",
  "--output-indicator-old=\3",
}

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

---The built-in format git takes the beginning `name` of one for: the shortest.
---@param name string
---@return string?
local function abbreviated(name)
  local found
  for _, known in ipairs(BUILTIN) do
    if known:sub(1, #name) == name and (not found or #known < #found) then
      found = known
    end
  end
  return found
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
    return argv, HEADS[abbreviated(format) or format] or "commit"
  end
  local separated = format:match("^format:(.*)$")
  local body = separated or format:match("^tformat:(.*)$") or format
  local measured = body:find("%%[<>w]") ~= nil
  local marked = ("--pretty=%s:%s%s%s"):format(
    separated and "format" or "tformat",
    START_FORMAT,
    measured and "" or ID_FORMAT,
    body
  ) .. (measured and "%w()" .. ID_FORMAT or "")
  local out = at and {} or { marked }
  local options = true
  for i, word in ipairs(argv) do
    options = options and word ~= "--"
    -- git prints a signature before the format, where nothing tells whose.
    if not (options and word == "--show-signature") then
      out[#out + 1] = i == at and marked or word
    end
  end
  return out, "marked"
end

---What follows the graph on a line that starts a commit; nil for another.
---@param line string
---@param marks? boolean
---@return string?
local function after_node(line, marks)
  local node = marks and "[*<>o=+^-]" or "%*"
  local before, rest = line:match("^([|/\\_ ]*)" .. node .. "[-.| ]* (.*)$")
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
---@param marks? boolean
---@return string?
local function head(line, kind, graph, marks)
  local rest = line
  if graph then
    local found = after_node(line, marks)
    if not found then
      return nil
    end
    rest = found
  end
  if kind == "email" then
    return rest:match("^From (%x+) Mon Sep 17 00:00:00 2001$")
  end
  local mark = marks and not graph and "[<>^+=-]? ?" or ""
  return rest:match((kind == "commit" and "^commit " or "^") .. mark .. "(%x%x%x%x+)%f[%X]")
end

---`text` without the marks, and per line the ID of the commit it belongs to,
---as printed; false for a line before any.
---@param text string
---@param kind gin.MarkerKind
---@param graph? boolean whether git drew the graph before each line
---@param marks? boolean whether git may tell the side of a commit by a mark
---@return string
---@return (string|false)[]
---@return table<integer, true> starts the first line of each commit, as the reflog may name one twice in a row
function M.take(text, kind, graph, marks)
  local lines, ids, starts = {}, {}, {}
  ---@type string|false
  local id = false
  local first, open = 1, false
  for raw, stop in text:gmatch("([^\n]*)(\n?)") do
    if raw == "" and stop == "" then
      break
    end
    local line = raw
    local lnum = #ids + 1
    if kind == "marked" then
      if line:find(START) then
        starts[lnum] = true
        id = line:match(FIRST_ID) or false
        first, open = lnum, not id
        line = line:gsub(id and FIRST_ID or START, "", 1)
      end
      local marked, colors = line:match(LAST_ID)
      marked = marked and marked:gsub("\27%[[%d;]*m", "")
      if open and marked and marked:find("^%x+$") then
        id, open = marked, false
        for l = first, lnum do
          ids[l] = id
        end
        line = line:gsub(LAST_ID, function()
          return colors
        end)
      end
    else
      local plain = line:gsub("\27%[[%d;]*[mK]", "")
      local indicated = plain:find("^[|/\\_ ]*[\1\2\3]") ~= nil
      if indicated then
        line = line:gsub("[\1\2\3]", INDICATORS, 1)
      end
      local found = not indicated and head(plain, kind, graph or false, marks) or nil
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
local function marks_sides(argv)
  for _, word in ipairs(argv) do
    if word == "--" then
      break
    elseif word == "--left-right" or word == "--boundary" or word:find("^%-%-cherry") then
      return true
    end
  end
  return false
end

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

---@alias gin.MarkerDraw fun(text: string, ids: (string|false)[], starts: table<integer, true>): string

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
    if not name then
      name, value = line:match("^(log%.decorate) (.*)$")
    end
    -- A name without a value is true.
    if line == "log.decorate" then
      name, value = line, "true"
    end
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
---`default` is the format of a command that has one of its own. `shape` may
---put other arguments in place of those given, the format they or the user's
---configuration name told, and draw on what git printed for them.
---@param command string[]
---@param default? string
---@param shape? fun(argv: string[], format?: string, at?: integer, config: table<string, string>): string[], gin.MarkerDraw?
---@return fun(gin: gin.Api, parsed: gin.Bufname, opts: gin.GitOptions, on_exit: fun(result: gin.RunResult, data?: table))
function M.reader(command, default, shape)
  return function(gin, parsed, opts, on_exit)
    local function read(config)
      local asked, draw = parsed.argv, nil
      if shape then
        local format, at = given(asked)
        asked, draw = shape(asked, format or config["format.pretty"], at, config)
      end
      local marked, kind = M.prepare(asked, config, default)
      local argv = {}
      local flags = kind == "marked" and { "-c", "log.showSignature=false" } or {}
      for _, list in ipairs({ flags, command, kind == "marked" and {} or INDICATE, marked }) do
        for _, word in ipairs(list) do
          argv[#argv + 1] = word
        end
      end
      gin.git(argv, { cwd = opts.cwd, color = opts.color, env = FOR_PEOPLE }, function(result)
        -- With --check or --exit-code, git tells by the code what it found.
        if result.code ~= 0 and result.stdout == "" then
          on_exit(result)
          return
        end
        local text, ids, starts =
          M.take(result.stdout, kind, draws_graph(asked), marks_sides(asked))
        text = draw and draw(text, ids, starts) or text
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
          on_exit(
            { code = result.code, stdout = text, stderr = result.stderr },
            { entries = entries }
          )
        end)
      end)
    end
    if not shape and not needs_config(parsed.argv, default) then
      read({})
      return
    end
    -- Not with --null: Vim cannot tell a null from a newline.
    local query = { "config", "--get-regexp", "^(format[.]pretty|pretty[.].*|log[.]decorate)$" }
    gin.git(query, { cwd = opts.cwd }, function(result)
      read(result.code == 0 and parse_config(result.stdout) or {})
    end)
  end
end

return M
