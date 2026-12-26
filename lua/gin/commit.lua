-- What the lines of a view tell of their commits, asked of git for many at
-- once in the background: a commit never changes, so it is asked once.

local view = require("gin.view")

local M = {}

---@class gin.CommitSummary
---@field short string the abbreviated ID
---@field subject string
---@field author string
---@field email string

local FORMAT = "%H%x1f%h%x1f%an%x1f%ae%x1f%s"

-- How many commits on each side of the cursor's are asked together: the log
-- may hold more than anyone ever moves over.
local BEFORE, AFTER = 200, 800

---Per host, per commit: what is known, or false while git is asked and once
---it did not tell, for a redraw not to ask again without end.
---@type table<gin.Host, table<string, gin.CommitSummary|false>>
local known = setmetatable({}, { __mode = "k" })

---@param host gin.Host
---@param id string
---@return gin.CommitSummary?
function M.known(host, id)
  return (known[host] or {})[id] or nil
end

---The commits around line `lnum` of `meta` git was not asked of yet.
---@param of table<string, gin.CommitSummary|false>
---@param meta gin.ViewMeta
---@param lnum integer
---@return string[]
local function unknown_around(of, meta, lnum)
  local ids, listed = {}, {}
  for _, way in ipairs({ { lnum, #meta.entries, 1, AFTER }, { lnum - 1, 1, -1, BEFORE } }) do
    local seen, last = 0, nil
    for l = way[1], way[2], way[3] do
      local entry = meta.entries[l]
      if entry and entry ~= last then
        last, seen = entry, seen + 1
        local id = entry[1]
        if id and of[id] == nil and not listed[id] then
          listed[id] = true
          ids[#ids + 1] = id
        end
        if seen >= way[4] then
          break
        end
      end
    end
  end
  return ids
end

---What is known of the commit of line `lnum` of the read `meta`; nil until git
---told. Reading it never runs git: with `gin`, git is asked right after, for
---the commits around as well, and the statusline is drawn again then.
---@param host gin.Host
---@param meta gin.ViewMeta
---@param lnum integer
---@param gin? gin.Api
---@return gin.CommitSummary?
function M.at(host, meta, lnum, gin)
  local entry = view.get(meta.view).commits and meta.entries[lnum]
  if not entry or not entry[1] then
    return nil
  end
  known[host] = known[host] or {}
  local of = known[host]
  if of[entry[1]] ~= nil or not gin then
    return of[entry[1]] or nil
  end
  local ids = unknown_around(of, meta, lnum)
  for _, id in ipairs(ids) do
    of[id] = false
  end
  host.defer(0, function()
    gin.git({ "log", "--no-walk=unsorted", "--ignore-missing", "--stdin", "--format=" .. FORMAT }, {
      cwd = meta.parsed.root,
      stdin = table.concat(ids, "\n") .. "\n",
    }, function(result)
      local told = false
      for line in result.stdout:gmatch("[^\n]+") do
        local id, short, author, email, subject =
          line:match("^(.-)\031(.-)\031(.-)\031(.-)\031(.*)$")
        if id then
          of[id] = { short = short, author = author, email = email, subject = subject }
          told = true
        end
      end
      if told then
        host.redraw_statusline()
      end
    end)
  end)
  return nil
end

return M
