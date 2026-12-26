-- The files of the index: what the next commit takes of each, read and
-- written without touching the files of the worktree.

local M = {}

---@class gin.IndexEntry
---@field mode string
---@field oid string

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
  local mode, oid, stage = stdout:match("^(%d+) (%x+) (%d)\t")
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
  return { mode = mode, oid = oid }, nil
end

---@param path string
---@return string[]
local function ls_files(path)
  return { "--literal-pathspecs", "ls-files", "--stage", "--", path }
end

---Read `path` as the object `spec` holds it, as it would be checked out.
---@param gin gin.Api
---@param root string
---@param spec string such as "HEAD:path", or ":path" for the index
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
      M.cat(gin, root, ":" .. path, path, function(result)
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

---The text `lines` stand for, ended as the file was read.
---@param lines string[]
---@param ends { no_eol?: boolean, crlf?: boolean }
---@return string
function M.text(lines, ends)
  if #lines == 0 then
    return ""
  end
  local eol = ends.crlf and "\r\n" or "\n"
  return table.concat(lines, eol) .. (ends.no_eol and "" or eol)
end

---The text `lines` stand for, as above. The same lines as
---the file of the worktree has end as they do there, so that taking all of
---its change leaves none behind.
---@param host gin.Host
---@param file string
---@param lines string[]
---@param ends { no_eol?: boolean, crlf?: boolean }
---@return string
local function text_of(host, file, lines, ends)
  local there = host.read_file(file)
  for _, no_eol in ipairs({ true, false }) do
    local text = M.text(lines, { crlf = ends.crlf, no_eol = no_eol })
    if there == text then
      return text
    end
  end
  return M.text(lines, ends)
end

---Make the index hold `lines` for `path`, unless it holds something else by
---now than `data.entry`, as it was read. No line at all, where the worktree
---has no such file either, takes the file out of the index.
---@param gin gin.Api
---@param host gin.Host
---@param root string
---@param path string
---@param lines string[]
---@param data { entry?: gin.IndexEntry, no_eol?: boolean, crlf?: boolean }
function M.write(gin, host, root, path, lines, data)
  local listed = check(gin.git(ls_files(path), { cwd = root }))
  local now, refused = entry_of(listed.stdout, path)
  if refused then
    error(refused, 0)
  end
  local before = data.entry
  if (now and now.oid) ~= (before and before.oid) then
    error(
      ("gin: %s was staged otherwise since it was read here; :edit! reads it again"):format(path),
      0
    )
  end
  local file = root .. "/" .. path
  if not before and host.is_link(file) then
    error(("gin: %s is a symbolic link, staged as a whole"):format(path), 0)
  end
  local argv, entry
  if #lines == 0 and not host.is_file(file) then
    if not before then
      return
    end
    argv = { "update-index", "--force-remove", "--", path }
  else
    local hashed = check(gin.git({ "hash-object", "-w", "--stdin", "--path=" .. path }, {
      cwd = root,
      stdin = text_of(host, file, lines, data),
    }))
    entry = {
      mode = before and before.mode or host.executable(file) and "100755" or "100644",
      oid = hashed.stdout:match("%x+"),
    }
    argv = {
      "update-index",
      "--add",
      "--cacheinfo",
      table.concat({ entry.mode, entry.oid, path }, ","),
    }
  end
  local result
  gin.command(argv, { cwd = root, wait = true, silent = true }, function(r)
    result = r
  end)
  check(result)
  data.entry = entry
end

return M
