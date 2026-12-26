local h = dofile("test/host/helper.lua")
local host = require("gin.host")

---Wait for the buffer of an edit of a file named `name` to be current.
local function await_edit(name)
  h.eventually(function()
    local current = tostring(vim.fn.bufname("%"))
    return current:find("view=editor", 1, true)
      and current:find(name, 1, true)
      and vim.fn.eval("&buftype") == "acwrite"
  end, function()
    return "no edit of " .. name .. " in: " .. vim.fn.bufname("%") .. h.messages()
  end)
end

---Run a git command from another buffer than the one of the last edit, and
---wait until it asks for an edit of a file named `name`.
local function gin(args, name)
  h.ex("messages clear")
  h.ex("Gin ++wait " .. args)
  await_edit(name)
end

local function windows()
  return vim.fn.winnr("$")
end

local function gone()
  h.eventually(function()
    return not tostring(vim.fn.execute("ls!")):find("view=editor", 1, true)
  end, "the buffer of the edit is still there")
end

local function subjects(dir)
  return h.git(dir, "log", "--format=%s", "--reverse")
end

local function eventually_subjects(dir, expected)
  h.eventually(function()
    return subjects(dir) == expected
  end, function()
    return "commits: " .. subjects(dir) .. h.messages()
  end)
end

---Wait until no git is running, and check what it said meanwhile.
local function finished(text)
  h.eventually(function()
    return h.messages():find(text, 1, true)
  end, function()
    return "expected " .. text .. " in: " .. h.messages()
  end)
end

local function repository()
  local dir = h.repository()
  h.commit(dir, "first")
  return dir
end

---Run `args` in another editor, which then runs `last`, and check that git
---gave up with it and committed nothing.
local function gives_up_with_editor(last)
  local dir = repository()
  local ended = dir .. "/ended"
  h.git(dir, "config", "alias.watched", "!git commit --allow-empty; : >" .. ended)
  h.editor("let g:gin_test = 1", {
    "source " .. vim.fn.fnameescape(vim.fn.eval("g:gin_test_root")) .. "/plugin/gin.vim",
    "Gin ++wait watched",
    last,
  })
  h.eventually(function()
    return host.is_file(ended)
  end, "git still waits")
  h.eq("first\n", subjects(dir))
end

h.ex("let g:gin_test_root = getcwd()")

