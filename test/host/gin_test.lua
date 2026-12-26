local h = dofile("test/host/helper.lua")
local host = require("gin.host")

return {
  {
    "runs git in the worktree of the current buffer and echoes its output",
    function()
      local a = h.repository()
      h.repository()
      h.ex("edit " .. vim.fn.fnameescape(a .. "/file.txt"))
      h.ex("messages clear")
      h.ex("Gin ++wait rev-parse --show-toplevel")
      h.truthy(h.messages():find(a, 1, true), "expected " .. a .. " in: " .. h.messages())
    end,
  },
  {
    "passes | through to git as part of an argument",
    function()
      local dir = h.repository()
      h.commit(dir, "first")
      h.ex("messages clear")
      h.ex("Gin ++wait log --format=%s|%an")
      h.truthy(h.messages():find("first|Alice", 1, true), h.messages())
    end,
  },
  {
    "passes a quoted argument with spaces to git as one argument",
    function()
      local dir = h.repository()
      h.ex([[Gin ++wait commit --allow-empty -m "feat: add 'parser'"]])
      h.eq("feat: add 'parser'\n", h.git(dir, "log", "--format=%s"))
    end,
  },
  {
    "takes a bare % for the file of the buffer, wherever the current directory is",
    function()
      local dir = h.repository()
      vim.fn.mkdir(dir .. "/sub", "p")
      h.write(dir .. "/sub/a b.txt", { "x" })
      h.ex("edit " .. vim.fn.fnameescape(dir .. "/sub/a b.txt"))
      h.ex("cd " .. vim.fn.fnameescape(h.tempdir()))
      h.ex("Gin ++wait add %")
      h.eq("sub/a b.txt\n", h.git(dir, "ls-files"))
    end,
  },
  {
    "echoes what git reports when it fails as an error",
    function()
      h.repository()
      h.ex("messages clear")
      h.ex("Gin ++wait switch no-such-branch")
      h.truthy(h.messages():find("no-such-branch", 1, true), h.messages())
    end,
  },
  {
    "fires User GinCommandPost after git finishes",
    function()
      h.ex("let g:gin_post = 0")
      h.ex("autocmd User GinCommandPost let g:gin_post += 1")
      h.ex("Gin version")
      h.eventually(function()
        return vim.fn.eval("g:gin_post") == 1
      end, "GinCommandPost did not fire")
      h.ex("autocmd! User GinCommandPost")
    end,
  },
  {
    "completes its own ++ options",
    function()
      h.eq({ "++wait", "++worktree=" }, host.list(vim.fn.getcompletion("Gin ++w", "cmdline")))
      h.eq({}, host.list(vim.fn.getcompletion("Gin comm", "cmdline")))
    end,
  },
  {
    "shows an unknown ++ option as an error instead of running git",
    function()
      h.ex("messages clear")
      h.ex("Gin ++nope version")
      h.truthy(h.messages():find("gin: unknown option ++nope", 1, true), h.messages())
    end,
  },
}
