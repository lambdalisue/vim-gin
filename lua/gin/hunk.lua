-- The hunks between lines of text, and the hunk of a result between two
-- sides, for taking both sides of it at once as the panes of a diff editor
-- and a merge tool do.

local M = {}

-- How many lines may differ before the texts are taken apart at the lines
-- that are in both only once: the steps grow with the square of it.
local FAR = 400

---Myers' diff of the `n` lines of `a` after line `ao` and the `m` of `b`
---after line `bo`, the pairs of lines that stay added to `out`; false, and
---nothing added, when they differ in more than FAR lines.
---@param a string[]
---@param b string[]
---@param ao integer
---@param bo integer
---@param n integer
---@param m integer
---@param out { [1]: integer, [2]: integer }[]
---@return boolean
local function myers(a, b, ao, bo, n, m, out)
  local v, trace = { [1] = 0 }, {}
  local found
  for d = 0, math.min(n + m, FAR) do
    local before = {}
    for k = -d - 1, d + 1 do
      before[k] = v[k]
    end
    trace[d] = before
    for k = -d, d, 2 do
      local x
      if k == -d or (k ~= d and v[k - 1] < v[k + 1]) then
        x = v[k + 1]
      else
        x = v[k - 1] + 1
      end
      local y = x - k
      while x < n and y < m and a[ao + x + 1] == b[bo + y + 1] do
        x, y = x + 1, y + 1
      end
      v[k] = x
      if x >= n and y >= m then
        found = d
        break
      end
    end
    if found then
      break
    end
  end
  if not found then
    return false
  end
  local kept = {}
  local x, y = n, m
  for d = found, 0, -1 do
    local prev = trace[d]
    local k = x - y
    local prev_k
    if k == -d or (k ~= d and (prev[k - 1] or -1) < (prev[k + 1] or -1)) then
      prev_k = k + 1
    else
      prev_k = k - 1
    end
    local prev_x = prev[prev_k] or 0
    local prev_y = prev_x - prev_k
    while x > prev_x and y > prev_y do
      kept[#kept + 1] = { ao + x, bo + y }
      x, y = x - 1, y - 1
    end
    if d > 0 then
      x, y = prev_x, prev_y
    end
  end
  for i = #kept, 1, -1 do
    out[#out + 1] = kept[i]
  end
  return true
end

---Where each line that is once in `lines` from `first` to `last` is.
---@param lines string[]
---@param first integer
---@param last integer
---@return table<string, integer|false>
local function once(lines, first, last)
  local at = {}
  for i = first, last do
    at[lines[i]] = at[lines[i]] == nil and i or false
  end
  return at
end

---The pairs of lines that are once in either part, the longest run of them in
---the same order in both, by patience sorting.
---@param a string[]
---@param b string[]
---@param a_first integer
---@param a_last integer
---@param b_first integer
---@param b_last integer
---@return { [1]: integer, [2]: integer }[]
local function anchors(a, b, a_first, a_last, b_first, b_last)
  local in_a, in_b = once(a, a_first, a_last), once(b, b_first, b_last)
  local tops, last = {}, nil
  for i = a_first, a_last do
    local j = in_a[a[i]] and in_b[a[i]]
    if j then
      local low, high = 1, #tops + 1
      while low < high do
        local middle = math.floor((low + high) / 2)
        if tops[middle].pair[2] < j then
          low = middle + 1
        else
          high = middle
        end
      end
      tops[low] = { pair = { i, j }, before = tops[low - 1] }
    end
  end
  last = tops[#tops]
  local reversed, found = {}, {}
  while last do
    reversed[#reversed + 1] = last.pair
    last = last.before
  end
  for i = #reversed, 1, -1 do
    found[#found + 1] = reversed[i]
  end
  return found
end

---The pairs of lines of `a` and `b` that stay between the lines told, by
---index, added to `out` in order.
---@param a string[]
---@param b string[]
---@param a_first integer
---@param a_last integer
---@param b_first integer
---@param b_last integer
---@param out { [1]: integer, [2]: integer }[]
local function match(a, b, a_first, a_last, b_first, b_last, out)
  while a_first <= a_last and b_first <= b_last and a[a_first] == b[b_first] do
    out[#out + 1] = { a_first, b_first }
    a_first, b_first = a_first + 1, b_first + 1
  end
  local same = 0
  while
    a_last - same >= a_first
    and b_last - same >= b_first
    and a[a_last - same] == b[b_last - same]
  do
    same = same + 1
  end
  a_last, b_last = a_last - same, b_last - same
  if
    a_first <= a_last
    and b_first <= b_last
    and not myers(a, b, a_first - 1, b_first - 1, a_last - a_first + 1, b_last - b_first + 1, out)
  then
    local a_from, b_from = a_first, b_first
    local found = anchors(a, b, a_first, a_last, b_first, b_last)
    for _, pair in ipairs(found) do
      match(a, b, a_from, pair[1] - 1, b_from, pair[2] - 1, out)
      out[#out + 1] = pair
      a_from, b_from = pair[1] + 1, pair[2] + 1
    end
    if #found > 0 then
      match(a, b, a_from, a_last, b_from, b_last, out)
    end
  end
  for i = 1, same do
    out[#out + 1] = { a_last + i, b_last + i }
  end
end

---The hunks where `b` differs from `a`, each as { start in a, lines in a,
---start in b, lines in b }; a side with no lines starts where its lines
---would go.
---@param a string[]
---@param b string[]
---@return { [1]: integer, [2]: integer, [3]: integer, [4]: integer }[]
function M.diff(a, b)
  local hunks = {}
  local pa, pb = 0, 0
  local all = {}
  match(a, b, 1, #a, 1, #b, all)
  all[#all + 1] = { #a + 1, #b + 1 }
  for _, pair in ipairs(all) do
    if pair[1] > pa + 1 or pair[2] > pb + 1 then
      hunks[#hunks + 1] = { pa + 1, pair[1] - pa - 1, pb + 1, pair[2] - pb - 1 }
    end
    pa, pb = pair[1], pair[2]
  end
  return hunks
end

---The lines `first`..`last` of `lines`.
---@param lines string[]
---@param first integer
---@param last integer
---@return string[]
local function slice(lines, first, last)
  local out = {}
  for i = first, last do
    out[#out + 1] = lines[i]
  end
  return out
end

---The hunk of `result` at line `lnum`, where it differs from `left` or
---`right`, or from both, and overlapping or touching hunks with it: the
---lines it spans in `result` as { first, last }, empty when last < first,
---and what each side has in their place. Lines a side has and the result
---lacks count from the line below them, as Vim shows them above it. Nil
---where the result agrees with both sides.
---@param left string[]
---@param result string[]
---@param right string[]
---@param lnum integer
---@return { result: { [1]: integer, [2]: integer }, left: string[], right: string[] }?
function M.at(left, result, right, lnum)
  local diffs = { M.diff(result, left), M.diff(result, right) }
  local first, last
  local included = { {}, {} }
  for side, hunks in ipairs(diffs) do
    for i, h in ipairs(hunks) do
      local s, e = h[1], h[1] + h[2] - 1
      local here
      if h[2] > 0 then
        here = s <= lnum and lnum <= e
      else
        here = s == lnum or (s == #result + 1 and lnum == #result)
      end
      if here then
        included[side][i] = true
        first = math.min(first or s, s)
        last = math.max(last or e, e)
      end
    end
  end
  if not first then
    return nil
  end
  local grew = true
  while grew do
    grew = false
    for side, hunks in ipairs(diffs) do
      for i, h in ipairs(hunks) do
        local s, e = h[1], h[1] + h[2] - 1
        if not included[side][i] and s <= last + 1 and e + 1 >= first then
          included[side][i] = true
          first, last = math.min(first, s), math.max(last, e)
          grew = true
        end
      end
    end
  end
  local sides = {}
  for side, hunks in ipairs(diffs) do
    local before, within = 0, 0
    for i, h in ipairs(hunks) do
      if included[side][i] then
        within = within + h[4] - h[2]
      elseif h[1] < first then
        before = before + h[4] - h[2]
      end
    end
    local lines = side == 1 and left or right
    sides[side] = slice(lines, first + before, last + before + within)
  end
  return { result = { first, last }, left = sides[1], right = sides[2] }
end

---Whether a hunk starting at `start` with `count` lines, in lines of
---`size` in all, lies at lines `first`..`last`: overlaps them, or, with no
---lines, lies just above one of them or below the last line.
---@return boolean
local function lies_at(start, count, size, first, last)
  if count > 0 then
    return start <= last and start + count - 1 >= first
  end
  return (first <= start and start <= last) or (start == size + 1 and last >= size)
end

---The hunks between `result` and `side` at lines `first`..`last` of the
---result, or of the side with `of_side`, each as the lines it spans in the
---result, empty when last < first, and what the side has in their place.
---@param result string[]
---@param side string[]
---@param first integer
---@param last integer
---@param of_side? boolean
---@return { result: { [1]: integer, [2]: integer }, lines: string[] }[]
function M.select(result, side, first, last, of_side)
  local found = {}
  for _, h in ipairs(M.diff(result, side)) do
    local here
    if of_side then
      here = lies_at(h[3], h[4], #side, first, last)
    else
      here = lies_at(h[1], h[2], #result, first, last)
    end
    if here then
      found[#found + 1] =
        { result = { h[1], h[1] + h[2] - 1 }, lines = slice(side, h[3], h[3] + h[4] - 1) }
    end
  end
  return found
end

return M
