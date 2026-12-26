-- The history, in the user's own format, or as a graph of one line for each
-- commit where there is none.

local block = require("gin.view.block")
local commits = require("gin.view.commits")
local glyph = require("gin.glyph")
local graph = require("gin.graph")
local marker = require("gin.marker")

-- What git draws no graph with.
local GRAPHLESS = {
  ["--reverse"] = true,
  ["--no-walk"] = true,
  ["--no-walk=sorted"] = true,
  ["--no-walk=unsorted"] = true,
  ["-g"] = true,
  ["--walk-reflogs"] = true,
  ["--show-linear-break"] = true,
  ["--children"] = true,
}

-- What --oneline prints more with, that no format of the user's own tells.
local TOLD_BY_GIT = {
  ["--source"] = true,
  ["--notes"] = true,
  ["--show-notes"] = true,
  ["--show-signature"] = true,
  ["--no-abbrev-commit"] = true,
  ["-z"] = true,
  ["-m"] = true,
  ["--diff-merges=on"] = true,
  ["--diff-merges=m"] = true,
  ["--diff-merges=separate"] = true,
}

local NO = { ["false"] = true, no = true, off = true, [""] = true }

---Whether git takes `value` for false.
---@param value string
---@return boolean
local function is_no(value)
  return NO[value:lower()] ~= nil or value:find("^0+$") ~= nil
end

-- What --oneline prints, after what the graph is drawn from: the mark of the
-- commit, and its parents.
local MARKS = "%x1d%m%P%x1d"
local MARK, REST = "^\29(.)([%x ]*)\29", "%C(auto)%h%C(auto)"

---What the options in `argv` say of the graph.
---@param argv string[]
---@return { graph?: boolean, graphless: boolean, by_git: boolean, decorate?: boolean, sides: boolean, marks: boolean }
local function read(argv)
  local said = { graphless = false, by_git = false, sides = false, marks = false }
  for _, word in ipairs(argv) do
    if word == "--" then
      break
    elseif word == "--graph" or word == "--no-graph" then
      said.graph = word == "--graph"
    elseif word == "--no-decorate" then
      said.decorate = false
    elseif word == "--decorate" or word:find("^%-%-decorate=") then
      said.decorate = word == "--decorate" or not is_no(word:sub(#"--decorate=" + 1))
    elseif word == "--left-right" then
      said.sides, said.marks = true, true
    elseif word == "--boundary" or word:find("^%-%-cherry") then
      said.marks = true
    elseif
      TOLD_BY_GIT[word]
      or word:find("^%-%-notes=")
      or word:find("^%-%-show%-notes=")
      or word:find("^%-%-line%-prefix")
    then
      said.by_git = true
    elseif GRAPHLESS[word] or word:find("^%-%-show%-linear%-break=") then
      said.graphless = true
    end
  end
  return said
end

---@param first string[]
---@param argv string[]
---@return string[]
local function before(first, argv)
  local out = {}
  for _, list in ipairs({ first, argv }) do
    for _, word in ipairs(list) do
      out[#out + 1] = word
    end
  end
  return out
end

---`argv` without the graph of git, and with `format` in place of the one at
---`at`.
---@param argv string[]
---@param at? integer
---@param format string
---@return string[]
local function without_graph(argv, at, format)
  local out, options = {}, true
  for i, word in ipairs(argv) do
    options = options and word ~= "--"
    if i == at then
      out[#out + 1] = format
    elseif not (options and word == "--graph") then
      out[#out + 1] = word
    end
  end
  return before(at and {} or { format }, out)
end

---Draw the graph before the lines of `text`.
---@param text string
---@param ids (string|false)[]
---@param starts table<integer, true>
---@param opts gin.GraphOptions
---@param said { sides: boolean, marks: boolean }
---@return string
local function drawn(text, ids, starts, opts, said)
  local history, lines, of = {}, {}, {}
  for line in text:gmatch("[^\n]*\n?") do
    if line == "" then
      break
    end
    local lnum = #lines + 1
    local mark, parents = line:match(MARK)
    local told = history[#history]
    if starts[lnum] and mark and not (told and told.id == ids[lnum]) then
      local commit = { id = ids[lnum], parents = {} }
      for id in parents:gmatch("%x+") do
        commit.parents[#commit.parents + 1] = id
      end
      if said.marks and (said.sides or not mark:find("[<>]")) then
        commit.mark = mark .. (" "):rep(opts.width - 1)
      end
      history[#history + 1] = commit
    end
    lines[lnum], of[lnum] = line:gsub(MARK, "", mark and 1 or 0), #history
  end
  local rows, last = graph.draw(history, opts), 0
  for lnum, line in ipairs(lines) do
    local row = rows[of[lnum]]
    if row then
      lines[lnum] = (of[lnum] == last and row.rest or row.head) .. line
    end
    last = of[lnum]
  end
  return table.concat(lines)
end

---How git is to print the log of `argv`, and how to draw the graph of it.
---Only a format of the user's own is left with the graph of git, as it may be
---laid out around it.
---@param host gin.Host
---@param color boolean
---@return fun(argv: string[], format?: string, at?: integer, config: table<string, string>): string[], gin.MarkerDraw?
local function shape(host, color)
  return function(argv, format, at, config)
    local said = read(argv)
    if format and format ~= "oneline" then
      return argv
    elseif said.graphless or said.graph == false or (format and not said.graph) then
      return format and argv or before({ "--oneline" }, argv)
    end
    local glyphs = not said.by_git and glyph.graph(host)
    if not glyphs then
      return format and argv or before({ "--graph", "--oneline" }, argv)
    end
    local decorate = said.decorate
    if decorate == nil then
      local configured = config["log.decorate"]
      decorate = not (configured and is_no(configured))
    end
    local own = "--pretty=tformat:" .. MARKS .. REST .. (decorate and "%d" or "") .. " %s"
    local asked = before({ "--topo-order", "--parents" }, without_graph(argv, at, own))
    local opts = {
      commit = glyphs.commit,
      merge = glyphs.merge,
      color = color,
      width = host.width("│"),
    }
    return asked,
      function(text, ids, starts)
        return drawn(text, ids, starts, opts, said)
      end
  end
end

local actions = {}
commits.add(actions)

---@type gin.View
return {
  title = { "log" },
  filetype = "gin-log",
  fetch = function(gin, parsed, opts, on_exit, host)
    marker.reader({ "log" }, nil, shape(host, opts.color ~= false))(gin, parsed, opts, on_exit)
  end,
  decorate = function(meta)
    meta.entries = meta.data.entries or {}
  end,
  commits = true,
  entries_span_lines = true,
  blocks = block.entries,
  detail = require("gin.view.commit_detail").detail,
  actions = actions,
  primary = "show",
  secondary = "diff",
  yank = "yank:commit",
}
