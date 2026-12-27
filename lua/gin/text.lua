-- What git prints or a file holds as the lines of a buffer, in UTF-8, and
-- back: its encoding, and where its lines end.

local M = {}

local ENDS = { unix = "\n", dos = "\r\n", mac = "\r" }

-- What goes by the name of Shift_JIS is the one of Windows: to iconv(), the
-- backslash of the standard is a yen sign.
local NAMES = { sjis = "cp932", ["shift_jis"] = "cp932", ["shift-jis"] = "cp932" }

-- The byte order mark of UTF-8, which tells the encoding of a file and is no
-- part of its first line.
local BOM = "\239\187\191"

local MISFIT = "gin: not to be edited, as ++enc or ++ff does not fit the file"

---What it takes to write lines back as they were read.
---@class gin.TextEnds
---@field eol? string what ends a line, a newline by default
---@field no_eol? boolean whether the last line ends with nothing
---@field bom? string the byte order mark before the first line
---@field encode? fun(text: string): string
---@field undecided? fun(there: string): boolean whether the text read was in ASCII, telling no encoding, and `there` is in UTF-8

---@param text string
---@return string[]
function M.split(text)
  local lines, after = {}, 1
  for line, next_line in text:gmatch("([^\n]*)\n()") do
    lines[#lines + 1], after = line, next_line
  end
  if after <= #text then
    lines[#lines + 1] = text:sub(after)
  end
  return lines
end

---`text` without the byte order mark a file may start with, and the mark.
---@param text string
---@return string text
---@return string? bom
function M.without_bom(text)
  if text:sub(1, #BOM) == BOM then
    return text:sub(#BOM + 1), BOM
  end
  return text, nil
end

---@param text string
---@return boolean
local function is_utf8(text)
  local i, size = 1, #text
  while i <= size do
    local byte = text:byte(i)
    local more = byte < 0x80 and 0
      or byte >= 0xC2 and byte < 0xE0 and 1
      or byte >= 0xE0 and byte < 0xF0 and 2
      or byte >= 0xF0 and byte < 0xF5 and 3
    if not more then
      return false
    end
    for j = i + 1, i + more do
      local next_byte = text:byte(j)
      if not next_byte or next_byte < 0x80 or next_byte > 0xBF then
        return false
      end
    end
    i = i + more + 1
  end
  return true
end

---@param host gin.Host
---@param enc string
local function check_encoding(host, enc)
  local function refuse()
    error("gin: " .. enc .. " is not supported, as it is no superset of ASCII", 0)
  end
  local name = enc:lower():gsub("[-_]", "")
  if name == "utf8" then
    return
  elseif name:find("^utf[137]") or name:find("^ucs") then
    -- Their NULs would not come back from the editor.
    refuse()
  end
  -- An editor hands a text back as it is when it does not know the encoding.
  if host.iconv("\195\169", enc, "utf-8") == "\195\169" then
    error("gin: unknown encoding: " .. enc, 0)
  end
  -- Git finds its lines, colors and words in the bytes of ASCII, so those
  -- must be nothing else.
  for _, char in ipairs({ "a", "\195\169", "\208\175", "\230\151\165" }) do
    local encoded = host.iconv(char, "utf-8", enc)
    if
      host.iconv(encoded, enc, "utf-8") == char
      and (encoded:find("[%z\128-\255]") ~= nil) == (char == "a")
    then
      refuse()
    end
  end
end

---The parameters of a view for the `++` options of its command.
---@param host gin.Host
---@param options table<string, string|true>
---@return table<string, string>
function M.params(host, options)
  local params = {}
  for _, name in ipairs({ "enc", "ff" }) do
    local value = options[name]
    if type(value) == "string" then
      params[name] = value
    end
  end
  if params.enc then
    params.enc = NAMES[params.enc:lower()] or params.enc
    check_encoding(host, params.enc)
  end
  if params.ff and not ENDS[params.ff] then
    error("gin: unknown file format: " .. params.ff, 0)
  end
  return params
end

---Whether every encoding has `text` as it is.
---@param text string
---@return boolean
local function is_plain(text)
  return not text:find("[\128-\255]")
end

---Whether `line` is in UTF-8 rather than in `enc`. In EUC-JP and its like, a
---character of two bytes is often one of UTF-8 as well, so for those only
---one of three bytes or more tells.
---@param host gin.Host
---@param line string
---@param enc string
---@return boolean
local function reads_as_utf8(host, line, enc)
  if is_plain(line) or not is_utf8(line) then
    return is_plain(line)
  end
  return line:find("[\224-\255]") ~= nil or #host.iconv("\196\163", enc, "utf-8") ~= 3
end

---`text` with each line that is not in UTF-8 read as `enc`: what git prints
---holds words of its own, and names, besides the text of files.
---@param host gin.Host
---@param text string
---@param enc string|true|nil
---@return string
function M.readable(host, text, enc)
  if type(enc) ~= "string" or is_plain(text) then
    return text
  end
  return (
    text:gsub("[^\n%z]+", function(line)
      return not reads_as_utf8(host, line, enc) and host.iconv(line, enc, "utf-8") or nil
    end)
  )
end

---Make `lines` readable as above, `spans` staying on the text they are on.
---@param host gin.Host
---@param lines string[]
---@param spans gin.AnsiSpan[]
---@param enc string|true|nil
---@param of_file fun(lnum: integer): boolean whether a line is one of a file, rather than one git wrote in UTF-8
function M.make_readable(host, lines, spans, enc, of_file)
  if type(enc) ~= "string" then
    return
  end
  local before = {}
  for i, line in ipairs(lines) do
    local text = (of_file(i) or not is_utf8(line)) and M.readable(host, line, enc) or line
    if text ~= line then
      before[i], lines[i] = line, text
    end
  end
  for _, span in ipairs(spans) do
    local line = before[span.line]
    if line then
      span.col = #host.iconv(line:sub(1, span.col - 1), enc, "utf-8") + 1
      span.end_col = #host.iconv(line:sub(1, span.end_col - 1), enc, "utf-8") + 1
    end
  end
end

---`text`, as git colors it, with its lines ending with a newline where they
---end as `ff` says.
---@param text string
---@param ff string|true|nil
---@return string
function M.with_newlines(text, ff)
  if ff ~= "dos" and ff ~= "mac" then
    return text
  end
  -- Git puts the end of its color between the two.
  text = text:gsub("[^\n]+", function(line)
    local cut, colors = line:match("^(.*)\r([\27%[%d;mK]*)$")
    return cut and (colors == "" or colors:sub(1, 1) == "\27") and cut .. colors or nil
  end)
  return ff == "mac" and text:gsub("\r", "\n") or text
end

-- Git writes the name of a branch or the subject of a commit there, in UTF-8.
---@param line string
---@return boolean
local function is_marker(line)
  return line:find("^<<<<<<<+ ") ~= nil
    or line:find("^>>>>>>>+ ") ~= nil
    or line:find("^|||||||+ ") ~= nil
end

---What the text of a file tells of its encoding, which may be `enc`.
---@param host gin.Host
---@param text string
---@param enc string
---@return "utf-8"|"other"|"plain"
local function told_by(host, text, enc)
  local told = "plain"
  for line in text:gmatch("[^\n]+") do
    if not is_plain(line) and not (is_marker(line) and is_utf8(line)) then
      if not is_utf8(line) then
        return "other"
      elseif reads_as_utf8(host, line, enc) then
        told = "utf-8"
      elseif told == "plain" then
        told = "other"
      end
    end
  end
  return told
end

---`params` for reading the `versions` of one file next to each other, all of
---them in UTF-8 when one is and none is in the encoding: those in ASCII are
---to be written in what the others are in.
---@param host gin.Host
---@param versions string[]
---@param params table<string, string>
---@return table<string, string>
function M.agreed(host, versions, params)
  if not params.enc then
    return params
  end
  local found = {}
  for _, text in ipairs(versions) do
    found[told_by(host, text, params.enc)] = true
  end
  return found["utf-8"] and not found.other and { enc = "utf-8", ff = params.ff } or params
end

---An error when the editor, which reads a file as a whole, would lose some
---of `text` with `params`.
---@param host gin.Host
---@param text string
---@param params table<string, string>
function M.check_file(host, text, params)
  M.read_whole(host, text, params)
  local enc = params.enc
  if enc and told_by(host, text, enc) == "other" then
    local read = host.iconv(text, enc, "utf-8")
    -- From UTF-8 to itself nothing is converted, nor found wrong.
    if not is_utf8(read) or host.iconv(read, "utf-8", enc) ~= text then
      error(MISFIT, 0)
    end
  end
end

---What the command that opens `file` takes for it to be read as `params` say.
---@param host gin.Host
---@param file string
---@param params table<string, string|true>
---@return string[]
function M.file_args(host, file, params)
  local out = {}
  local enc = params.enc
  if type(enc) == "string" then
    local told = told_by(host, host.read_file(file) or "", enc)
    out[#out + 1] = "++enc=" .. (told == "utf-8" and "utf-8" or enc)
  end
  if params.ff then
    out[#out + 1] = "++ff=" .. params.ff
  end
  return out
end

---`text` read as `enc`, and what turns it back. A first line in UTF-8 stays
---in it, edited or not, when `marked` as such by a byte order mark.
---@param host gin.Host
---@param text string
---@param enc string
---@param marked boolean
---@return string
---@return fun(text: string): string
local function decode(host, text, enc, marked)
  local kept = {}
  local first_stays = marked and is_utf8(text:match("^[^\n]*"))
  local decoded = text:gsub("()([^\n]+)", function(at, line)
    if is_plain(line) or first_stays and at == 1 then
      return nil
    elseif reads_as_utf8(host, line, enc) or is_marker(line) and is_utf8(line) then
      kept[line] = true
      return nil
    end
    return host.iconv(line, enc, "utf-8")
  end)
  return decoded,
    function(written)
      return (
        written:gsub("()([^\n]+)", function(at, line)
          if is_plain(line) or kept[line] or first_stays and at == 1 then
            return nil
          end
          local encoded = host.iconv(line, "utf-8", enc)
          if host.iconv(encoded, enc, "utf-8") ~= line then
            error("gin: the text holds a character " .. enc .. " does not have", 0)
          end
          return encoded
        end)
      )
    end
end

---The lines of the file holding `text`, and what `write` takes to make the
---same text of them. A byte order mark stays in the first line only where
---`params.bom` is set.
---@param host gin.Host
---@param text string
---@param params table<string, string|true>
---@return string[] lines
---@return gin.TextEnds
function M.read(host, text, params)
  local enc = params.enc
  ---@type gin.TextEnds
  local ends = {}
  local whole = text
  if not params.bom then
    text, ends.bom = M.without_bom(text)
  end
  if type(enc) == "string" then
    check_encoding(host, enc)
    -- With the mark, which tells of UTF-8.
    local told = told_by(host, whole, enc)
    if told ~= "utf-8" then
      text, ends.encode = decode(host, text, enc, ends.bom ~= nil)
    end
    if told == "plain" then
      ends.undecided = function(there)
        return told_by(host, there, enc) == "utf-8"
      end
    end
  end
  local eol = ENDS[params.ff]
  if not eol then
    local _, newlines = text:gsub("\n", "")
    local _, both = text:gsub("\r\n", "")
    eol = newlines > 0 and newlines == both and "\r\n" or "\n"
  end
  ends.no_eol = text ~= "" and text:sub(-#eol) ~= eol or nil
  if eol ~= "\n" then
    ends.eol = eol
    text = text:gsub(eol, "\n")
  end
  local lines = M.split(text)
  if ends.bom and not lines[1] then
    -- A line, as a file with none may be taken for one to be removed.
    lines, ends.no_eol = { "" }, true
  end
  return lines, ends
end

---`ends` for writing next to `there`, another version of the file: one in
---UTF-8 tells the encoding of a text that did not tell its own.
---@param ends gin.TextEnds
---@param there? string
---@return gin.TextEnds
function M.beside(ends, there)
  if there and ends.undecided and ends.undecided(there) then
    return { eol = ends.eol, no_eol = ends.no_eol, bom = ends.bom }
  end
  return ends
end

---Keep in `ends` the encoding `text` was written in as `used`, once the text
---tells one.
---@param ends gin.TextEnds
---@param used gin.TextEnds
---@param text string
function M.settle(ends, used, text)
  if ends.undecided and not is_plain(text) then
    ends.encode, ends.undecided = used.encode, nil
  end
end

---The text of a file holding `lines`.
---@param lines string[]
---@param ends gin.TextEnds
---@return string
function M.write(lines, ends)
  local bom = ends.bom or ""
  if #lines == 0 then
    return bom
  end
  local eol = ends.eol or "\n"
  local text = table.concat(lines, eol) .. (ends.no_eol and "" or eol)
  return bom .. (ends.encode and ends.encode(text) or text)
end

---The lines of the file holding `text` as `read` tells them, and an error
---when they would not be written back as they were.
---@param host gin.Host
---@param text string
---@param params table<string, string|true>
---@return string[] lines
---@return gin.TextEnds
function M.read_whole(host, text, params)
  local lines, ends = M.read(host, text, params)
  local written, back = pcall(M.write, lines, ends)
  if not written or back ~= text then
    error(MISFIT, 0)
  end
  return lines, ends
end

return M
