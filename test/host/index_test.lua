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
  {
    "refuses as well when only the mode was staged otherwise",
    function()
      local dir = h.repository()
      h.write(dir .. "/a", ORIGINAL)
      h.commit(dir, "first")
      h.ex("GinEdit a")
      h.view("edit")
      h.git(dir, "update-index", "--chmod=+x", "a")
      vim.fn.setline(2, "TWO")
      h.ex("messages clear")
      h.ex("w")
      h.truthy(h.messages():find("staged otherwise", 1, true), h.messages())
      h.truthy(h.git(dir, "ls-files", "--stage"):find("^100755 "))
      h.ex("let v:errmsg = ''")
      h.ex("set nomodified")
    end,
  },
  {
    "a file left out of a sparse checkout stays left out",
    function()
      local dir = h.repository()
      vim.fn.mkdir(dir .. "/in")
      vim.fn.mkdir(dir .. "/out")
      h.write(dir .. "/in/f", { "f" })
      h.write(dir .. "/out/f", { "f" })
      h.commit(dir, "first")
      h.git(dir, "sparse-checkout", "set", "in")
      h.ex("GinEdit out/f")
      h.view("edit")
      vim.fn.setline(1, "F")
      h.ex("silent w")
      h.eq("F\n", staged(dir, "out/f"))
      h.eq("M  out/f\n", h.git(dir, "status", "--short"))
    end,
  },
  {
    "keeps the line ends git add would keep, however git is set to turn them",
    function()
      for _, attributes in ipairs({ "", "* text=auto\n" }) do
        local dir = h.repository()
        local host = require("gin.host")
        host.write_file(dir .. "/a", "a\r\nb\r\nc\r\n")
        h.commit(dir, "first")
        h.git(dir, "config", "core.autocrlf", "true")
        host.write_file(dir .. "/.gitattributes", attributes)
        h.ex("GinEdit a")
        h.view("edit")
        vim.fn.setline(1, "A")
        h.ex("silent w")
        h.eq("A\r\nb\r\nc\r\n", staged(dir))
        h.ex("bwipeout")
      end
      local dir = h.repository()
      h.write(dir .. "/a", { "a", "b" })
      h.commit(dir, "first")
      h.git(dir, "config", "core.autocrlf", "true")
      h.ex("GinEdit a")
      h.view("edit")
      vim.fn.setline(1, "A")
      h.ex("silent w")
      h.eq("A\nb\n", staged(dir))
    end,
  },
  {
    "takes a name for a file, not for a stage of the index",
    function()
      local dir = h.repository()
      h.write(dir .. "/1:x", { "one" })
      h.commit(dir, "first")
      h.ex("GinEdit 1:x")
      h.view("edit")
      h.eq({ "one" }, h.lines())
    end,
  },
  {
    "finds a file by its name in the current directory, in the index or a commit too",
    function()
      local dir = h.repository()
      vim.fn.mkdir(dir .. "/sub")
      h.write(dir .. "/sub/gone", { "gone" })
      h.commit(dir, "first")
      h.ex("silent! only")
      vim.fn.delete(dir .. "/sub/gone")
      h.ex("cd sub")
      h.ex("GinEdit gone")
      h.view("edit")
      h.eq({ "gone" }, h.lines())
      h.ex("GinEdit HEAD gone")
      h.view("file")
      h.eq({ "gone" }, h.lines())
      h.ex("messages clear")
      h.ex("GinEdit .")
      h.truthy(h.messages():find("is a directory", 1, true), h.messages())
      h.ex("cd " .. vim.fn.fnameescape(dir))
    end,
  },
  {
    "refuses to compare with a commit git does not know",
    function()
      changed()
      h.ex("messages clear")
      h.ex("GinPatch nowhere a")
      h.truthy(h.messages():find("nowhere names no commit", 1, true), h.messages())
      h.eq(1, vim.fn.winnr("$"))
    end,
  },
  {
    ":GinEdit refuses a binary file, and leaves it to a filter to take line ends",
    function()
      local dir = h.repository()
      require("gin.host").write_file(dir .. "/bin", "a\0b\n")
      require("gin.host").write_file(dir .. "/a", "one\r\ntwo\r\n")
      h.commit(dir, "first")
      h.write(dir .. "/.gitattributes", { "a filter=upper" })
      h.git(dir, "config", "filter.upper.clean", "tr a-z A-Z")
      h.ex("silent! only")
      h.ex("enew!")
      h.ex("GinEdit bin")
      h.eventually(function()
        return h.lines()[1]:find("binary file", 1, true) ~= nil
      end, function()
        return table.concat(h.lines(), "|")
      end)
      h.ex("enew!")
      h.ex("GinEdit a")
      h.view("edit")
      vim.fn.setline(1, "three")
      h.ex("silent w")
      h.eq("THREE\r\nTWO\r\n", h.git(dir, "cat-file", "-p", ":a"))
    end,
  },
  {
    ":GinEdit {commit} shows a file that is a directory by now",
    function()
      local dir = h.repository()
      h.write(dir .. "/config", { "old" })
      h.commit(dir, "file")
      vim.fn.delete(dir .. "/config")
      vim.fn.mkdir(dir .. "/config")
      h.write(dir .. "/config/new", { "new" })
      h.commit(dir, "directory")
      h.ex("silent! only")
      h.ex("enew!")
      h.ex("GinEdit HEAD^ config")
      h.view("file")
      h.eventually_lines({ "old" })
      for _, command in ipairs({ "GinEdit HEAD config", "GinPatch HEAD^ config" }) do
        local echo
        local host = require("gin.host")
        local before = host.echo
        ---@diagnostic disable-next-line: duplicate-set-field
        host.echo = function(message)
          echo = message
        end
        h.ex(command)
        host.echo = before
        h.eq("gin: config is a directory", echo)
      end
    end,
  },
}
