-- The conflicts git leaves in a file between its markers, read back into the
-- sides and the base they stand for.

local M = {}

---@class gin.Conflict
---@field first integer the line of the opening marker
---@field last integer the line of the closing marker
---@field ours string[]
---@field theirs string[]
---@field base? string[] nil where git left it out
---@field unsure? boolean a side holds a line like a marker, so that where the sides part cannot be told
---@field labels { ours: string, theirs: string } what the markers call the sides

---The character a marker line is made of, how many, and what it says. The
---attribute conflict-marker-size may set another length than seven.
---@param line string
---@return string? char
---@return integer? length
---@return string? label
local function marker(line)
  line = line:gsub("\r$", "")
  local char = line:match("^[<|=>]")
  if not char then
    return nil
  end
  local run = line:match("^" .. char .. "+")
  local rest = line:sub(#run + 1)
  if rest ~= "" and rest:sub(1, 1) ~= " " then
    return nil
  end
  return char, #run, rest:sub(2)
end

---The conflict opened at line `first` of `lines`, nil when it never ends.
---Within it, markers of another length are those of a conflict in the base.
---@param lines string[]
---@param first integer
---@param length integer
---@param label string
---@return gin.Conflict?
local function read(lines, first, length, label)
  local found = { first = first, last = first, ours = {}, theirs = {}, labels = { ours = label } }
  local section, name = found.ours, "ours"
  for lnum = first + 1, #lines do
    local char, run, says = marker(lines[lnum])
    if run ~= length then
      char = nil
    end
    if char == "<" then
      return nil
    elseif char == "|" and name == "ours" then
      found.base = {}
      section, name = found.base, "base"
    elseif char == "=" and says == "" and name ~= "theirs" then
      section, name = found.theirs, "theirs"
    elseif char == ">" and name == "theirs" then
      found.last, found.labels.theirs = lnum, says
      return found
    else
      -- Without the base the first of such lines ends the side on the left,
      -- whichever of them git wrote.
      found.unsure = found.unsure or char == "=" and says == "" or char == "|" or nil
      section[#section + 1] = lines[lnum]
    end
  end
  return nil
end

---Every conflict of `lines`, in order. A line that only looks like an
---opening marker is read past.
---@param lines string[]
---@return gin.Conflict[]
function M.parse(lines)
  local found = {}
  local lnum = 1
  while lnum <= #lines do
    local char, length, label = marker(lines[lnum])
    local one = char == "<"
      and length >= 7
      and read(lines, lnum, length --[[@as integer]], label or "")
    if one then
      found[#found + 1] = one
      lnum = one.last
    end
    lnum = lnum + 1
  end
  return found
end

---The conflict of `conflicts` that holds line `lnum`, markers included.
---@param conflicts gin.Conflict[]
---@param lnum integer
---@return gin.Conflict?
function M.at(conflicts, lnum)
  for _, one in ipairs(conflicts) do
    if one.first <= lnum and lnum <= one.last then
      return one
    end
  end
  return nil
end

---Whether `lines` hold `part` from line `at` + 1 on.
---@param lines string[]
---@param at integer
---@param part string[]
---@return boolean
local function holds(lines, at, part)
  for i, line in ipairs(part) do
    if lines[at + i] ~= line then
      return false
    end
  end
  return true
end

---Refuse to take `one` apart where its sides cannot be told.
---@param one gin.Conflict
function M.refuse_unsure(one)
  if one.unsure then
    error("gin: a side of the conflict has a line like its markers; edit it by hand", 0)
  end
end

---@param one gin.Conflict
---@param other gin.Conflict
---@return boolean
local function same(one, other)
  return #one.ours == #other.ours
    and #one.theirs == #other.theirs
    and holds(one.ours, 0, other.ours)
    and holds(one.theirs, 0, other.theirs)
end

---The base of the conflict `one` of `conflicts`, found among `told`, as
---`base_of` does; nil as well where several are the same with other bases,
---and `conflicts` lacks some of them, as nothing tells which it is then.
---@param one gin.Conflict
---@param conflicts gin.Conflict[]
---@param told gin.Conflict[]
---@return string[]?
function M.base_among(one, conflicts, told)
  local at, count = 0, 0
  for _, other in ipairs(conflicts) do
    if same(one, other) then
      count = count + 1
      at = other == one and count or at
    end
  end
  local bases, differ = {}, false
  for _, other in ipairs(told) do
    local base = M.base_of(one, { other })
    if base then
      bases[#bases + 1] = base
      local first = bases[1]
      differ = differ or #base ~= #first or not holds(base, 0, first)
    end
  end
  if differ then
    return #bases == count and bases[at] or nil
  end
  return bases[1]
end

---The base of the conflict `one`, found among `told`, the same conflicts as
---git tells them with their bases. It then leaves in what both sides start
---and end with alike, which is taken off here. Nil when none is the same.
---@param one { ours: string[], theirs: string[] }
---@param told gin.Conflict[]
---@return string[]?
function M.base_of(one, told)
  for _, other in ipairs(told) do
    local extra = #other.ours - #one.ours
    if other.base and extra >= 0 and extra == #other.theirs - #one.theirs then
      for before = 0, extra do
        if holds(other.ours, before, one.ours) and holds(other.theirs, before, one.theirs) then
          local first, last = 1, #other.base
          local after = extra - before
          while first <= before and first <= last and other.base[first] == other.ours[first] do
            first = first + 1
          end
          while
            after > 0
            and last >= first
            and other.base[last] == other.ours[#one.ours + before + after]
          do
            last, after = last - 1, after - 1
          end
          local base = {}
          for i = first, last do
            base[#base + 1] = other.base[i]
          end
          return base
        end
      end
    end
  end
  return nil
end

return M
