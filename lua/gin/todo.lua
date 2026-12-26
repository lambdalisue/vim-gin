-- The list of steps an interactive rebase goes through, as git hands it to
-- be edited.

local M = {}

---@param line string
---@return string? command
---@return string? id abbreviated
---@return string? rest
local function parse(line)
  local command, id, rest = line:match("^(%l+) (%x%x%x%x+)(.*)$")
  if not command then
    -- With --rebase-merges, a merge names the commit whose message it takes.
    command, id, rest = line:match("^(merge %-C) (%x%x%x%x+)(.*)$")
  end
  return command, id, rest
end

---@param text string
---@return string[]
local function lines_of(text)
  local lines = {}
  for line in text:gmatch("([^\n]*)\n") do
    lines[#lines + 1] = line
  end
  return lines
end

---The line of the commit `id` in `lines`.
---@param lines string[]
---@param id string
---@return integer
local function find(lines, id)
  for lnum, line in ipairs(lines) do
    local _, short = parse(line)
    if short and id:sub(1, #short) == short then
      return lnum
    end
  end
  error(("gin: the rebase does not go through %s"):format(id:sub(1, 7)), 0)
end

---`text` with `command` in place of what it does with each of the commits
---`ids`.
---@param text string
---@param ids string[]
---@param command "reword"|"edit"|"drop"
---@return string
function M.set(text, ids, command)
  local lines = lines_of(text)
  for _, id in ipairs(ids) do
    local lnum = find(lines, id)
    local before, short, rest = parse(lines[lnum])
    if before == "merge -C" then
      if command ~= "reword" then
        error("gin: a merge can only be reworded", 0)
      end
      lines[lnum] = ("merge -c %s%s"):format(short, rest)
    else
      lines[lnum] = ("%s %s%s"):format(command, short, rest)
    end
  end
  return table.concat(lines, "\n") .. "\n"
end

---`text` with the commits `ids` joined to the commit `target`, in the order
---they were made, by `command`.
---@param text string
---@param ids string[]
---@param target string
---@param command "fixup"|"squash"
---@return string
function M.join(text, ids, target, command)
  local lines = lines_of(text)
  local moved = {}
  for _, id in ipairs(ids) do
    moved[find(lines, id)] = true
  end
  local at = find(lines, target)
  local joined, out = {}, {}
  for lnum in pairs(moved) do
    local before, short, rest = parse(lines[lnum])
    if before == "merge -C" then
      error("gin: a merge cannot be joined to another commit", 0)
    end
    joined[#joined + 1] = { lnum, ("%s %s%s"):format(command, short, rest) }
  end
  table.sort(joined, function(a, b)
    return a[1] < b[1]
  end)
  for lnum, line in ipairs(lines) do
    if not moved[lnum] then
      out[#out + 1] = line
    end
    if lnum == at then
      for _, one in ipairs(joined) do
        out[#out + 1] = one[2]
      end
    end
  end
  return table.concat(out, "\n") .. "\n"
end

return M
