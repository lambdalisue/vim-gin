-- The selection: commits set aside in a worktree as the other side of an
-- action, by their full IDs.

local M = {}

---Per host, per worktree root: the selected commits, in the order selected.
---@type table<gin.Host, table<string, string[]>>
local selections = setmetatable({}, { __mode = "k" })

---@param host gin.Host
---@param root string
---@return string[]
local function of(host, root)
  selections[host] = selections[host] or {}
  selections[host][root] = selections[host][root] or {}
  return selections[host][root]
end

---The commits selected in the worktree at `root`, in the order selected.
---@param host gin.Host
---@param root string
---@return string[]
function M.list(host, root)
  local copy = {}
  for i, id in ipairs(of(host, root)) do
    copy[i] = id
  end
  return copy
end

---Select each of `ids` that is not selected, and leave out each that is.
---@param host gin.Host
---@param root string
---@param ids string[]
function M.toggle(host, root, ids)
  local list = of(host, root)
  for _, id in ipairs(ids) do
    local found
    for i, selected in ipairs(list) do
      if selected == id then
        found = i
      end
    end
    if found then
      table.remove(list, found)
    else
      list[#list + 1] = id
    end
  end
end

---Clear the selection of the worktree at `root`.
---@param host gin.Host
---@param root string
function M.clear(host, root)
  selections[host] = selections[host] or {}
  selections[host][root] = {}
end

return M
