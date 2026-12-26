-- Reads the diffs git prints: which file and which line of it each line
-- shows, on both sides.

local quoted = require("gin.quoted")

local M = {}

---@class gin.DiffLine
---@field path string
---@field from? string the path on the old side, when it is another
---@field old? integer the line number on the old side, the first parent's in the diff of a merge
---@field new? integer the line number on the new side

---@class gin.DiffFile
---@field status "added"|"removed"|"modified"|"renamed"|"copied"
---@field path string
---@field from? string
---@field combined? boolean whether it is the diff of a merge, with several old sides
---@field added integer how many lines were added
---@field removed integer
---@field first integer the header line
---@field last integer the last line of the section

---@alias gin.ParsedDiff { files: gin.DiffFile[], lines: table<integer, gin.DiffLine> }

---The path a `---` or `+++` line names, without the a/ or b/ before it; nil
---for /dev/null.
---@param text string
---@return string?
local function side_path(text)
  local path = text:sub(1, 1) == '"' and (quoted.take(text)) or text:gsub("\t$", "")
  if path == "/dev/null" then
    return nil
  end
  return (path:gsub("^[^/]/", "", 1))
end

---The path of a `diff --git` line, which names it twice. Two different ones
---are told by the lines after it.
---@param text string
---@return string
local function header_path(text)
  if text:sub(1, 1) == '"' then
    return (quoted.take(text):gsub("^a/", "", 1))
  end
  local half = text:sub(1, (#text - 1) / 2)
  return (half:gsub("^a/", "", 1))
end

-- The lines git may print between the header of a file and its hunks.
local EXTENDED = {
  "^index ",
  "^old mode ",
  "^new mode ",
  "^mode ",
  "^similarity index ",
  "^dissimilarity index ",
  "^Binary files ",
}

---@param line string
---@return gin.DiffFile?
local function header(line)
  local pair = line:match("^diff %-%-git (.+)$")
  local merged = line:match("^diff %-%-cc (.+)$") or line:match("^diff %-%-combined (.+)$")
  if not pair and not merged then
    return nil
  end
  return {
    status = "modified",
    path = pair and header_path(pair) or (quoted.take(merged)),
    combined = merged and true or nil,
    added = 0,
    removed = 0,
    first = 0,
    last = 0,
  }
end

---Take what `line`, between the header of `file` and its hunks, tells of it;
---false when it belongs to no file.
---@param file gin.DiffFile
---@param line string
---@return boolean
local function extend(file, line)
  local old, new = line:match("^%-%-%- (.+)$"), line:match("^%+%+%+ (.+)$")
  local kind, way, path = line:match("^(%l+) (%l+) (.+)$")
  if old then
    local from = side_path(old)
    if not from then
      file.status = "added"
    elseif not file.combined and from ~= file.path then
      file.from = from
    end
  elseif new then
    local to = side_path(new)
    if to then
      file.path = to
    else
      file.status = "removed"
      file.path, file.from = file.from or file.path, nil
    end
    if file.from == file.path then
      file.from = nil
    end
  elseif (kind == "rename" or kind == "copy") and way == "from" then
    file.status = kind == "rename" and "renamed" or "copied"
    file.from = (quoted.take(path))
  elseif (kind == "rename" or kind == "copy") and way == "to" then
    file.path = (quoted.take(path))
  elseif line:match("^new file mode ") then
    file.status = "added"
  elseif line:match("^deleted file mode ") then
    file.status = "removed"
  else
    for _, pattern in ipairs(EXTENDED) do
      if line:match(pattern) then
        return true
      end
    end
    return false
  end
  return true
end

---Where a hunk starts on each side and how many lines it has there, the old
---sides first; nil when `line` starts none.
---@param line string
---@return { at: integer, count: integer }[]?
local function hunk(line)
  local marks, ranges = line:match("^(@@+) (.-) @@")
  if not marks then
    return nil
  end
  local sides = {}
  for start, count in ranges:gmatch("[-+](%d+),?(%d*)") do
    sides[#sides + 1] = { at = tonumber(start), count = tonumber(count) or 1 }
  end
  return #sides == #marks and sides or nil
end

---With `unsigned`, no line of a hunk starts with the signs of the sides it is
---on, as --word-diff prints them, and so none leads to a line of the file.
---@param lines string[]
---@param unsigned? boolean
---@return gin.ParsedDiff
function M.parse(lines, unsigned)
  local files, mapped = {}, {}
  ---@type gin.DiffFile?
  local file
  ---@type { at: integer, count: integer }[]?
  local sides

  local function left()
    for _, side in ipairs(sides or {}) do
      if side.count > 0 then
        return true
      end
    end
    return false
  end

  ---Map `line` of a hunk, counting it off the sides it is on; false when it
  ---is no line of one. The counts, not the look of a line, tell where a hunk
  ---ends, as a removed "-- x" looks like the header of the next file.
  ---@param current gin.DiffFile
  local function take(current, lnum, line)
    sides = sides or {}
    local parents = #sides - 1
    local signs = line:sub(1, parents)
    if unsigned or signs:match("[^ +-]") or signs == "" then
      return false
    end
    local new = not signs:find("-", 1, true)
    local entry = { path = current.path, from = current.from }
    for i, side in ipairs(sides) do
      local sign = signs:sub(i, i)
      if i > parents and new or sign == "-" or (sign == " " and new) then
        if i == 1 then
          entry.old = side.at
        elseif i > parents then
          entry.new = side.at
        end
        side.at, side.count = side.at + 1, side.count - 1
      end
    end
    if not new then
      current.removed = current.removed + 1
    elseif signs:find("+", 1, true) then
      current.added = current.added + 1
    end
    mapped[lnum] = entry
    return true
  end

  for lnum, line in ipairs(lines) do
    local taken = file and left() and take(file, lnum, line)
    if not taken then
      if left() and not header(line) and file then
        mapped[lnum], taken = { path = file.path, from = file.from }, true
      end
    end
    if not taken then
      sides = nil
      local started = header(line)
      if started then
        file = started
        file.first = lnum
        files[#files + 1] = file
        mapped[lnum] = file
      elseif file then
        sides = hunk(line)
        if sides then
          mapped[lnum] = {
            path = file.path,
            from = file.from,
            old = sides[1].at,
            new = sides[#sides].at,
          }
        elseif line:sub(1, 1) == "\\" or extend(file, line) then
          mapped[lnum] = file
        else
          file = nil
        end
      end
    end
    if file then
      file.last = lnum
    end
  end
  -- The lines of a header are read before all of it is known.
  for lnum, entry in pairs(mapped) do
    if entry.first then
      mapped[lnum] = { path = entry.path, from = entry.from }
    end
  end
  return { files = files, lines = mapped }
end

---The file whose section holds line `lnum`.
---@param parsed gin.ParsedDiff
---@param lnum integer
---@return gin.DiffFile?
function M.file_at(parsed, lnum)
  for _, file in ipairs(parsed.files) do
    if file.first <= lnum and lnum <= file.last then
      return file
    end
  end
  return nil
end

---The line of `file` in `parsed` whose `side` is nearest `number`, the last
---of those as near, as the header of a hunk has the number of its first line;
---nil when no line of it is on `side`.
---@param parsed gin.ParsedDiff
---@param file gin.DiffFile
---@param side "old"|"new"
---@param number integer
---@return integer?
local function nearest(parsed, file, side, number)
  local best, distance
  for lnum = file.first + 1, file.last do
    local at = parsed.lines[lnum] and parsed.lines[lnum][side]
    if at and (not distance or math.abs(at - number) <= distance) then
      best, distance = lnum, math.abs(at - number)
    end
  end
  return best
end

---The number on `side` of line `lnum` of `file`, or of the nearest line of
---the file that has one, the one above first.
---@param parsed gin.ParsedDiff
---@param file gin.DiffFile
---@param lnum integer
---@param side "old"|"new"
---@return integer?
local function number_near(parsed, file, lnum, side)
  for distance = 0, file.last - file.first do
    for _, at in ipairs({ lnum - distance, lnum + distance }) do
      local line = at > file.first and at <= file.last and parsed.lines[at]
      if line and line[side] then
        return line[side]
      end
    end
  end
  return nil
end

---The line of `to` showing the line of the file that line `lnum` of `from`
---shows, `to` being a diff whose other side is the `side` of `from`: `old`
---when `to` is the diff of the parent, whose new side is the old side of
---`from`, and `new` when it is the diff of the child. A line not on `side`,
---as an added or a removed one, stands for the nearest line of its file
---that is. When `to` lacks the line, the nearest line of the file stands
---for it, and the file's header when none is on the other side. Nil off a
---file, or when `to` does not touch the file.
---@param from gin.ParsedDiff
---@param lnum integer
---@param to gin.ParsedDiff
---@param side "old"|"new"
---@return integer?
function M.counterpart(from, lnum, to, side)
  local file = M.file_at(from, lnum)
  if not file then
    return nil
  end
  -- The parent names a renamed file by its old path; the child names the
  -- path shown as its old one.
  local wanted = side == "old" and (file.from or file.path) or file.path
  local target
  for _, candidate in ipairs(to.files) do
    local name = side == "old" and candidate.path or (candidate.from or candidate.path)
    if name == wanted then
      target = candidate
      break
    end
  end
  if not target then
    return nil
  end
  if lnum == file.first then
    return target.first
  end
  local number = number_near(from, file, lnum, side)
  local other = side == "old" and "new" or "old"
  return number and nearest(to, target, other, number) or target.first
end

---One side of a diff: the files of the worktree, the index, a commit, or
---where two commits parted.
---@alias gin.DiffSide { kind: "worktree"|"index"|"rev"|"base", rev?: string, revs?: string[] }

-- The options of git diff that take the word after them as their value.
local VALUED = { ["-S"] = true, ["-G"] = true, ["-O"] = true, ["--output"] = true }

---What `git diff` compares with the arguments `argv`. `is_rev` tells a word
---that names a commit from a path, as git takes either before `--`.
---@param argv string[]
---@param is_rev fun(word: string): boolean
---@return { old: gin.DiffSide, new: gin.DiffSide }
function M.sides(argv, is_rev)
  local cached, reversed, merge_base, revs = false, false, false, {}
  local function rev(name)
    return { kind = "rev", rev = name ~= "" and name or "HEAD" }
  end
  local old, new
  local i = 1
  while argv[i] and argv[i] ~= "--" do
    local word = argv[i]
    if VALUED[word] then
      i = i + 1
    elseif word == "--cached" or word == "--staged" then
      cached = true
    elseif word == "--merge-base" then
      merge_base = true
    elseif word == "-R" then
      reversed = true
    elseif word:sub(1, 1) ~= "-" then
      local a, dots, b = word:match("^(.-)(%.%.%.?)(.*)$")
      if dots and (a ~= "" or b ~= "") and is_rev(rev(a).rev) and is_rev(rev(b).rev) then
        new = rev(b)
        old = dots == ".." and rev(a) or { kind = "base", revs = { rev(a).rev, new.rev } }
      elseif is_rev(word) then
        revs[#revs + 1] = word
      else
        break
      end
    end
    i = i + 1
  end
  if not old then
    if revs[2] then
      old, new = rev(revs[1]), rev(revs[2])
    elseif cached then
      old, new = rev(revs[1] or "HEAD"), { kind = "index" }
    elseif revs[1] then
      old, new = rev(revs[1]), { kind = "worktree" }
    else
      old, new = { kind = "index" }, { kind = "worktree" }
    end
    if merge_base and old.kind == "rev" then
      old = { kind = "base", revs = { old.rev, new.rev or "HEAD" } }
    end
  end
  if reversed then
    old, new = new, old
  end
  return { old = old, new = new }
end

return M
