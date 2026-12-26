local h = dofile("test/host/helper.lua")

local ORIGINAL = { "one", "two", "three", "four", "five", "six", "seven" }

---A repository whose file a changed in its first and last lines.
local function changed()
  local dir = h.repository()
  h.write(dir .. "/a", ORIGINAL)
  h.commit(dir, "first")
  h.write(dir .. "/a", { "ONE", "two", "three", "four", "five", "six", "SEVEN" })
  h.ex("silent! only")
  return dir
end

local function staged(dir, path)
  return h.git(dir, "cat-file", "-p", ":" .. (path or "a"))
end

---Open the panes of a and wait until all three are filled.
local function patch(args)
  h.ex("GinPatch " .. (args or "a"))
  h.view("patch")
  h.eventually(function()
    local host = require("gin.host")
    return #host.lines(vim.fn.winbufnr(1)) > 0 or args ~= nil
  end, "the left pane is empty")
end

return {
  {
    ":GinEdit edits the file as it is staged, leaving the worktree alone",
    function()
      local dir = changed()
      h.ex("edit a")
      h.ex("GinEdit")
      h.view("edit")
      h.eq(ORIGINAL, h.lines())
      vim.fn.setline(2, "TWO")
      h.ex("silent w")
      h.eq(0, vim.fn.eval("&modified"))
      h.eq("one\nTWO\nthree\nfour\nfive\nsix\nseven\n", staged(dir))
      h.eq("ONE", require("gin.host").read_file(dir .. "/a"):sub(1, 3))
    end,
  },
  {
    "u goes back no further than what was staged",
    function()
      changed()
      h.ex("GinEdit a")
      h.view("edit")
      h.ex("silent normal! u")
      h.eq(ORIGINAL, h.lines())
      h.ex("silent normal! ggdd")
      h.ex("silent normal! u")
      h.eq(ORIGINAL, h.lines())
    end,
  },
  {
    ":GinEdit {commit} shows the file as it was, not to be edited",
    function()
      changed()
      h.ex("GinEdit HEAD a")
      h.view("file")
      h.eq(ORIGINAL, h.lines())
      h.eq(0, vim.fn.eval("&modifiable"))
    end,
  },
  {
    "refuses to write over what was staged since it was read",
    function()
      local dir = changed()
      h.ex("GinEdit a")
      h.view("edit")
      h.git(dir, "add", "a")
      vim.fn.setline(2, "TWO")
      h.ex("messages clear")
      h.ex("w")
      h.truthy(h.messages():find("staged otherwise", 1, true), h.messages())
      h.eq(1, vim.fn.eval("&modified"))
      h.eq("ONE\ntwo\nthree\nfour\nfive\nsix\nSEVEN\n", staged(dir))
      h.ex("let v:errmsg = ''")
      h.ex("set nomodified")
    end,
  },
  {
    "keeps the mode, the line ends and the lack of a last one",
    function()
      local dir = h.repository()
      local host = require("gin.host")
      host.write_file(dir .. "/run", "a\r\nb")
      host.set_executable(dir .. "/run", true)
      h.git(dir, "add", "run")
      h.ex("GinEdit run")
      h.view("edit")
      h.eq({ "a", "b" }, h.lines())
      vim.fn.setline(1, "A")
      h.ex("silent w")
      h.eq("A\r\nb", staged(dir, "run"))
      h.truthy(h.git(dir, "ls-files", "--stage"):find("^100755 "))
    end,
  },
  {
    ":GinPatch stages the hunk taken from the worktree, and closes",
    function()
      local dir = changed()
      h.ex("GinStatus")
      local status = h.view("status")
      h.press("a$", "gS")
      h.view("patch")
      h.eq(3, vim.fn.winnr("$"))
      h.eq(ORIGINAL, h.lines())
      h.press("^one", "dor")
      h.eq("ONE", vim.fn.getline(1))
      h.eq("seven", vim.fn.getline(7))
      h.ex("silent w")
      h.eq("ONE\ntwo\nthree\nfour\nfive\nsix\nseven\n", staged(dir))
      h.eventually(function()
        return vim.fn.bufnr() == status and vim.fn.tabpagenr("$") == 1
      end, "the panes are still there")
      h.eventually_lines({ "## main", "MM a" })
      h.eq(1, vim.fn.bufexists(dir .. "/a"))
    end,
  },
  {
    "dol takes the hunk of the commit back",
    function()
      local dir = changed()
      h.git(dir, "add", "a")
      patch()
      h.press("^SEVEN", "dol")
      h.ex("silent w")
      h.eq("ONE\ntwo\nthree\nfour\nfive\nsix\nseven\n", staged(dir))
    end,
  },
  {
    "dp in a side puts its hunk into the index",
    function()
      changed()
      patch()
      h.ex("wincmd l")
      h.press("^SEVEN", "dp")
      h.ex("wincmd h")
      h.eq({ "one", "two", "three", "four", "five", "six", "SEVEN" }, h.lines())
      h.ex("set nomodified")
    end,
  },
  {
    "stages all of a file by lines, leaving nothing behind",
    function()
      local dir = changed()
      require("gin.host").write_file(dir .. "/a", "ONE\ntwo")
      patch()
      h.press("^one", "VG<Plug>(gin-action-diffget-r)")
      h.ex("silent w")
      h.eq("M  a\n", h.git(dir, "status", "--short"))
    end,
  },
  {
    "stages part of a file git does not know yet",
    function()
      local dir = changed()
      h.write(dir .. "/new", { "x", "y" })
      patch("new")
      h.eq({ "" }, h.lines())
      h.ex("normal dor")
      h.eq({ "x", "y" }, h.lines())
      h.ex("silent 2delete")
      h.ex("silent w")
      h.eq("x\n", staged(dir, "new"))
    end,
  },
  {
    "compares with the commit named",
    function()
      local dir = changed()
      h.commit(dir, "second")
      patch("HEAD~ a")
      h.eventually(function()
        return require("gin.host").lines(vim.fn.winbufnr(1))[1] == "one"
      end, "the left pane does not show the commit")
      h.ex("tabclose!")
    end,
  },
  {
    "keeps the panes open while the file on the right is not written",
    function()
      local dir = changed()
      patch()
      h.press("^one", "dor")
      h.ex("wincmd l")
      vim.fn.setline(3, "THREE")
      h.ex("wincmd h")
      h.ex("silent w")
      require("gin.host").wait(50, function()
        return false
      end)
      h.eq(2, vim.fn.tabpagenr("$"))
      h.ex("tabclose!")
      h.ex("bwipeout! " .. vim.fn.fnameescape(dir .. "/a"))
    end,
  },
  {
    "gives the file its own dp back once the panes are gone",
    function()
      changed()
      h.ex("edit a")
      patch()
      h.press("^one", "dor")
      h.ex("silent w")
      h.eventually(function()
        return vim.fn.tabpagenr("$") == 1
      end, "the panes are still there")
      h.eq("", vim.fn.maparg("dp", "n"))
      h.eq(0, vim.fn.eval("&diff"))
      h.eq("", vim.fn.eval("&l:statusline"))
    end,
  },
  {
    "refuses a file in conflict",
    function()
      local dir = h.repository()
      h.write(dir .. "/a", { "base" })
      h.commit(dir, "base")
      h.git(dir, "checkout", "--quiet", "-b", "other")
      h.write(dir .. "/a", { "other" })
      h.commit(dir, "other")
      h.git(dir, "checkout", "--quiet", "main")
      h.write(dir .. "/a", { "main" })
      h.commit(dir, "main")
      require("gin").git({ "merge", "other" }, { cwd = dir })
      h.ex("GinEdit a")
      h.view("edit")
      h.truthy(h.lines()[1]:find("a is in conflict", 1, true))
      h.eq(0, vim.fn.eval("&modifiable"))
    end,
  },
}
