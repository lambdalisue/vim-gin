-- Reads what git blame prints, for people and for programs.

local ansi = require("gin.ansi")
local fit = require("gin.view.detail_text").fit
local quoted = require("gin.quoted")
local without_bom = require("gin.text").without_bom

local M = {}

---@class gin.BlameLine
---@field id? string the commit that wrote the line; nil while it is not committed
---@field original integer the number of the line in that commit
---@field number integer the number of the line in the file, of which a part may be shown
---@field path string the path of the file in that commit
---@field previous? string the commit before it, where the file was there already
---@field previous_path? string
---@field content string
---@field author? string
---@field time? integer when it was written, in seconds since the epoch
---@field summary? string
---@field boundary? boolean whether git looked no further back than its commit

---What `git blame --porcelain` tells of each line. It tells what is of the
---commit only on the first line of each.
---@param stdout string
---@return gin.BlameLine[]
function M.parse(stdout)
  ---@type table<string, { path?: string, previous?: string, previous_path?: string, author?: string, time?: integer, summary?: string, boundary?: boolean }>
  local commits = {}
  local lines = {}
  local id, original, number
  for line in stdout:gmatch("([^\n]*)\n") do
    if line:sub(1, 1) == "\t" then
      local commit = commits[id]
      lines[#lines + 1] = {
        id = id:find("[^0]") and id or nil,
        original = original,
        number = number,
        path = commit.path,
        previous = commit.previous,
        previous_path = commit.previous_path,
        content = line:sub(2),
        author = commit.author,
        time = commit.time,
        summary = commit.summary,
        boundary = commit.boundary,
      }
    else
      local head, there, here = line:match("^(%x+) (%d+) (%d+)")
      local previous, previous_path = line:match("^previous (%x+) (.+)$")
      if head and #head >= 40 then
        id, original, number = head, tonumber(there), tonumber(here)
        commits[id] = commits[id] or {}
      elseif previous then
        commits[id].previous, commits[id].previous_path = previous, (quoted.take(previous_path))
      elseif line:find("^filename ") then
        commits[id].path = (quoted.take(line:sub(10)))
      elseif line == "boundary" then
        commits[id].boundary = true
      else
        local name, value = line:match("^(%S+) (.*)$")
        if name == "author" or name == "summary" then
          commits[id][name] = value
        elseif name == "author-time" then
          commits[id].time = tonumber(value)
        end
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
    local told = line:sub(1, width)
    -- Blank for a commit at the boundary, where git is told to.
    local id = told:match("^[%^?*]*%x+") or ""
    return { { text = id, style = ID_STYLE }, { text = told:sub(#id + 1), style = REST_STYLE } }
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

---The IDs of the commits at which git looked no further back, of `lines`.
---@param lines gin.BlameLine[]
---@return string[]
function M.boundaries(lines)
  local ids, seen = {}, {}
  for _, line in ipairs(lines) do
    if line.id and line.boundary and not seen[line.id] then
      ids[#ids + 1], seen[line.id] = line.id, true
    end
  end
  return ids
end

---Take the first commits of a history for no boundary: nothing is before
---them. `stdout` is what `git cat-file --batch` prints of the boundaries.
---@param lines gin.BlameLine[]
---@param stdout string
function M.look_past_roots(lines, stdout)
  local cut, at = {}, 1
  while true do
    local _, stop, id, size = stdout:find("^(%x+) commit (%d+)\n", at)
    if not stop then
      break
    end
    local head = stdout:sub(stop + 1, stop + size):match("^(.-\n)\n") or ""
    cut[id] = ("\n" .. head):find("\nparent ", 1, true) ~= nil
    at = stop + size + 2
  end
  for _, line in ipairs(lines) do
    line.boundary = line.boundary and cut[line.id] ~= false or nil
  end
end

---The text of `line` to show: without the end of a line of DOS, nor the byte
---order mark the file may start with.
---@param line { content: string, number: integer }
---@return string text
---@return boolean marked whether it had the mark
function M.text(line)
  local text, bom = line.content:gsub("\r$", ""), nil
  if line.number == 1 then
    text, bom = without_bom(text)
  end
  return text, bom ~= nil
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
    -- Taken off `line` with the colors of git.
    local content = ansi.parse({ parsed[lnum].content })[1]
    local cut = #line - #content
    if cut < 0 or line:sub(cut + 1) ~= content then
      return nil
    end
    texts[lnum] = (M.text(parsed[lnum]))
    local width = #(line:sub(1, cut):gsub("%s+$", ""))
    annotations[lnum] = chunks(line, width, by_line[lnum] or {})
  end
  return texts, annotations
end

-- The options that choose what stands before a line, and the letters that do.
local FORMS = {
  "date",
  "abbrev",
  "no%-abbrev",
  "show%-",
  "score%-debug",
  "color%-",
  "porcelain",
  "line%-porcelain",
  "incremental",
}
local FORM_LETTERS = "[bceflnpst]"

---Whether `options` choose what git blame prints before a line.
---@param options string[]
---@return boolean
function M.formed(options)
  local skipping = false
  for _, word in ipairs(options) do
    if skipping then
      skipping = false
    elseif word:sub(1, 2) == "--" then
      for _, name in ipairs(FORMS) do
        if word:find("^%-%-" .. name) then
          return true
        end
      end
    elseif word:sub(1, 1) == "-" then
      -- What follows L and S in a word is their value, or else the next is.
      local flags, value = word:sub(2), nil
      local at = flags:find("[LS]")
      if at then
        flags, value = flags:sub(1, at - 1), flags:sub(at + 1)
      end
      if flags:find(FORM_LETTERS) then
        return true
      end
      skipping = value == ""
    end
  end
  return false
end

---How long ago `seconds` are, in one unit, rounded as git does.
---@param seconds integer
---@return string
function M.age(seconds)
  if seconds < 0 then
    return "in the future"
  end
  local minutes = math.floor((seconds + 30) / 60)
  local hours = math.floor((minutes + 30) / 60)
  local days = math.floor((hours + 12) / 24)
  local count, unit
  if seconds < 90 then
    count, unit = seconds, "second"
  elseif minutes < 90 then
    count, unit = minutes, "minute"
  elseif hours < 36 then
    count, unit = hours, "hour"
  elseif days < 14 then
    count, unit = days, "day"
  elseif days < 70 then
    count, unit = math.floor((days + 3) / 7), "week"
  elseif days < 365 then
    count, unit = math.floor((days + 15) / 30), "month"
  else
    count, unit = math.floor((days + 183) / 365), "year"
  end
  return ("%d %s%s ago"):format(count, unit, count == 1 and "" or "s")
end

local AUTHOR_WIDTH, SUMMARY_WIDTH = 12, 28
local TIME_STYLE, AUTHOR_STYLE = { fg = 6 }, { fg = 3 }

---What is told before each of `lines`: when, by whom and what for, on the
---first of a run of lines of one commit, and on each its number and a border
---along the run. A line git looked no further back for is marked, as the
---commit told may not be the one that wrote it.
---@param host gin.Host
---@param lines gin.BlameLine[]
---@param now integer
---@param glyphs gin.Glyphs
---@return { text: string, style?: gin.AnsiStyle }[][]
function M.tell(host, lines, now, glyphs)
  local function cell(text, limit)
    -- Not %c, which takes bytes of UTF-8 as well in the locale Vim sets.
    text = text:gsub("[%z\1-\31\127]", " ")
    if limit then
      local kept = ""
      for _, chunk in ipairs(fit(host, { { text = text, group = "" } }, limit, glyphs.ellipsis)) do
        kept = kept .. chunk.text
      end
      text = kept
    end
    return { text = text, width = host.width(text) }
  end
  ---@type table<string, { text: string, width: integer }[]>
  local told = {}
  local widths, whole, digits = { 0, 0, 0 }, 0, 0
  for _, line in ipairs(lines) do
    digits = math.max(digits, #tostring(line.number))
    local key = line.id or ""
    if not told[key] then
      if line.id then
        local mark = line.boundary and "^" or ""
        told[key] = {
          cell(mark .. M.age(now - (line.time or now))),
          cell(line.author or "", AUTHOR_WIDTH),
          cell(line.summary or "", SUMMARY_WIDTH),
        }
        for i, one in ipairs(told[key]) do
          widths[i] = math.max(widths[i], one.width)
        end
        whole = widths[1] + widths[2] + widths[3] + 4
      else
        told[key] = { cell("Not committed yet") }
      end
    end
  end
  if told[""] then
    whole = math.max(whole, told[""][1].width)
  end
  local styles = { TIME_STYLE, AUTHOR_STYLE }
  local out = {}
  for row, line in ipairs(lines) do
    -- Lines of the file may be left out in between.
    local function goes_on(other, number)
      return other ~= nil and other.id == line.id and other.number == number
    end
    local starts = not goes_on(lines[row - 1], line.number - 1)
    local ends = not goes_on(lines[row + 1], line.number + 1)
    local row_chunks, used = {}, 0
    if starts then
      local cells = told[line.id or ""]
      for i, one in ipairs(cells) do
        local gap = cells[i + 1] and (" "):rep(widths[i] - one.width + 2) or ""
        row_chunks[i] = { text = one.text .. gap, style = line.id and styles[i] or nil }
        used = used + one.width + #gap
      end
    end
    local border = starts and (ends and glyphs.border_top or glyphs.border_top_left)
      or (ends and glyphs.border_bottom_left or glyphs.border_left)
    row_chunks[#row_chunks + 1] = {
      text = ("%s%" .. digits .. "d %s"):format((" "):rep(whole - used + 2), line.number, border),
      style = REST_STYLE,
    }
    out[row] = row_chunks
  end
  return out
end

---The row of `parsed` showing the line `number` of the file, or the nearest.
---@param parsed { number: integer }[]
---@param number integer
---@return integer
function M.row(parsed, number)
  for row, line in ipairs(parsed) do
    if line.number >= number then
      return row
    end
  end
  return math.max(#parsed, 1)
end

---`options` of git blame without those choosing a part of the file.
---@param options string[]
---@return string[]
function M.whole(options)
  local kept, skipping = {}, false
  for _, word in ipairs(options) do
    if skipping then
      skipping = false
    elseif word == "-L" then
      skipping = true
    elseif not word:find("^%-L") then
      kept[#kept + 1] = word
    end
  end
  return kept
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
