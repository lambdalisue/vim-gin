-- Three panes: a buffer to edit between its two sides. Its do keys get a
-- hunk from a side, or from both, as Vim's do gets one from the other buffer
-- of a diff, and dp in a side puts one into it. Hunks are found here rather
-- than taken from Vim's diff, which with three buffers, and 'diffopt'
-- matching lines across them, can leave a hunk with nothing on one side.

local action = require("gin.action")
local hunk = require("gin.hunk")

local M = {}

---Per host, per buffer in the middle: the buffers beside it.
---@type table<gin.Host, table<integer, { left: integer, right: integer }>>
local sides = setmetatable({}, { __mode = "k" })

---Open `middle` between `left` and `right` in a tab page of their own.
---`view_name` is the view the middle shows, whose default mappings may be off.
---@param host gin.Host
---@param left gin.Pane
---@param middle gin.Pane
---@param right gin.Pane
---@param view_name string
---@return integer bufnr of the middle
function M.open(host, left, middle, right, view_name)
  local disabled = host.setting(view_name .. "_disable_default_mappings")
  local opened =
    host.open_panes(left, middle, right, not disabled or disabled == "" or disabled == "0")
  sides[host] = sides[host] or {}
  sides[host][opened.middle] = { left = opened.left, right = opened.right }
  return opened.middle
end

---The buffer beside `bufnr` at `side`.
---@param host gin.Host
---@param bufnr integer
---@param side "left"|"right"
---@return integer
function M.side(host, bufnr, side)
  local found = (sides[host] or {})[bufnr]
  if not found or not host.buffer_name(found[side]) then
    error("gin: the pane on the " .. side .. " is gone", 0)
  end
  return found[side]
end

---Put in `bufnr` what a side has in place of each of `hunks`, the lower
---first so that the lines of the upper stay where they are.
---@param host gin.Host
---@param bufnr integer
---@param hunks { result: { [1]: integer, [2]: integer }, lines: string[] }[]
local function put_hunks(host, bufnr, hunks)
  for i = #hunks, 1, -1 do
    local h = hunks[i]
    host.replace_lines(bufnr, h.result[1], h.result[2], h.lines)
  end
end

---Put the hunk at line `lnum` of the pane of `side` into the pane `bufnr`, as
---:diffput does; nothing where there is none.
---@param host gin.Host
---@param bufnr integer
---@param side "left"|"right"
---@param lnum integer
function M.put(host, bufnr, side, lnum)
  local lines = host.lines(M.side(host, bufnr, side))
  put_hunks(host, bufnr, hunk.select(host.lines(bufnr), lines, lnum, lnum, true))
end

---Get the hunks of the lines acted on from the pane of one side, as
---:diffget does.
---@param ctx gin.ActionContext
---@param side "left"|"right"
local function get_side(ctx, side)
  local lines = ctx.host.lines(M.side(ctx.host, ctx.bufnr, side))
  local hunks = hunk.select(ctx.host.lines(ctx.bufnr), lines, ctx.first, ctx.last)
  if #hunks == 0 then
    action.nothing(ctx, "gin: no hunk on this line")
  end
  put_hunks(ctx.host, ctx.bufnr, hunks)
end

---Take both sides of the hunk of the line, `reversed` the right first.
---@param ctx gin.ActionContext
---@param reversed boolean
local function get_both(ctx, reversed)
  local host, bufnr = ctx.host, ctx.bufnr
  local left = host.lines(M.side(host, bufnr, "left"))
  local right = host.lines(M.side(host, bufnr, "right"))
  local found = hunk.at(left, host.lines(bufnr), right, ctx.first)
  if not found then
    action.nothing(ctx, "gin: no hunk on this line")
    return
  end
  local lines = {}
  for _, list in ipairs(reversed and { found.right, found.left } or { found.left, found.right }) do
    for _, line in ipairs(list) do
      lines[#lines + 1] = line
    end
  end
  host.replace_lines(bufnr, found.result[1], found.result[2], lines)
end

---Add the diffget actions to `actions`; `left` and `right` name the sides in
---what they tell.
---@param actions table<string, gin.Action>
---@param left string
---@param right string
function M.actions(actions, left, right)
  actions["diffget-l"] = {
    desc = ("take the hunk of the line from %s"):format(left),
    fn = function(ctx)
      get_side(ctx, "left")
    end,
  }
  actions["diffget-r"] = {
    desc = ("take the hunk of the line from %s"):format(right),
    fn = function(ctx)
      get_side(ctx, "right")
    end,
  }
  for name, reversed in pairs({
    diffget = false,
    ["diffget-all"] = false,
    ["diffget-all-reversed"] = true,
  }) do
    actions[name] = {
      desc = ("take the hunk of the line from both, %s first"):format(reversed and right or left),
      fn = function(ctx)
        get_both(ctx, reversed)
      end,
    }
  end
end

-- The keys of Vim's diff mode, telling which side do gets from, as a third
-- buffer leaves Vim's own do without one.
M.KEYS = {
  { "do", "diffget" },
  { "dol", "diffget-l" },
  { "dor", "diffget-r" },
  { "doa", "diffget-all" },
  { "doA", "diffget-all-reversed" },
}

---Close the tab page of the panes around `bufnr` and go back to the status,
---once the editor is done with the :w that asks for it, as a window cannot go
---from within it. With edits not written on the right the panes stay.
---@param host gin.Host
---@param bufnr integer
---@param back? integer
function M.leave(host, bufnr, back)
  local beside = (sides[host] or {})[bufnr]
  for _, buf in ipairs(host.buffers()) do
    if beside and buf.bufnr == beside.right and buf.modified then
      host.echo("gin: written; the panes stay, as the one on the right is not", "WarningMsg")
      return
    end
  end
  host.defer(0, function()
    if host.buffer_name(bufnr) then
      host.close_tab(bufnr, back)
    end
  end)
end

return M
