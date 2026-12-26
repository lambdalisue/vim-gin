local h = dofile("test/host/helper.lua")
local host = require("gin.host")
local gin = require("gin")

return {
  {
    "git returns what git printed when called without a callback",
    function()
      local dir = h.repository()
      local r = gin.git({ "rev-parse", "--show-toplevel" }, { cwd = dir })
      h.eq({ code = 0, stdout = dir .. "\n", stderr = "" }, r)
    end,
  },
  {
    "git hands stdin to git, as commit -F - reads it",
    function()
      local dir = h.repository()
      local text = "feat: add parser\n\nIt reads what git prints.\n"
      local argv = { "commit", "--allow-empty", "-F", "-" }
      h.eq(0, gin.git(argv, { cwd = dir, stdin = text }).code)
      h.eq(text .. "\n", h.git(dir, "log", "--format=%B"))
    end,
  },
  {
    "git calls back with the result when given a callback",
    function()
      local dir = h.repository()
      local got
      local argv = { "rev-parse", "--show-toplevel" }
      h.eq(
        nil,
        gin.git(argv, { cwd = dir }, function(r)
          got = r
        end)
      )
      host.wait(5000, function()
        return got ~= nil
      end)
      h.eq(dir .. "\n", got.stdout)
    end,
  },
  {
    "git fails rather than waiting for an editor nobody sees",
    function()
      local dir = h.repository()
      h.truthy(gin.git({ "commit", "--allow-empty" }, { cwd = dir }).code ~= 0, "git committed")
    end,
  },
  {
    "git neither echoes nor fires GinCommandPost",
    function()
      local dir = h.repository()
      h.ex("messages clear")
      h.ex("let g:gin_post = 0")
      h.ex("autocmd User GinCommandPost let g:gin_post += 1")
      gin.git({ "commit", "--allow-empty", "-m", "quiet" }, { cwd = dir })
      host.wait(300, function()
        return false
      end)
      h.ex("autocmd! User GinCommandPost")
      h.eq(0, vim.fn.eval("g:gin_post"))
      h.truthy(not h.messages():find("quiet", 1, true), "git echoed")
    end,
  },
  {
    "command echoes, fires GinCommandPost and hands back the result",
    function()
      local dir = h.repository()
      h.ex("messages clear")
      h.ex("let g:gin_post = 0")
      h.ex("autocmd User GinCommandPost let g:gin_post += 1")
      local got
      local argv = { "commit", "--allow-empty", "-m", "told" }
      gin.command(argv, { cwd = dir, wait = true }, function(r)
        got = r
      end)
      h.eq(0, got.code)
      h.truthy(h.messages():find("told", 1, true), "nothing echoed")
      host.wait(2000, function()
        return vim.fn.eval("g:gin_post") == 1
      end)
      h.ex("autocmd! User GinCommandPost")
      h.eq(1, vim.fn.eval("g:gin_post"))
    end,
  },
  {
    "root finds the worktree of a path, and nil outside one",
    function()
      local dir = h.repository()
      vim.fn.mkdir(dir .. "/sub", "p")
      h.eq(dir, gin.root(dir .. "/sub"))
      h.eq(nil, gin.root(h.tempdir()))
    end,
  },
  {
    "root finds a linked worktree and a submodule by their .git file, as git does",
    function()
      local dir = h.repository()
      h.commit(dir, "first")
      local linked = h.tempdir() .. "/linked"
      h.git(dir, "worktree", "add", "--quiet", linked)
      vim.fn.mkdir(linked .. "/sub", "p")
      h.eq(linked, gin.root(linked .. "/sub"))
      h.eq(linked .. "\n", h.git(linked .. "/sub", "rev-parse", "--show-toplevel"))
      h.git(dir, "-c", "protocol.file.allow=always", "submodule", "--quiet", "add", dir, "lib")
      h.eq(dir .. "/lib", gin.root(dir .. "/lib"))
      h.eq(dir .. "/lib\n", h.git(dir .. "/lib", "rev-parse", "--show-toplevel"))
    end,
  },
}
