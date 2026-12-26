-- The short title of a view: the git command it shows, for a statusline to
-- show in place of the long buffer name.

local M = {}

-- Characters of an object ID shown, enough to tell it apart in practice.
local ID_WIDTH = 12

---The title of a buffer showing `argv` after the git words `command`. Full
---object IDs are cut, and words with spaces are quoted.
---@param command string[]
---@param argv string[]
---@return string
function M.format(command, argv)
  local words = { "git" }
  for _, list in ipairs({ command, argv }) do
    for _, word in ipairs(list) do
      -- SHA-1 and SHA-256 IDs are of these lengths.
      if word:match("^%x+$") and (#word == 40 or #word == 64) then
        word = word:sub(1, ID_WIDTH)
      elseif word == "" or word:find("[%s'\"]") then
        word = "'" .. word:gsub("'", "'\\''") .. "'"
      end
      words[#words + 1] = word
    end
  end
  return table.concat(words, " ")
end

return M
