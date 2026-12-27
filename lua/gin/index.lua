-- The files of the index: what the next commit takes of each, read and
-- written without touching the files of the worktree.

local texts = require("gin.text")

local M = {}

---@class gin.IndexEntry
---@field mode string
---@field oid string
---@field skipped? boolean whether the worktree has no such file on purpose, as in a sparse checkout

---@param message string
---@return gin.RunResult
local function refusal(message)
  return { code = 1, stdout = "", stderr = message .. "\n" }
end

---What `git ls-files --stage` printed of `path`: its entry, nil when the
---index has none; and why it is no text to edit, if so.
---@param stdout string
---@param path string
---@return gin.IndexEntry? entry
---@return string? refused
local function entry_of(stdout, path)
  local tag, mode, oid, stage = stdout:match("^(%a) (%d+) (%x+) (%d)\t")
  if not mode then
    return nil, nil
  elseif stage ~= "0" then
    return nil, ("gin: %s is in conflict; resolve it in the file"):format(path)
  elseif mode ~= "100644" and mode ~= "100755" then
    return nil,
      ("gin: %s is a %s, staged as a whole"):format(
        path,
        mode == "120000" and "symbolic link" or "submodule"
      )
  end
  return { mode = mode, oid = oid, skipped = tag == "S" or nil }, nil
end

---@param path string
---@return string[]
local function ls_files(path)
  return { "--literal-pathspecs", "ls-files", "-t", "--stage", "--", path }
end

---Read `path` as the object `spec` holds it, as it would be checked out.
---@param gin gin.Api
---@param root string
---@param spec string such as "HEAD:path", or ":0:path" for the index
---@param path string
---@param on_exit fun(result: gin.RunResult)
function M.cat(gin, root, spec, path, on_exit)
  gin.git({ "cat-file", "--filters", spec }, { cwd = root }, function(result)
    if result.code == 0 and result.stdout:find("\0", 1, true) then
      result = refusal(("gin: %s is a binary file"):format(path))
    end
    on_exit(result)
  end)
end

---What the object `spec` holds, as it would be checked out; nothing when
---there is no such object.
---@param gin gin.Api
---@param root string
---@param spec string as of `cat`
---@return string
function M.text(gin, root, spec)
  local result = gin.git({ "cat-file", "--filters", spec }, { cwd = root })
  return result.code == 0 and result.stdout or ""
end

---Read `path` in the index, empty when the index has no such file; the
---`entry` it was read from is told for `write` to compare with.
---@param gin gin.Api
---@param root string
---@param path string
---@param on_exit fun(result: gin.RunResult, data?: { entry?: gin.IndexEntry })
function M.read(gin, root, path, on_exit)
  gin.git(ls_files(path), { cwd = root }, function(listed)
    if listed.code ~= 0 then
      on_exit(listed)
      return
    end
    local entry, refused = entry_of(listed.stdout, path)
    if refused then
      on_exit(refusal(refused))
    elseif not entry then
      on_exit({ code = 0, stdout = "", stderr = "" }, {})
    else
      M.cat(gin, root, ":0:" .. path, path, function(result)
        on_exit(result, { entry = entry })
      end)
    end
  end)
end

---@param result gin.RunResult
---@return gin.RunResult
local function check(result)
  if result.code ~= 0 then
    error("gin: " .. result.stderr:gsub("\n+$", ""), 0)
  end
  return result
end

---The text `lines` stand for, written as the file was read. The same lines as
---the file of the worktree has end as they do there, so that taking all of
---its change leaves none behind.
---@param host gin.Host
---@param file string
---@param lines string[]
---@param ends gin.TextEnds
---@return string
---@return gin.TextEnds used
local function text_of(host, file, lines, ends)
  local there = host.read_file(file)
  ends = texts.beside(ends, there)
  for _, no_eol in ipairs({ true, false }) do
    local text =
      texts.write(lines, { eol = ends.eol, encode = ends.encode, no_eol = no_eol, bom = ends.bom })
    if there == text then
      return text, ends
    end
  end
  return texts.write(lines, ends), ends
