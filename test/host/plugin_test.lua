local h = dofile("test/host/helper.lua")

return {
  {
    "every command is there in an editor that just started",
    function()
      local out = vim.fn.tempname()
      local names = "Gin GinBuffer GinStatus GinDiff GinEdit GinPatch GinLog GinShow GinBlame"
        .. " GinReflog GinBranch GinTag GinStash GinWorktree GinChaperon GinBrowse GinCd GinLcd GinTcd"
      h.editor("let g:gin_test = 1", {
        "runtime! plugin/gin*.vim",
        ("call writefile(filter(split('%s'), 'exists('':'' . v:val) != 2'), '%s')"):format(
          names,
          out
        ),
        "qall!",
      })
      h.eq("", require("gin.host").read_file(out))
    end,
  },
  {
    "gin#util tells the file and the worktree of a buffer, and reads it again",
    function()
      local dir = h.repository()
      h.write(dir .. "/a", { "one" })
      h.commit(dir, "first")
      h.ex("GinEdit a")
      h.view("edit")
      h.eq(dir .. "/a", vim.fn.eval("gin#util#expand('%')"))
      h.eq("b", vim.fn.eval("gin#util#expand('b')"))
      h.eq(dir, vim.fn.eval("gin#util#worktree()"))
      h.eq("", vim.fn.eval("gin#util#worktree('/')"))
      h.write(dir .. "/a", { "two" })
      h.git(dir, "add", "a")
      h.ex("call gin#util#reload()")
      h.eventually_lines({ "two" })
    end,
  },
  {
    "++worktree names another worktree to every command",
    function()
      local other = h.repository()
      h.write(other .. "/only", { "here" })
      h.commit(other, "other")
      local dir = h.repository()
      h.commit(dir, "this")
      h.ex("GinStatus ++worktree=" .. other)
      h.view("status")
      h.eq(other, vim.fn.eval("gin#util#worktree()"))
      h.ex("cd " .. vim.fn.fnameescape(dir))
      h.ex("enew")
      h.ex("GinEdit ++worktree=" .. other .. " only")
      h.view("edit")
      h.eq({ "here" }, h.lines())
      h.ex("enew")
      h.ex("Gin ++wait ++worktree=" .. other .. " tag made")
      h.eq("made\n", h.git(other, "tag"))
    end,
  },
}
