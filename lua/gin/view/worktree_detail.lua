-- What the detail panel tells of a worktree: what is checked out there, how
-- many files are not committed, and what keeps git from removing it.

local commit_detail = require("gin.view.commit_detail")
local text = require("gin.view.detail_text")

local M = {}

local LABELS = {
  branch = { glyph = "branch", word = "Branch" },
  changes = { glyph = "file", word = "Changes" },
  state = { glyph = "alert", word = "State" },
}

-- Lists what is not committed, whatever git is set to leave out of a status.
M.UNCOMMITTED = { "status", "--porcelain", "--untracked-files=normal", "--ignore-submodules=none" }

---@type gin.ViewDetail
M.detail = {
  key = function(meta, lnum)
    local entry = meta.entries[lnum]
    return entry and tostring(entry[2]) or nil
  end,
  known = function(meta, lnum)
    return { found = meta.data.worktrees[meta.entries[lnum][2]] }
  end,
  fetch = function(gin, meta, lnum, _, done)
    ---@type gin.ListedWorktree
    local found = meta.data.worktrees[meta.entries[lnum][2]]
    local details = { found = found }
    local function finish()
      if not found.id then
        done(details)
        return
      end
      commit_detail.fetch(gin, meta.parsed.root, found.id, function(commit)
        details.commit = commit
        done(details)
      end)
    end
    if found.bare or found.prunable then
      finish()
      return
    end
    gin.git(M.UNCOMMITTED, { cwd = found.path }, function(result)
      if result.code == 0 then
        details.changes = select(2, result.stdout:gsub("\n", ""))
      end
      finish()
    end)
  end,
  lines = function(host, details, width, glyphs)
    local out = text.new(host, width, glyphs, LABELS)
    ---@type gin.ListedWorktree
    local found = details.found
    out:text(found.path, "GinDetailTitle")
    if found.branch then
      out:field("branch", { (found.branch:gsub("^refs/heads/", "")) }, "GinDetailRef")
    end
    if details.changes then
      out:field("changes", {
        details.changes == 0 and "none"
          or details.changes .. (details.changes == 1 and " file" or " files"),
      })
    end
    for _, state in ipairs({ "locked", "prunable" }) do
      if found[state] then
        out:field("state", { state, found[state] ~= "" and found[state] or nil }, "GinDetailAlert")
      end
    end
    local lines = out:lines()
    if details.commit then
      for _, line in ipairs(commit_detail.lines(host, details.commit, width, glyphs)) do
        lines[#lines + 1] = line
      end
    end
    return lines
  end,
}

return M
