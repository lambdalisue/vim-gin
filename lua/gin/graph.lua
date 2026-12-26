-- Draws the graph of a history on the lines of its commits. git draws one with
-- lines between the commits wherever branches part or meet.

local M = {}

-- Colors of the terminal, in the order the lines of the graph take them.
local COLORS = { 34, 35, 32, 33, 36, 31 }

-- How many columns of lines going by have colors: nobody tells more apart, and
-- a history may have hundreds, which take long to show.
local COLORED = 24

---@class gin.GraphCommit
---@field id string
---@field parents string[]
---@field mark? string drawn in place of the glyph

---@class gin.GraphOptions
---@field commit string the glyph of a commit
---@field merge string the glyph of one with several parents
---@field color? boolean
---@field width? integer the cells a character of a line takes, 1 by default

---@class gin.GraphRow
---@field head string what is drawn before the commit
---@field rest string what is drawn before further lines of it

---@class gin.GraphLane
---@field id string the commit it leads down to
---@field color integer

---Draw the graph of `commits`, each before its parents. A parent that is not
---among them gets no line.
---@param commits gin.GraphCommit[]
---@param opts gin.GraphOptions
---@return gin.GraphRow[]
function M.draw(commits, opts)
  local at = {}
  for i, commit in ipairs(commits) do
    at[commit.id] = at[commit.id] or i
  end
  local blank = (" "):rep(opts.width or 1)

  -- What is drawn of a row: a history with many branches has long ones, so a
  -- color is told only where it changes.
  local function brush()
    local out, now = {}, nil
    return function(text, color)
      if opts.color and color ~= now and text ~= blank then
        out[#out + 1] = color and ("\27[%dm"):format(color) or "\27[m"
        now = color
      end
      out[#out + 1] = text
    end, function()
      return table.concat(out) .. (now and "\27[m" or "")
    end
  end

  ---@type table<integer, gin.GraphLane>
  local lanes = {}
  local last, taken = 0, 0
  -- The column of a commit right above whose line ends: one drawn below it
  -- would look like its parent.
  local ended

  local function new_color()
    taken = taken + 1
    return COLORS[(taken - 1) % #COLORS + 1]
  end

  ---@param from integer
  ---@param but table<integer, any>
  local function free(from, but)
    while lanes[from] or but[from] or from == ended do
      from = from + 1
    end
    return from
  end

  local function passing(col)
    return col <= COLORED and lanes[col].color or nil
  end

  local rows = {}
  for i, commit in ipairs(commits) do
    local parents, known = {}, {}
    for _, id in ipairs(commit.parents) do
      if not known[id] and (at[id] or 0) > i then
        parents[#parents + 1], known[id] = id, true
      end
    end

    -- What is drawn at a column but the commit, and in which color, where a
    -- line comes to the commit there.
    ---@type table<integer, { kind: "up"|"down"|"both", color: integer }>
    local turns = {}
    local node, color
    for col = 1, last do
      if lanes[col] and lanes[col].id == commit.id then
        if node then
          turns[col] = { kind = "up", color = lanes[col].color }
        else
          node, color = col, lanes[col].color
        end
        lanes[col] = nil
      end
    end
    if not node then
      node, color = free(1, {}), new_color()
    end
    ended = nil

    for n = 1, #parents do
      local col
      for c = 1, last do
        if c ~= node and lanes[c] and lanes[c].id == parents[n] then
          col = c
          break
        end
      end
      -- The first parent goes straight down, unless a line to its left leads
      -- there already: lines to one commit would pile up otherwise.
      if n == 1 and not (col and col < node) then
        lanes[node] = { id = parents[1], color = color }
        col = node
      elseif col then
        turns[col] = { kind = "both", color = lanes[col].color }
      else
        col = free(node + 1, turns)
        lanes[col] = { id = parents[n], color = new_color() }
        turns[col] = { kind = "down", color = lanes[col].color }
      end
      last = math.max(last, col)
    end
    last = math.max(last, node)

    local first_turn, last_turn = node, node
    for col in pairs(turns) do
      first_turn, last_turn = math.min(first_turn, col), math.max(last_turn, col)
    end

    ---The color of the line drawn across from `col` to the next column.
    local function across(col)
      if col < first_turn or col >= last_turn then
        return nil
      end
      local step = col >= node and 1 or -1
      local c = step == 1 and col + 1 or col
      while not turns[c] do
        c = c + step
      end
      return turns[c].color
    end

    local width, below = node, 1
    for col = 1, last do
      width = (turns[col] or lanes[col]) and math.max(width, col) or width
      below = lanes[col] and col or below
    end
    local draw_head, head = brush()
    local draw_rest, rest = brush()
    for col = 1, width do
      local turn, lane = turns[col], lanes[col]
      local text, painted
      if col == node then
        text = commit.mark or (#commit.parents > 1 and opts.merge or opts.commit)
        painted = color
      elseif turn then
        local ends = col == first_turn or col == last_turn
        if turn.kind == "up" then
          text = ends and "╯" or "┴"
        elseif turn.kind == "down" then
          text = ends and "╮" or "┬"
        else
          text = not ends and "┼" or col > node and "┤" or "├"
        end
        painted = turn.color
      elseif lane then
        text, painted = "│", passing(col)
      elseif across(col) then
        text, painted = "─", across(col)
      else
        text = blank
      end
      local line = across(col)
      draw_head(text, painted)
      draw_head(line and "─" or blank, line)
      if col <= below then
        draw_rest(lane and "│" or blank, lane and passing(col))
        draw_rest(blank)
      end
    end
    rows[i] = { head = head(), rest = rest() }

    if not lanes[node] then
      ended = node
    end
    while last > 0 and not lanes[last] do
      last = last - 1
    end
  end
  return rows
end

return M
