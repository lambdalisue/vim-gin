-- What the detail panel tells of a branch or a tag: how a branch stands
-- against its upstream, what a tag says, and the commit it names.

local commit_detail = require("gin.view.commit_detail")
local text = require("gin.view.detail_text")

local M = {}

---@class gin.RefDetails
---@field name string
---@field upstream? string
---@field track? string
---@field worktree? string the root of the other worktree the branch is checked out in
---@field tagger? string
---@field date? string
---@field message? string
---@field commit? gin.CommitDetails

local FIELDS = {
  "%(upstream:lstrip=2)",
  "%(upstream:track,nobracket)",
  "%(worktreepath)",
  "%(taggername) %(taggeremail)",
  "%(taggerdate)",
  "%(if)%(taggername)%(then)%(contents)%(end)",
}

local LABELS = {
  upstream = { glyph = "traffic", word = "Upstream" },
  worktree = { glyph = "worktree", word = "Worktree" },
  tagger = { glyph = "author", word = "Tagger" },
  date = { glyph = "date", word = "Date" },
}

---How `track`, as git tells it, stands, in chunks.
---@param track string
---@return gin.DetailChunk[]
local function standing(track)
  if track == "gone" then
    return { { text = "  gone", group = "GinDetailAlert" } }
  end
  local chunks = {}
  local ahead, behind = track:match("ahead (%d+)"), track:match("behind (%d+)")
  if ahead then
    chunks[#chunks + 1] = { text = ("  %s ahead"):format(ahead), group = "GinDetailAdded" }
  end
  if behind then
    chunks[#chunks + 1] = { text = ("  %s behind"):format(behind), group = "GinDetailRemoved" }
  end
  if #chunks == 0 then
    chunks[1] = { text = "  up to date", group = "GinDetailDim" }
  end
  return chunks
end

---@type gin.ViewDetail
M.detail = {
  key = function(meta, lnum)
    local ref = meta.entries[lnum]
    return ref and ref[2] or nil
  end,
  known = function(meta, lnum)
    return { name = meta.entries[lnum][3] }
  end,
  fetch = function(gin, meta, lnum, _, done)
    local ref = meta.entries[lnum] --[[@as gin.RefEntry]]
    local details = { name = ref[3] }
    local function finish()
      if not ref[1] then
        done(details)
        return
      end
      commit_detail.fetch(gin, meta.parsed.root, ref[1], function(commit)
        details.commit = commit
        done(details)
      end)
    end
    if ref[2] == "HEAD" then
      finish()
      return
    end
    local argv = { "for-each-ref", "--format=" .. table.concat(FIELDS, "%1f"), ref[2] }
    gin.git(argv, { cwd = meta.parsed.root }, function(result)
      local upstream, track, worktree, tagger, date, message =
        result.stdout:match("^(.-)\031(.-)\031(.-)\031(.-)\031(.-)\031(.*)$")
      details.upstream, details.track = upstream, track
      details.worktree = worktree ~= meta.parsed.root and worktree or nil
      details.tagger, details.date, details.message = tagger, date, message
      finish()
    end)
  end,
  lines = function(host, details, width, glyphs)
    local out = text.new(host, width, glyphs, LABELS)
    out:text(details.name, "GinDetailRef")
    local subject, body = (details.message or ""):match("^([^\n]+)\n*(.-)%s*$")
    if subject then
      out:text(subject, "GinDetailTitle")
    end
    if (details.upstream or "") ~= "" then
      local chunks = standing(details.track)
      table.insert(chunks, 1, { text = details.upstream, group = "GinDetailRef" })
      out:line("upstream", chunks)
    end
    if (details.worktree or "") ~= "" then
      out:field("worktree", { details.worktree })
    end
    if (details.date or "") ~= "" then
      out:field("tagger", { details.tagger })
      out:field("date", { details.date })
      if (body or "") ~= "" then
        out:blank()
        out:paragraphs(body)
      end
      out:blank()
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
