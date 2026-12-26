local M = {}

local ROOT = vim.fn.getcwd()

M.ex = vim.cmd or vim.command

local function show(value)
  if type(value) ~= "table" then
    return type(value) == "string" and ("%q"):format(value) or tostring(value)
  end
  local parts = {}
  for k, v in pairs(value) do
    parts[#parts + 1] = tostring(k) .. " = " .. show(v)
  end
  table.sort(parts)
  return "{ " .. table.concat(parts, ", ") .. " }"
end

local function same(a, b)
  if type(a) ~= "table" or type(b) ~= "table" then
    return a == b
  end
  for k, v in pairs(a) do
    if not same(v, b[k]) then
      return false
    end
  end
  for k in pairs(b) do
    if a[k] == nil then
      return false
    end
  end
  return true
end

function M.eq(expected, actual)
  if not same(expected, actual) then
    error(("expected %s, got %s"):format(show(expected), show(actual)), 2)
  end
end

function M.truthy(value, message)
  if not value then
    error(message or "expected a truthy value", 2)
  end
end

---Wait until `cond` holds, as vim-gin fills buffers asynchronously; fail
---with `message` (a string or a function returning one) when it never does.
function M.eventually(cond, message)
  local host = require("gin.host")
  if not host.wait(5000, cond) then
    error(type(message) == "function" and message() or message or "timed out", 2)
  end
end

---The lines of the current buffer.
function M.lines()
  return require("gin.host").list(vim.fn.getline(1, "$"))
end

---The highlight group names vim-gin placed in `bufnr`, in order: extmarks
---in Neovim, text properties in Vim.
function M.highlights(bufnr)
  local groups = {}
  if vim.api then
    local ns = vim.api.nvim_create_namespace("gin")
    for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(bufnr, ns, 0, -1, { details = true })) do
      groups[#groups + 1] = mark[4].hl_group
    end
  else
    local count = vim.fn.len(vim.fn.getbufline(bufnr, 1, "$"))
    local props = vim.fn.prop_list(1, vim.dict({ bufnr = bufnr, end_lnum = count }))
    for prop in props() do
      groups[#groups + 1] = prop.type
    end
  end
  return groups
end

---Create an empty directory and return its path with symlinks resolved.
function M.tempdir()
  local path = vim.fn.tempname()
  vim.fn.mkdir(path, "p")
  return vim.fn.resolve(path)
end

---Write `lines` to the file at `path`.
function M.write(path, lines)
  local f = assert(io.open(path, "w"))
  for _, line in ipairs(lines) do
    f:write(line, "\n")
  end
  f:close()
end

---Run git in `dir`, fail unless it succeeds, and return what it printed.
function M.git(dir, ...)
  local result = require("gin").git({ ... }, { cwd = dir })
  M.eq(0, result.code)
  return result.stdout
end

---Create a repository, make its worktree the current directory, and return
---its root.
function M.repository()
  local dir = M.tempdir()
  M.git(dir, "init", "--quiet")
  M.ex("cd " .. vim.fn.fnameescape(dir))
  return dir
end

---Commit everything in the worktree `dir` as `message`.
function M.commit(dir, message)
  M.git(dir, "add", "--all")
  M.git(dir, "commit", "--quiet", "--allow-empty", "-m", message)
end

---Wait until the current buffer is a view named `name` that has been read,
---and return its number.
function M.view(name)
  local host = require("gin.host")
  M.eventually(function()
    local meta = require("gin.view").meta(host, vim.fn.bufnr())
    return meta and meta.view == name
  end, function()
    return ("no %s view, but %s\n%s"):format(name, tostring(vim.fn.bufname("%")), M.messages())
  end)
  return vim.fn.bufnr()
end

---Wait until the current buffer holds `expected`.
function M.eventually_lines(expected)
  M.eventually(function()
    return same(expected, M.lines())
  end, function()
    return ("expected %s, got %s\n%s"):format(show(expected), show(M.lines()), M.messages())
  end)
end

---Press `keys`, with their mappings, on the line `pattern` finds first.
function M.press(pattern, keys)
  M.truthy(vim.fn.search(pattern, "cw") > 0, "no line matches " .. pattern)
  vim.fn.feedkeys(vim.fn.eval('"' .. keys:gsub("<", "\\<") .. '"'), "xt")
end

---Answer the next questions of vim-gin with `answers`, and return a function
---telling what was asked.
function M.answers(...)
  local host = require("gin.host")
  local confirm, answers, asked = host.confirm, { ... }, {}
  ---@diagnostic disable-next-line: duplicate-set-field
  host.confirm = function(prompt)
    asked[#asked + 1] = prompt
    return table.remove(answers, 1) == true
  end
  return function()
    host.confirm = confirm
    return asked
  end
end

---Run another editor like this one in the current directory, without the
---user's configuration, until it ends: `before` runs ahead of its plugins,
---then each of `commands`.
function M.editor(before, commands)
  local argv = { vim.fn.eval("v:progpath") }
  local function add(...)
    for _, word in ipairs({ ... }) do
      argv[#argv + 1] = word
    end
  end
  if vim.api then
    add("--headless")
  else
    add("-N", "-es")
  end
  add("-u", "NONE", "-i", "NONE", "-n")
  add("--cmd", "set rtp^=" .. vim.fn.fnameescape(ROOT), "--cmd", before)
  for _, command in ipairs(commands) do
    add("-c", command)
  end
  local done
  require("gin.host").run(argv, { cwd = vim.fn.getcwd() }, function()
    done = true
  end)
  M.eventually(function()
    return done
  end, "the editor did not finish")
end

---The message history.
function M.messages()
  return vim.fn.execute("messages")
end

-- Of the table in newer Lua, and a global in older.
M.unpack = rawget(table, "unpack") or unpack

return M