return {
  {
    "commits with the message written with :w, and closes its window",
    function()
      local dir = repository()
      gin("commit --allow-empty", "COMMIT_EDITMSG")
      h.eq("gitcommit", vim.fn.eval("&filetype"))
      h.eq(2, windows())
      vim.fn.setline(1, "second")
      h.ex("write")
      eventually_subjects(dir, "first\nsecond\n")
      gone()
      h.eq(1, windows())
    end,
  },
  {
    "commits with :wq, closing no other window",
    function()
      local dir = repository()
      h.ex("split")
      gin("commit --allow-empty", "COMMIT_EDITMSG")
      vim.fn.setline(1, "second")
      h.ex("wq")
      eventually_subjects(dir, "first\nsecond\n")
      gone()
      h.eq(2, windows())
    end,
  },
  {
    "gives the commit up with :q and :bwipeout, telling no error",
    function()
      local dir = repository()
      for _, close in ipairs({ "quit", "bwipeout", "quit!" }) do
        gin("commit --allow-empty", "COMMIT_EDITMSG")
        if close == "quit!" then
          vim.fn.setline(1, "not wanted")
        end
        h.ex(close)
        h.eventually(function()
          return next(require("gin.bridge").running(host)) == nil
        end, "git still runs")
        h.eq("first\n", subjects(dir))
        h.truthy(not h.messages():find("editor", 1, true), h.messages())
      end
    end,
  },
  {
    "keeps the edit when the buffer is read again with :edit!",
    function()
      local dir = repository()
      gin("commit --allow-empty", "COMMIT_EDITMSG")
      vim.fn.setline(1, "scratch")
      h.ex("edit!")
      h.eq("", h.lines()[1])
      vim.fn.setline(1, "second")
      h.ex("write")
      eventually_subjects(dir, "first\nsecond\n")
    end,
  },
  {
    "brings the message back after a hook refused it",
    function()
      local dir = repository()
      local hook = dir .. "/.git/hooks/commit-msg"
      vim.fn.mkdir(dir .. "/.git/hooks", "p")
      h.write(hook, { "#!/bin/sh", "echo the hook refused >&2", "exit 1" })
      host.set_executable(hook, true)
      gin("commit --allow-empty", "COMMIT_EDITMSG")
      vim.fn.setline(1, "second")
      h.ex("write")
      finished("the hook refused")
      vim.fn.eval("execute('let v:errmsg = \"\"')")
      gone()
      host.set_executable(hook, false)
      gin("commit --allow-empty", "COMMIT_EDITMSG")
      h.eq("second", h.lines()[1])
      h.eq("", h.lines()[2])
      h.ex("write")
      eventually_subjects(dir, "first\nsecond\n")
    end,
  },
  {
    "carries an interactive rebase through every file git asks for",
    function()
      local dir = repository()
      h.commit(dir, "second")
      h.commit(dir, "third")
      gin("rebase --interactive HEAD~2", "git-rebase-todo")
      h.eq("gitrebase", vim.fn.eval("&filetype"))
      h.eq("pick", h.lines()[1]:match("^%S+"))
      h.ex("1substitute/^pick/reword/")
      h.ex("write")
      await_edit("COMMIT_EDITMSG")
      h.eq("second", h.lines()[1])
      vim.fn.setline(1, "reworded")
      h.ex("write")
      eventually_subjects(dir, "first\nreworded\nthird\n")
    end,
  },
  {
    "leaves the history as it was when the list of a rebase is given up",
    function()
      local dir = repository()
      h.commit(dir, "second")
      gin("rebase -i HEAD~1", "git-rebase-todo")
      h.ex("quit")
      h.eventually(function()
        return next(require("gin.bridge").running(host)) == nil
      end, "git still runs")
      h.eq("first\nsecond\n", subjects(dir))
      h.eq(0, vim.fn.isdirectory(dir .. "/.git/rebase-merge"))
    end,
  },
  {
    "answers a password prompt of git",
    function()
      local dir = repository()
      local input, secret = host.input, host.secret
      host.input = function()
        return "a b"
      end
      host.secret = function(prompt)
        h.truthy(prompt:find("Password for 'https://a%20b@example.com'", 1, true), prompt)
        return [[p'"\ $x]]
      end
      -- Nothing is contacted: `credential fill` only asks.
      h.git(dir, "config", "credential.helper", "")
      local result
      require("gin").command(
        { "credential", "fill" },
        { stdin = "protocol=https\nhost=example.com\n\n", silent = true },
        function(r)
          result = r
        end
      )
      h.eventually(function()
        return result
      end, "git still waits")
      host.input, host.secret = input, secret
      h.eq(0, result.code)
      h.truthy(result.stdout:find("username=a b\npassword=p'\"\\ $x\n", 1, true), result.stdout)
    end,
  },
  {
    "makes git give up when the editor exits",
    function()
      gives_up_with_editor("qall!")
    end,
  },
  {
    "makes git give up when the editor is killed",
    function()
      gives_up_with_editor("call system('kill -9 ' . getpid())")
    end,
  },
  {
    "tells of a git waited for as the editor exits",
    function()
      local dir = repository()
      h.editor("let g:gin_test = 1", {
        "source " .. vim.fn.fnameescape(vim.fn.eval("g:gin_test_root")) .. "/plugin/gin.vim",
        "autocmd VimLeavePre * Gin ++wait tag one",
        "autocmd VimLeavePre * Gin ++wait tag two",
        "qall!",
      })
      h.eq("one\ntwo\n", h.git(dir, "tag"))
    end,
  },
  {
    "lets a commit finish when the editor exits right after writing its message",
    function()
      local dir = repository()
      vim.fn.mkdir(dir .. "/.git/hooks", "p")
      local hook = dir .. "/.git/hooks/commit-msg"
      h.write(hook, { "#!/bin/sh", "sleep 1" })
      host.set_executable(hook, true)
      h.editor("let g:gin_test = 1", {
        "source " .. vim.fn.fnameescape(vim.fn.eval("g:gin_test_root")) .. "/plugin/gin.vim",
        "Gin ++wait commit --allow-empty",
        "call setline(1, 'second')",
        "write",
        "qall!",
      })
      h.eq("first\nsecond\n", subjects(dir))
    end,
  },
}
