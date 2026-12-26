-- Runs every test/host/*_test.lua inside the editor that loaded this file,
-- then quits that editor, with a non-zero status when any case failed.
--
-- busted cannot run here: Vim offers no way to load it as a test runner. A
-- test file returns a list of `{ name, fn }` cases; a case fails by raising
-- an error, or by leaving an editor error message behind.

local ex = vim.cmd or vim.command

local function out(line)
  io.write(line, "\n")
  -- For a case that hangs to be the one after the last told.
  io.flush()
end

-- Keep the tests away from the user's git configuration, and from a
-- repository git was told of when it runs them, as in a hook.
local config = vim.fn.tempname()
do
  local f = assert(io.open(config, "w"))
  f:write("[user]\n\tname = Alice\n\temail = alice@example.com\n[init]\n\tdefaultBranch = main\n")
  f:close()
end
vim.fn.setenv("GIT_CONFIG_GLOBAL", config)
vim.fn.setenv("GIT_CONFIG_NOSYSTEM", "1")
for _, name in ipairs({ "GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE" }) do
  ex("unlet! $" .. name)
end

ex("filetype on")
ex("let g:gin_lua = 1")
ex("source plugin/gin_lua.vim")

-- Each case starts from one empty buffer, so what a case left open (such as
-- a gin:// buffer, which decides the worktree) does not leak into the next.
local function run_case(fn)
  ex("silent! %bwipeout!")
  ex("let v:errmsg = ''")
  local cwd = vim.fn.getcwd()
  local passed, err = xpcall(fn, debug.traceback)
  ex("cd " .. vim.fn.fnameescape(cwd))
  if not passed then
    return false, err
  end
  local errmsg = vim.fn.eval("v:errmsg")
  if errmsg ~= "" then
    return false, "the editor reported: " .. errmsg
  end
  return true
end

-- g:gin_test_files narrows what runs down to some of the files.
local pattern = vim.fn.eval("get(g:, 'gin_test_files', 'test/host/*_test.lua')")
local files = {}
for path in tostring(vim.fn.glob(pattern)):gmatch("[^\n]+") do
  files[#files + 1] = path
end
table.sort(files)

local failures = 0
local total = 0
for _, path in ipairs(files) do
  local ok, cases = pcall(dofile, path)
  if not ok then
    failures = failures + 1
    out(("ERROR %s\n  %s"):format(path, tostring(cases)))
  else
    for _, case in ipairs(cases) do
      total = total + 1
      local passed, err = run_case(case[2])
      if passed then
        out(("ok    %s: %s"):format(path, case[1]))
      else
        failures = failures + 1
        out(("FAIL  %s: %s\n  %s"):format(path, case[1], tostring(err)))
      end
    end
  end
end

out(("%d cases, %d failures"):format(total, failures))
-- `cquit 0` rather than `qall!`: Vim in Ex mode exits non-zero after any
-- error message, including ones a case expected and checked.
ex(failures == 0 and "cquit 0" or "cquit 1")
