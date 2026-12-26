-- The lines the detail panel tells with: a title, values after labels lined
-- up in one column, lists of files under them, and paragraphs, each wrapped
-- or cut to the width of the panel. What a view tells is written with it.

local glyph = require("gin.glyph")

local M = {}

local CHAR = "[%z\1-\127\194-\244][\128-\191]*"

---@alias gin.DetailChunk { text: string, group: string }

---`text` broken into lines of at most `width` cells, between words where it
---can be and within a word longer than a line.
---@param host gin.Host
---@param text string
---@param width integer
---@return string[]
function M.wrap(host, text, width)
  local lines, line, used = {}, "", 0
  local function put(piece, cells)
    if used > 0 and used + 1 + cells <= width then
      line, used = line .. " " .. piece, used + 1 + cells
    else
      if used > 0 then
        lines[#lines + 1] = line
      end
      line, used = piece, cells
    end
  end
  for word in text:gmatch("%S+") do
    local cells = host.width(word)
    if cells <= width then
      put(word, cells)
    else
      local piece, piece_cells = "", 0
      for char in word:gmatch(CHAR) do
        local char_cells = host.width(char)
        if piece_cells > 0 and piece_cells + char_cells > width then
          put(piece, piece_cells)
          piece, piece_cells = "", 0
        end
        piece, piece_cells = piece .. char, piece_cells + char_cells
      end
      if piece_cells > 0 then
        put(piece, piece_cells)
      end
    end
  end
  lines[#lines + 1] = line
  return lines
end

---`chunks` cut to `width` cells, ending with `ellipsis` where they were cut.
---@param host gin.Host
---@param chunks gin.DetailChunk[]
---@param width integer
---@param ellipsis string
---@return gin.DetailChunk[]
function M.fit(host, chunks, width, ellipsis)
  local total = 0
  for _, chunk in ipairs(chunks) do
    total = total + host.width(chunk.text)
  end
  if total <= width then
    return chunks
  end
  local room = math.max(width - host.width(ellipsis), 0)
  local out, used = {}, 0
  for _, chunk in ipairs(chunks) do
    local kept = ""
    for char in chunk.text:gmatch(CHAR) do
      local cells = host.width(char)
      if used + cells > room then
        break
      end
      kept, used = kept .. char, used + cells
    end
    if kept ~= "" then
      out[#out + 1] = { text = kept, group = chunk.group }
    end
    if used >= room or #kept < #chunk.text then
      break
    end
  end
  out[#out + 1] = { text = ellipsis, group = "GinDetailDim" }
  return out
end

---What labels a value: the glyph of that name before the word.
---@alias gin.DetailLabel { glyph?: string, word: string }

---@class gin.DetailText
---@field host gin.Host
---@field width integer
---@field glyphs gin.Glyphs
---@field labels table<string, string>
---@field label_width integer
---@field out gin.DetailChunk[][]
local Text = {}
Text.__index = Text

---A text `width` cells wide whose values are lined up after the widest of
---`labels`, every label that may be told, so that the column stays put from
---entry to entry.
---@param host gin.Host
---@param width integer
---@param glyphs gin.Glyphs
---@param labels table<string, gin.DetailLabel>
---@return gin.DetailText
function M.new(host, width, glyphs, labels)
  local self = setmetatable({
    host = host,
    width = width,
    glyphs = glyphs,
    labels = {},
    label_width = 0,
    out = {},
  }, Text)
  for name, label in pairs(labels) do
    local text = glyph.lead(label.glyph and glyphs[label.glyph] or "") .. label.word
    self.labels[name] = text
    self.label_width = math.max(self.label_width, host.width(text) + 2)
  end
  return self
end

---@param name string
---@return string
function Text:pad(name)
  local label = self.labels[name]
  return label .. (" "):rep(self.label_width - self.host.width(label))
end

---`text` wrapped in `group`, a line each.
---@param text string
---@param group string
function Text:text(text, group)
  for _, line in ipairs(M.wrap(self.host, text, self.width)) do
    self.out[#self.out + 1] = { { text = line, group = group } }
  end
end

---The first line of a message as the title, or that it has none.
---@param subject? string
function Text:title(subject)
  if not subject or subject == "" then
    self:text("(no message)", "GinDetailDim")
  else
    self:text(subject, "GinDetailTitle")
  end
end

function Text:blank()
  self.out[#self.out + 1] = { { text = "", group = "GinDetailBody" } }
end

---Each line of `text`, wrapped, in GinDetailBody.
---@param text string
function Text:paragraphs(text)
  for line in (text .. "\n"):gmatch("([^\n]*)\n") do
    self:text(line, "GinDetailBody")
  end
end

---A value after the label `name`, or under the label before it without
---one, its lines after the first indented as far. Its `pieces` share a
---line where they fit in one, and are broken apart before any is wrapped.
---@param name? string
---@param pieces string[]
---@param group? string
function Text:field(name, pieces, group)
  local cells = math.max(self.width - self.label_width, 1)
  local lines = {}
  local whole = table.concat(pieces, " ")
  for _, piece in ipairs(self.host.width(whole) <= cells and { whole } or pieces) do
    for _, line in ipairs(M.wrap(self.host, piece, cells)) do
      lines[#lines + 1] = line
    end
  end
  for i, line in ipairs(lines) do
    self.out[#self.out + 1] = {
      {
        text = i == 1 and name and self:pad(name) or (" "):rep(self.label_width),
        group = "GinDetailDim",
      },
      { text = line, group = group or "GinDetailBody" },
    }
  end
end

---A value of `chunks` after the label `name`, or under the label before it
---without one, on a line of its own cut to the width.
---@param name? string
---@param chunks gin.DetailChunk[]
function Text:line(name, chunks)
  local cells = math.max(self.width - self.label_width, 1)
  local line = {
    { text = name and self:pad(name) or (" "):rep(self.label_width), group = "GinDetailDim" },
  }
  for _, chunk in ipairs(M.fit(self.host, chunks, cells, self.glyphs.ellipsis)) do
    line[#line + 1] = chunk
  end
  self.out[#self.out + 1] = line
end

---How many lines were added and removed, as chunks, each count padded to
---`widths` cells (its glyph included) when given, the first on the left.
---@param added integer
---@param removed integer
---@param widths? integer[]
---@return gin.DetailChunk[]
function Text:counts(added, removed, widths)
  local plus = self.glyphs.added .. added
  local minus = self.glyphs.removed .. removed
  if widths then
    plus = (" "):rep(widths[1] - self.host.width(plus)) .. plus
    minus = minus .. (" "):rep(widths[2] - self.host.width(minus))
  end
  return {
    { text = plus, group = "GinDetailAdded" },
    { text = " ", group = "GinDetailBody" },
    { text = minus, group = "GinDetailRemoved" },
  }
end

---A file changed.
---@class gin.DetailFile
---@field status string M, A, D, C or R
---@field added integer
---@field removed integer
---@field path string

-- The color of a file's status, as git's summary shows it.
local STATUS_GROUPS = { A = "GinDetailAdded", D = "GinDetailRemoved" }

---The files of a change after the label `name`: how many and the lines
---added and removed in all, then each with its status and its own counts;
---nothing for none.
---@param name string
---@param files gin.DetailFile[]
function Text:files(name, files)
  if #files == 0 then
    return
  end
  local added, removed, widths = 0, 0, { 0, 0 }
  for _, file in ipairs(files) do
    added, removed = added + file.added, removed + file.removed
    widths[1] = math.max(widths[1], self.host.width(self.glyphs.added .. file.added))
    widths[2] = math.max(widths[2], self.host.width(self.glyphs.removed .. file.removed))
  end
  local summary = {
    { text = #files .. (#files == 1 and " file" or " files"), group = "GinDetailBody" },
    { text = "  ", group = "GinDetailBody" },
  }
  for _, chunk in ipairs(self:counts(added, removed)) do
    summary[#summary + 1] = chunk
  end
  self:line(name, summary)
  for _, file in ipairs(files) do
    local chunks = { { text = file.status, group = STATUS_GROUPS[file.status] or "GinDetailBody" } }
    chunks[#chunks + 1] = { text = " ", group = "GinDetailBody" }
    for _, chunk in ipairs(self:counts(file.added, file.removed, widths)) do
      chunks[#chunks + 1] = chunk
    end
    chunks[#chunks + 1] = { text = " " .. file.path, group = "GinDetailBody" }
    self:line(nil, chunks)
  end
end

-- As Vim's default 'tabstop': the panel has no buffer of its own to ask.
local TABSTOP = 8

---`text` with each tab turned to the spaces up to the next tab stop.
---@param host gin.Host
---@param text string
---@return string
function M.expand_tabs(host, text)
  if not text:find("\t", 1, true) then
    return text
  end
  local out, col = {}, 0
  for char in text:gmatch(CHAR) do
    if char == "\t" then
      local spaces = TABSTOP - col % TABSTOP
      out[#out + 1] = (" "):rep(spaces)
      col = col + spaces
    else
      out[#out + 1] = char
      col = col + host.width(char)
    end
  end
  return table.concat(out)
end

-- The color of a line of a diff by its first character; any other, a hunk
-- header or a note such as "\ No newline at end of file", is dimmed.
local DIFF_GROUPS =
  { ["+"] = "GinDetailAdded", ["-"] = "GinDetailRemoved", [" "] = "GinDetailBody" }

---The lines of a diff from its first hunk header on, each colored by its
---sign and cut to the width. Tabs stop as counted from after the sign, so
---that the text lines up as it does in the file.
---@param lines string[]
function Text:diff(lines)
  for _, line in ipairs(lines) do
    local sign = line:sub(1, 1)
    local chunk = {
      text = sign .. M.expand_tabs(self.host, line:sub(2)),
      group = DIFF_GROUPS[sign] or "GinDetailDim",
    }
    self.out[#self.out + 1] = M.fit(self.host, { chunk }, self.width, self.glyphs.ellipsis)
  end
end

---@return gin.DetailChunk[][]
function Text:lines()
  return self.out
end

return M
