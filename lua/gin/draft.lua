-- The message of a commit that failed after it was written, as when a hook
-- refuses it: git writes a new draft over it on the next try.

local M = {}

---@param line string
---@return string?
local function scissors_mark(line)
  return line:match("^(.-) %-+ >8 %-+$")
end

---@param text string
---@return string[]
local function lines_of(text)
  if text:sub(-1) ~= "\n" then
    text = text .. "\n"
  end
  local lines = {}
  for line in text:gmatch("([^\n]*)\n") do
    lines[#lines + 1] = line
  end
  return lines
end

---What starts a comment in `lines`, for the setting `mark`. With `auto` git
---picks a character no line of the message starts with, and ends the text
---with a comment.
---@param lines string[]
---@param mark string
---@return string
local function resolve(lines, mark)
  if mark ~= "auto" then
    return mark
  end
  local last
  for _, line in ipairs(lines) do
    local scissors = scissors_mark(line)
    if scissors then
      return scissors
    end
    last = line ~= "" and line or last
  end
  return last and last:sub(1, 1) or "#"
end

---Whether git, with commit.cleanup set to `cleanup`, takes lines like
---comments for lines of the message.
---@param cleanup? string
---@return boolean
function M.keeps_comments(cleanup)
  return cleanup == "scissors" or cleanup == "whitespace" or cleanup == "verbatim"
end

---What starts a comment in `offered`, the text as git offers it, for the
---setting `mark`: with `auto` only that text tells which one git chose.
---@param offered string
---@param mark string
---@return string
function M.comment_mark(offered, mark)
  return resolve(lines_of(offered), mark)
end

---The message git reads from `text`, comments starting with `mark`.
---@param text string
---@param mark string core.commentString, or "auto"
---@param cleanup? string commit.cleanup
---@return string
function M.message(text, mark, cleanup)
  local lines = lines_of(text)
  mark = resolve(lines, mark)
  local kept = {}
  for _, line in ipairs(lines) do
    if scissors_mark(line) == mark then
      break
    end
    if M.keeps_comments(cleanup) or line:sub(1, #mark) ~= mark then
      kept[#kept + 1] = line
    end
  end
  return (table.concat(kept, "\n"):gsub("^%s*\n", ""):gsub("%s+$", ""))
end

---`text` as git offers it, with `message` in place of its own.
---@param text string
---@param message string
---@param mark string
---@param cleanup? string commit.cleanup
---@return string
function M.restore(text, message, mark, cleanup)
  local lines = lines_of(text)
  mark = resolve(lines, mark)
  for i, line in ipairs(lines) do
    local comment = line:sub(1, #mark) == mark and not M.keeps_comments(cleanup)
    if comment or scissors_mark(line) == mark then
      return message .. "\n\n" .. table.concat(lines, "\n", i) .. "\n"
    end
  end
  return message .. "\n"
end

---`text` as git offers it, with `message` under `heading` in a comment above
---those of git.
---@param text string
---@param heading string
---@param message string
---@param mark string
---@return string
function M.quote(text, heading, message, mark)
  local lines = lines_of(text)
  mark = resolve(lines, mark)
  local at = #lines + 1
  for i = #lines, 1, -1 do
    at = lines[i]:sub(1, #mark) == mark and i or at
  end
  local quoted = { mark .. " " .. heading, mark }
  for line in (message:gsub("%s+$", "") .. "\n"):gmatch("([^\n]*)\n") do
    quoted[#quoted + 1] = line == "" and mark or mark .. "   " .. line
  end
  quoted[#quoted + 1] = mark
  for i, line in ipairs(quoted) do
    table.insert(lines, at + i - 1, line)
  end
  return table.concat(lines, "\n") .. "\n"
end

return M
