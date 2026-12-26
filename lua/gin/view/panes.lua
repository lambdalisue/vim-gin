-- Three panes: a buffer to edit between its two sides. Its do keys get a
-- hunk from a side, or from both, as Vim's do gets one from the other buffer
-- of a diff, and dp in a side puts one into it. Hunks are found here rather
-- than taken from Vim's diff, which with three buffers, and 'diffopt'
-- matching lines across them, can leave a hunk with nothing on one side.

local action = require("gin.action")
local conflict = require("gin.conflict")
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

---The conflicts in the pane `bufnr`; none in one that shows no file git
---merged, whose text may well be about conflicts.
---@param host gin.Host
---@param bufnr integer
---@return gin.Conflict[]
local function conflicts_in(host, bufnr)
  local meta = require("gin.view").meta(host, bufnr)
  return meta and meta.view == "chaperon" and conflict.parse(host.lines(bufnr)) or {}
end

---What the pane of `side` has of `one`.
---@param one gin.Conflict
---@param side "left"|"right"
---@return string[]
local function side_of(one, side)
  conflict.refuse_unsure(one)
  return side == "left" and one.ours or one.theirs
end

---Put in `bufnr` what `side` has in place of each of `hunks`, the lower
---first so that the lines of the upper stay where they are. A hunk within a
---conflict stands for all of it, as a part would leave its markers behind.
---@param host gin.Host
---@param bufnr integer
---@param side "left"|"right"
---@param hunks { result: { [1]: integer, [2]: integer }, lines: string[] }[]
local function put_hunks(host, bufnr, side, hunks)
  local conflicts, done = conflicts_in(host, bufnr), {}
  for i = #hunks, 1, -1 do
    local h = hunks[i]
    local first, last = h.result[1], h.result[2]
    local within
    for _, one in ipairs(conflicts) do
      if one.first <= math.max(first, last) and first <= one.last then
        within = one
      end
    end
    if not within then
      host.replace_lines(bufnr, first, last, h.lines)
    elseif not done[within] then
      done[within] = true
      host.replace_lines(bufnr, within.first, within.last, side_of(within, side))
    end
  end
end

---The conflict of `bufnr` that line `lnum` of the pane of `side` is a side
---of. The text with every conflict resolved to that side is what the pane
---has, but for the edits made, which a diff tells.
---@param host gin.Host
---@param bufnr integer
---@param side "left"|"right"
---@param beside string[] the lines of the pane of `side`
---@param lnum integer
---@return gin.Conflict?
local function conflict_beside(host, bufnr, side, beside, lnum)
  local lines, resolved, spans, from = host.lines(bufnr), {}, {}, 1
  local function add(list, first, last)
    for i = first, last do
      resolved[#resolved + 1] = list[i]
    end
  end
  for i, one in ipairs(conflicts_in(host, bufnr)) do
    add(lines, from, one.first - 1)
    local part = one[side == "left" and "ours" or "theirs"]
    spans[i] = { one = one, first = #resolved + 1, last = #resolved + #part }
    add(part, 1, #part)
    from = one.last + 1
  end
  add(lines, from, #lines)
  local first, last = lnum, lnum
  for _, h in ipairs(hunk.diff(resolved, beside)) do
    if h[3] + h[4] <= lnum then
      first = first + h[2] - h[4]
      last = first
    elseif h[3] <= lnum then
      first, last = h[1], h[1] + h[2] - 1
    end
  end
  for _, span in ipairs(spans) do
    -- A side with no lines counts from the line below it, as in a diff.
    if first <= math.max(span.first, span.last) and span.first <= math.max(first, last) then
      return span.one
    end
  end
  return nil
end

---Put the hunk at line `lnum` of the pane of `side` into the pane `bufnr`, as
---:diffput does.
---@param host gin.Host
---@param bufnr integer
---@param side "left"|"right"
---@param lnum integer
function M.put(host, bufnr, side, lnum)
  local lines = host.lines(M.side(host, bufnr, side))
  local one = conflict_beside(host, bufnr, side, lines, lnum)
  if one then
    host.replace_lines(bufnr, one.first, one.last, side_of(one, side))
    return
  end
  local hunks = hunk.select(host.lines(bufnr), lines, lnum, lnum, true)
  if #hunks == 0 then
    host.echo("gin: no hunk on this line", "WarningMsg")
  end
  put_hunks(host, bufnr, side, hunks)
end

---Get the hunks of the lines acted on from the pane of one side, as
---:diffget does.
---@param ctx gin.ActionContext
---@param side "left"|"right"
local function get_side(ctx, side)
  local one = conflict.at(conflicts_in(ctx.host, ctx.bufnr), ctx.first)
  if one and ctx.last <= one.last then
    ctx.host.replace_lines(ctx.bufnr, one.first, one.last, side_of(one, side))
    return
  end
  local lines = ctx.host.lines(M.side(ctx.host, ctx.bufnr, side))
  local hunks = hunk.select(ctx.host.lines(ctx.bufnr), lines, ctx.first, ctx.last)
  if #hunks == 0 then
    action.nothing(ctx, "gin: no hunk on this line")
  end
  put_hunks(ctx.host, ctx.bufnr, side, hunks)
end

---Take both sides of the hunk of the line, `reversed` the right first.
---@param ctx gin.ActionContext
---@param reversed boolean
local function get_both(ctx, reversed)
  local host, bufnr = ctx.host, ctx.bufnr
  local left = host.lines(M.side(host, bufnr, "left"))
  local right = host.lines(M.side(host, bufnr, "right"))
  local one = conflict.at(conflicts_in(host, bufnr), ctx.first)
  if one then
    conflict.refuse_unsure(one)
  end
  local found = one and { result = { one.first, one.last }, left = one.ours, right = one.theirs }
    or hunk.at(left, host.lines(bufnr), right, ctx.first)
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

---The buffer of the status of the worktree at `root`, if there is one.
---@param host gin.Host
---@param root string
---@return integer?
function M.status_of(host, root)
  local status
  for _, buf in ipairs(host.buffers()) do
    local found = require("gin.bufname").parse(buf.name)
    if found and found.params.view == "status" and found.root == root then
      status = buf.bufnr
    end
  end
  return status
end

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
