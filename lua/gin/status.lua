-- Reads what `git status --short` prints.

local quoted = require("gin.quoted")

local M = {}

local CONFLICTS = { UU = true, AA = true, DD = true, AU = true, UA = true, DU = true, UD = true }

---@class gin.StatusPath
---@field x string what the index changes of the file, as git's letter
---@field y string what the file in the worktree changes of the index
---@field path string
---@field old? string the path before a rename or of what was copied
---@field taken "all"|"part"|"none" how much of its change goes into the next commit
---@field conflict? boolean
---@field untracked? boolean
---@field ignored? boolean

---What each line of `lines` stands for, by line; lines that name no path,
---such as the one of the branch, are left out.
---@param lines string[]
---@return table<integer, gin.StatusPath>
function M.parse(lines)
  local found = {}
  for lnum, line in ipairs(lines) do
    local x, y, rest = line:match("^([ MTADRCU?!])([ MTADRCU?!m]) (.+)$")
    if x then
      local path, after = quoted.take(rest)
      local old
      if x:match("[RC]") or y:match("[RC]") then
        if rest:sub(1, 1) == '"' then
          old, path = path, after:match("^ %-> (.+)$")
        else
          old, path = rest:match("^(.-) %-> (.+)$")
        end
        path = path and (quoted.take(path)) or rest
      end
      local conflict = CONFLICTS[x .. y]
      local taken = "part"
      if conflict or x == " " or x == "?" or x == "!" then
        taken = "none"
      elseif y == " " then
        taken = "all"
      end
      found[lnum] = {
        x = x,
        y = y,
        path = path,
        old = old,
        taken = taken,
        conflict = conflict,
        untracked = x == "?" or nil,
        ignored = x == "!" or nil,
      }
    end
  end
  return found
end

return M
