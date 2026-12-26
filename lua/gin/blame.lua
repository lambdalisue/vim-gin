-- Reads what git blame prints, for people and for programs.

local quoted = require("gin.quoted")

local M = {}

---@class gin.BlameLine
---@field id? string the commit that wrote the line; nil while it is not committed
---@field original integer the number of the line in that commit
---@field path string the path of the file in that commit
---@field previous? string the commit before it, where the file was there already
---@field previous_path? string
---@field content string

---What `git blame --porcelain` tells of each line. It tells what is of the
---commit only on the first line of each.
---@param stdout string
---@return gin.BlameLine[]
function M.parse(stdout)
  ---@type table<string, { path?: string, previous?: string, previous_path?: string }>
  local commits = {}
  local lines = {}
  local id, original
  for line in stdout:gmatch("([^\n]*)\n") do
    if line:sub(1, 1) == "\t" then
      local commit = commits[id]
      lines[#lines + 1] = {
        id = id:find("[^0]") and id or nil,
        original = original,
        path = commit.path,
        previous = commit.previous,
        previous_path = commit.previous_path,
        content = line:sub(2),
      }
    else
      local head, number = line:match("^(%x+) (%d+) %d+")
      local previous, previous_path = line:match("^previous (%x+) (.+)$")
      if head and #head >= 40 then
        id, original = head, tonumber(number)
        commits[id] = commits[id] or {}
      elseif previous then
        commits[id].previous, commits[id].previous_path = previous, (quoted.take(previous_path))
      elseif line:find("^filename ") then
        commits[id].path = (quoted.take(line:sub(10)))
      end
    end
  end
  return lines
end

-- The color of the commit and of the rest before a line, where git gives
-- none, to tell them from the file.
local ID_STYLE, REST_STYLE = { fg = 3 }, { fg = 8 }

---The first `width` bytes of `line` as chunks, each with the style `spans`
---give it.
---@param line string
---@param width integer
---@param spans gin.AnsiSpan[]
---@return { text: string, style?: gin.AnsiStyle }[]
local function chunks(line, width, spans)
  if not spans[1] then
    local id, rest = line:sub(1, width):match("^(%^?%x+)(.*)$")
    return { { text = id or "", style = ID_STYLE }, { text = rest or "", style = REST_STYLE } }
  end
  local out, col = {}, 1
  for _, span in ipairs(spans) do
    if span.col > width then
      break
    end
    if span.col > col then
      out[#out + 1] = { text = line:sub(col, span.col - 1) }
    end
    local stop = math.min(span.end_col, width + 1)
    out[#out + 1] = { text = line:sub(span.col, stop - 1), style = span.style }
    col = stop
  end
  if col <= width then
    out[#out + 1] = { text = line:sub(col, width) }
  end
  return out
end

---Split the lines `git blame` shows into the file and what is told before
---each of its lines; nil when they are not the lines `parsed` tells of.
---@param shown string[]
---@param spans gin.AnsiSpan[]
---@param parsed gin.BlameLine[]
---@return string[]?
---@return { text: string, style?: gin.AnsiStyle }[][]?
function M.split(shown, spans, parsed)
  if #shown ~= #parsed then
    return nil
  end
  local by_line = {}
  for _, span in ipairs(spans) do
    by_line[span.line] = by_line[span.line] or {}
    table.insert(by_line[span.line], span)
  end
  local texts, annotations = {}, {}
  for lnum, line in ipairs(shown) do
    local content = parsed[lnum].content
    local cut = #line - #content
    if cut < 0 or line:sub(cut + 1) ~= content then
      return nil
    end
    texts[lnum] = (content:gsub("\r$", ""))
    local width = #(line:sub(1, cut):gsub("%s+$", ""))
    annotations[lnum] = chunks(line, width, by_line[lnum] or {})
  end
  return texts, annotations
end

---The line of the old side that became line `number` of the new side of
---`changed`, a diff of one file without context, or the one in its place.
---@param changed string
---@param number integer
---@return integer
function M.origin(changed, number)
  local moved = 0
  for line in (changed .. "\n"):gmatch("([^\n]*)\n") do
    local old, removed, new, added = line:match("^@@ %-(%d+),?(%d*) %+(%d+),?(%d*) @@")
    if old then
      local a, b = tonumber(old), tonumber(removed) or 1
      local c, d = tonumber(new), tonumber(added) or 1
      if d > 0 and number < c or d == 0 and number <= c then
        break
      elseif number < c + d then
        return math.max(a + math.min(number - c, math.max(b - 1, 0)), 1)
      end
      moved = moved + b - d
    end
  end
  return number + moved
end

return M
