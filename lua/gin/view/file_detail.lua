-- What the detail panel tells of a file changed: how much, on each side of
-- the index in the status, and the change itself.

local diff = require("gin.diff")
local text = require("gin.view.detail_text")

local M = {}

local LABELS = {
  staged = { word = "Staged" },
  unstaged = { word = "Unstaged" },
  untracked = { word = "Untracked" },
  conflict = { word = "Conflict" },
  from = { word = "From" },
  change = { word = "Change" },
}

-- What git calls each kind of conflict in a long status.
local CONFLICTS = {
  DD = "deleted by both",
  AU = "added by us",
  UD = "deleted by them",
  UA = "added by them",
  DU = "deleted by us",
  AA = "added by both",
  UU = "modified by both",
}

---The changes `git diff` printed for one file: how many lines, and its hunks.
---@param stdout string
---@return { added: integer, removed: integer, hunks: string[] }?
local function read(stdout)
  local lines = {}
  for line in stdout:gmatch("([^\n]*)\n") do
    lines[#lines + 1] = line
  end
  local parsed = diff.parse(lines)
  if #parsed.files == 0 then
    return nil
  end
  local change = { added = 0, removed = 0, hunks = {} }
  for _, file in ipairs(parsed.files) do
    change.added, change.removed = change.added + file.added, change.removed + file.removed
    local started = false
    for lnum = file.first, file.last do
      started = started or lines[lnum]:find("^@@") ~= nil or lines[lnum]:find("^Binary ") ~= nil
      if started then
        change.hunks[#change.hunks + 1] = lines[lnum]
      end
    end
  end
  return change
end

-- The most of an untracked file shown: more than any panel has rows.
local HEAD_LINES = 200

---The detail of the path of a line of the status.
---@type gin.ViewDetail
M.of_status = {
  key = function(meta, lnum)
    local found = meta.data.paths[lnum]
    return found and (found.x .. found.y .. " " .. found.path) or nil
  end,
  known = function(meta, lnum)
    return { path = meta.data.paths[lnum] }
  end,
  fetch = function(gin, meta, lnum, _, done)
    local found = meta.data.paths[lnum]
    if found.untracked or found.ignored then
      done({ path = found, file = meta.parsed.root .. "/" .. found.path })
      return
    end
    local support = require("gin.view.support")
    local specs = support.pathspecs({ found.path, found.old })
    local details, waiting = { path = found }, found.taken == "part" and 2 or 1
    local function ask(name, argv)
      gin.git(support.join(argv, specs), { cwd = meta.parsed.root }, function(result)
        details[name] = result.code == 0 and read(result.stdout) or nil
        waiting = waiting - 1
        if waiting == 0 then
          done(details)
        end
      end)
    end
    if found.taken ~= "none" then
      ask("staged", support.join(support.diff_command("diff"), { "--cached" }))
    end
    if found.taken ~= "all" then
      ask("unstaged", support.diff_command("diff"))
    end
  end,
  lines = function(host, details, width, glyphs)
    local out = text.new(host, width, glyphs, {
      staged = LABELS.staged,
      unstaged = LABELS.unstaged,
      untracked = LABELS.untracked,
      conflict = LABELS.conflict,
      from = LABELS.from,
    })
    local found = details.path
    out:title(found.path)
    if found.old then
      out:field("from", { found.old })
    end
    if found.conflict then
      out:line("conflict", { { text = CONFLICTS[found.x .. found.y], group = "GinDetailAlert" } })
    end
    for _, name in ipairs({ "staged", "unstaged" }) do
      local change = details[name]
      if change then
        out:line(name, out:counts(change.added, change.removed))
      end
    end
    -- The loose change first, as it is what is still to be decided on.
    if details.unstaged then
      out:diff(details.unstaged.hunks)
    end
    if details.staged then
      if details.unstaged then
        out:text(LABELS.staged.word, "GinDetailDim")
      end
      out:diff(details.staged.hunks)
    end
    local content = details.file and host.read_file(details.file)
    if content and content:find("\0", 1, true) then
      out:field("untracked", { "binary file" })
    elseif content then
      local lines, count = {}, 0
      for line in content:gmatch("([^\n]*)\n") do
        count = count + 1
        if count <= HEAD_LINES then
          lines[count] = "+" .. line
        end
      end
      out:field("untracked", { count .. (count == 1 and " line" or " lines") })
      out:diff(lines)
    end
    return out:lines()
  end,
}

---The detail of the file a line of a diff is in.
---@type gin.ViewDetail
M.of_diff = {
  available = function(meta)
    return meta.data.diff ~= nil and #meta.data.diff.files > 0
  end,
  key = function(meta, lnum)
    local file = diff.file_at(meta.data.diff, lnum)
    return file and tostring(file.first) or nil
  end,
  known = function(meta, lnum)
    return diff.file_at(meta.data.diff, lnum) or {}
  end,
  -- The buffer holds all there is to tell.
  fetch = function(_, _, _, _, done)
    done()
  end,
  lines = function(host, file, width, glyphs)
    local out = text.new(host, width, glyphs, { from = LABELS.from, change = LABELS.change })
    out:title(file.path)
    if file.from then
      out:field("from", { file.from })
    end
    local counts = out:counts(file.added, file.removed)
    table.insert(counts, 1, { text = file.status .. "  ", group = "GinDetailBody" })
    out:line("change", counts)
    return out:lines()
  end,
}

return M