end

---What keeps `git hash-object` from turning the line ends of `text` that
---`git add` would leave alone: it does not look at the index, where a file
---that has CRLF already goes on having it unless its attributes say it is
---text.
---@param gin gin.Api
---@param root string
---@param path string
---@param text string
---@param before? gin.IndexEntry
---@return string[] flags of git
---@return string[] options of hash-object
local function keeping_ends(gin, root, path, text, before)
  local filtered = { "--path=" .. path }
  if not before or not text:find("\r\n", 1, true) then
    return {}, filtered
  end
  local held = check(gin.git({ "cat-file", "blob", before.oid }, { cwd = root })).stdout
  if not held:find("\r\n", 1, true) then
    return {}, filtered
  end
  local told = check(gin.git({
    "check-attr",
    "-z",
    "text",
    "crlf",
    "eol",
    "filter",
    "ident",
    "working-tree-encoding",
    "--",
    path,
  }, { cwd = root })).stdout
  local words, attributes = {}, {}
  for word in told:gmatch("([^%z]+)%z") do
    words[#words + 1] = word
  end
  for i = 1, #words, 3 do
    attributes[words[i + 1]] = words[i + 2] ~= "unspecified" and words[i + 2] or nil
  end
  local text_is = attributes.text or attributes.crlf
  if text_is ~= "auto" and (text_is or attributes.eol) then
    return {}, filtered
  elseif attributes.filter or attributes.ident or attributes["working-tree-encoding"] then
    return { "-c", "core.autocrlf=false" }, filtered
  end
  return {}, { "--no-filters" }
end

---Make the index hold `lines` for `path`, unless it holds something else by
---now than `data.entry`, as it was read. No line at all, where the worktree
---has no such file either, takes the file out of the index.
---@param gin gin.Api
---@param host gin.Host
---@param root string
---@param path string
---@param lines string[]
---@param data gin.TextEnds|{ entry?: gin.IndexEntry }
function M.write(gin, host, root, path, lines, data)
  local listed = check(gin.git(ls_files(path), { cwd = root }))
  local now, refused = entry_of(listed.stdout, path)
  if refused then
    error(refused, 0)
  end
  local before = data.entry
  local same = now and before and now.oid == before.oid and now.mode == before.mode
  if not same and (now or before) then
    error(
      ("gin: %s was staged otherwise since it was read here; :edit! reads it again"):format(path),
      0
    )
  end
  local file = root .. "/" .. path
  if not before and host.is_link(file) then
    error(("gin: %s is a symbolic link, staged as a whole"):format(path), 0)
  end
  local argv, entry, written, used
  if #lines == 0 and not host.is_file(file) then
    if not before then
      return
    end
    argv = { "update-index", "--force-remove", "--", path }
  else
    local text
    text, used = text_of(host, file, lines, data)
    written = text
    local hash = {}
    local flags, options = keeping_ends(gin, root, path, text, before)
    for _, list in ipairs({ flags, { "hash-object", "-w", "--stdin" }, options }) do
      for _, word in ipairs(list) do
        hash[#hash + 1] = word
      end
    end
    local hashed = check(gin.git(hash, { cwd = root, stdin = text }))
    entry = {
      mode = before and before.mode or host.executable(file) and "100755" or "100644",
      oid = hashed.stdout:match("%x+"),
      skipped = before and before.skipped,
    }
    argv = {
      "update-index",
      "--add",
      "--cacheinfo",
      table.concat({ entry.mode, entry.oid, path }, ","),
    }
    if entry.skipped then
      for _, word in ipairs({ "--skip-worktree", "--", path }) do
        argv[#argv + 1] = word
      end
    end
  end
  local result
  gin.command(argv, { cwd = root, wait = true, silent = true }, function(r)
    result = r
  end)
  check(result)
  data.entry = entry
  if written and used then
    texts.settle(data, used, written)
  end
end

return M
