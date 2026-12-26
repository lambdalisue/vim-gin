-- Paths as git prints them for people: one with a character that would be
-- hard to tell on a line comes in double quotes, escaped as in C.

local M = {}

local ESCAPES = {
  a = "\a",
  b = "\b",
  t = "\t",
  n = "\n",
  v = "\v",
  f = "\f",
  r = "\r",
}

---The path at the start of `text`, unquoted when it is quoted, and what
---follows its closing quote; all of `text` when it is not quoted.
---@param text string
---@return string path
---@return string rest
function M.take(text)
  if text:sub(1, 1) ~= '"' then
    return text, ""
  end
  local out, i = {}, 2
  while i <= #text do
    local c = text:sub(i, i)
    if c == '"' then
      return table.concat(out), text:sub(i + 1)
    elseif c == "\\" then
      local octal = text:match("^%d%d%d", i + 1)
      if octal then
        out[#out + 1] = string.char(tonumber(octal, 8))
        i = i + 4
      else
        local escaped = text:sub(i + 1, i + 1)
        out[#out + 1] = ESCAPES[escaped] or escaped
        i = i + 2
      end
    else
      out[#out + 1] = c
      i = i + 1
    end
  end
  return text, ""
end

return M
