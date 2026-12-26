-- What the detail panel tells of the commit an entry stands for.

local commit = require("gin.commit")
local quoted = require("gin.quoted")
local text = require("gin.view.detail_text")

local M = {}

---@class gin.CommitDetails
---@field short? string the abbreviated ID
---@field subject? string
---@field body? string
---@field author? string
---@field email? string
---@field date? string
---@field ago? string
---@field refs? string
---@field files? gin.DetailFile[]

local FIELDS = { "%h", "%an", "%ae", "%ad", "%ar", "%D", "%s", "%b" }
local FORMAT = table.concat(FIELDS, "%x1f") .. "%x1f"

local LABELS = {
  commit = { glyph = "commit", word = "Commit" },
  author = { glyph = "author", word = "Author" },
  date = { glyph = "date", word = "Date" },
  refs = { glyph = "branch", word = "Refs" },
  files = { glyph = "file", word = "Files" },
}

---The files in what `git show --raw --numstat` prints of a commit: the status
---of each, then how many lines each gained and lost, in the same order.
---Neither is asked for with -z: Vim cannot tell a null from a newline.
---@param stdout string
---@return gin.DetailFile[]
local function parse_files(stdout)
  local files, counted = {}, 0
  for line in stdout:gmatch("([^\n]*)\n") do
    local status, paths = line:match("^:[^\t]* (%u)%d*\t(.*)$")
    local added, removed = line:match("^([%d-]+)\t([%d-]+)\t")
    if status then
      files[#files + 1] = {
        status = status,
        path = (quoted.take(paths:match("([^\t]*)$"))),
        added = 0,
        removed = 0,
      }
    elseif added and files[counted + 1] then
      counted = counted + 1
      -- A binary file has a dash for either.
      files[counted].added = tonumber(added) or 0
      files[counted].removed = tonumber(removed) or 0
    end
  end
  return files
end

---What `git show` with FORMAT tells of a commit.
---@param stdout string
---@return gin.CommitDetails?
function M.parse(stdout)
  local f, rest = {}, stdout
  for i = 1, #FIELDS do
    local value, after = rest:match("^(.-)\031(.*)$")
    if not value then
      return nil
    end
    f[i], rest = value, after
  end
  return {
    short = f[1],
    author = f[2],
    email = f[3],
    date = f[4],
    ago = f[5],
    refs = f[6],
    subject = f[7],
    body = f[8],
    files = parse_files(rest),
  }
end

---@param gin gin.Api
---@param root string
---@param id string
---@param done fun(details?: gin.CommitDetails)
function M.fetch(gin, root, id, done)
  gin.git({
    "show",
    "--first-parent",
    "-m",
    "--find-renames",
    "--raw",
    "--numstat",
    "--format=" .. FORMAT,
    id,
  }, { cwd = root }, function(result)
    done(result.code == 0 and M.parse(result.stdout) or nil)
  end)
end

---What is known of `id` before git tells all.
---@param host gin.Host
---@param id string
---@return gin.CommitDetails
local function known(host, id)
  local summary = commit.known(host, id)
  return {
    short = summary and summary.short or id:sub(1, 7),
    subject = summary and summary.subject or "...",
    author = summary and summary.author,
    email = summary and summary.email,
  }
end

---@param host gin.Host
---@param details gin.CommitDetails
---@param width integer
---@param glyphs gin.Glyphs
---@return gin.DetailChunk[][]
function M.lines(host, details, width, glyphs)
  local out = text.new(host, width, glyphs, LABELS)
  out:title(details.subject)
  out:field("commit", { details.short }, "GinDetailCommit")
  if details.author then
    out:field("author", { details.author, "<" .. details.email .. ">" })
  end
  if details.date then
    out:field("date", { details.date, "(" .. details.ago .. ")" })
  end
  local refs = details.refs ~= "" and details.refs or nil
  local files = details.files or {}
  -- The body before the lists, which may be long and be cut.
  local body = (details.body or ""):gsub("^\n+", ""):gsub("%s+$", "")
  if body ~= "" then
    out:blank()
    out:paragraphs(body)
    if refs or #files > 0 then
      out:blank()
    end
  end
  if refs then
    out:field("refs", { refs }, "GinDetailRef")
  end
  out:files("files", files)
  return out:lines()
end

---The `detail` of a view whose entries stand for commits.
---@type gin.ViewDetail
M.detail = {
  key = function(meta, lnum)
    local entry = meta.entries[lnum]
    return entry and entry[1] or nil
  end,
  known = function(meta, lnum)
    return { id = meta.entries[lnum][1] }
  end,
  fetch = function(gin, meta, _, key, done)
    M.fetch(gin, meta.parsed.root, key, done)
  end,
  lines = function(host, details, width, glyphs)
    return M.lines(host, details.id and known(host, details.id) or details, width, glyphs)
  end,
}

return M
