local h = dofile("test/host/helper.lua")

---A repository of the commits one, two and three, each adding a line to a.
local function repository()
  local dir = h.repository()
  local lines = {}
  for _, name in ipairs({ "one", "two", "three" }) do
    lines[#lines + 1] = name
    h.write(dir .. "/a.lua", lines)
    h.commit(dir, name)
  end
  h.ex("silent! only")
  return dir
end

local function rev(dir, name)
  return (h.git(dir, "rev-parse", name):gsub("\n", ""))
end

local function open(command, view)
  h.ex(command)
  return h.view(view)
end

local function head(dir)
  return (h.git(dir, "log", "-1", "--format=%s"):gsub("\n", ""))
end

local function eventually_head(dir, expected)
  h.eventually(function()
    return head(dir) == expected
  end, function()
    return "HEAD is " .. head(dir) .. h.messages()
  end)
end

---The virtual text before line `lnum`.
local function before(lnum)
  local found = ""
  if vim.api then
    for name, ns in pairs(vim.api.nvim_get_namespaces()) do
      if name:find("^gin") then
        local at = { lnum - 1, 0 }
        for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(0, ns, at, at, { details = true })) do
          for _, chunk in ipairs(mark[4].virt_text or {}) do
            found = found .. chunk[1]
          end
        end
      end
    end
  else
    for prop in vim.fn.prop_list(lnum)() do
      found = found .. (prop.text or "")
    end
  end
  return found
end

return {
  {
    "the log shows the user's own format, and <CR> leads to the commit",
    function()
      local dir = repository()
      h.git(dir, "config", "format.pretty", "%<|(8)%s|%n  by %an")
      h.git(dir, "config", "user.name", "Me")
      open("GinLog -2", "log")
      h.eq("three   |", h.lines()[1])
      h.eq("two     |", h.lines()[3])
      h.eq(4, #h.lines())
      vim.fn.cursor(4, 1)
      h.press("two", "j<CR>")
      h.view("show")
      h.truthy(tostring(vim.fn.bufname("%")):find(rev(dir, "HEAD~"), 1, true))
    end,
  },
  {
    "the log is a graph of one line for each commit where no format is named",
    function()
      local dir = repository()
      h.git(dir, "switch", "--quiet", "--create", "side", "HEAD~")
      h.git(dir, "commit", "--quiet", "--allow-empty", "-m", "four")
      h.git(dir, "merge", "--quiet", "--no-edit", "main")
      local function eventually(expected, shown)
        h.eventually(function()
          return shown() == expected
        end, function()
          return "expected:\n" .. expected .. "\nshown:\n" .. shown()
        end)
      end
      local function shows(args, expected)
        open("GinLog! " .. args, "log")
        eventually(expected, function()
          return (table.concat(h.lines(), "\n"):gsub("%f[%x]%x%x%x%x%x%x%x+", "ID"))
        end)
      end
      local function graph(refs, main)
        return table.concat({
          "○─╮ ID" .. refs .. " Merge branch 'main' into side",
          "│ ● ID" .. main .. " three",
          "● │ ID four",
          "●─╯ ID two",
          "● ID one",
        }, "\n")
      end
      shows("", graph(" (HEAD -> side)", " (main)"))
      shows("--graph --oneline", graph(" (HEAD -> side)", " (main)"))
      shows("--no-decorate", graph("", ""))
      shows("-- a.lua", "● ID (main) three\n● ID two\n● ID one")
      shows("-1 --name-only main", "● ID (main) three\n  \n  a.lua")
      shows("--left-right --left-only main...side~", "< ID (main) three")
      shows("--left-right --right-only main...side~", "> ID four")
      shows("--cherry-mark --left-only main...side~", "● ID (main) three")
      shows("--decorate=off", graph("", ""))
      for _, value in ipairs({ "False", "", "00" }) do
        h.git(dir, "config", "log.decorate", value)
        shows("", graph("", ""))
      end

      local function shows_as_git(args, expected)
        open("GinLog! " .. args, "log")
        eventually((h.git(dir, "log", h.unpack(expected)):gsub("\n$", "")), function()
          return table.concat(h.lines(), "\n")
        end)
      end
      shows_as_git("-m --stat", { "--graph", "--oneline", "-m", "--stat" })
      shows_as_git("--no-graph", { "--oneline" })
      shows_as_git("--oneline", { "--oneline" })
      -- git draws no graph with these.
      shows_as_git("--reverse", { "--oneline", "--reverse" })
      shows_as_git("--no-walk main side", { "--oneline", "--no-walk", "main", "side" })
      shows_as_git("-g", { "--oneline", "-g" })
      shows_as_git("--pretty=medium", { "--pretty=medium" })
      shows_as_git("--source main", { "--graph", "--oneline", "--source", "main" })
      shows_as_git("--graph --format=%s", { "--graph", "--format=%s" })
      h.git(dir, "config", "format.pretty", "short")
      shows_as_git("", { "--pretty=short" })
      h.git(dir, "config", "--unset", "format.pretty")
      h.git(dir, "notes", "add", "-m", "noted", "main")
      shows_as_git("--notes", { "--graph", "--oneline", "--notes" })
      h.ex("let g:gin_glyph_preset = 'ascii'")
      local ok, err = pcall(shows_as_git, "", { "--graph", "--oneline" })
      h.ex("unlet g:gin_glyph_preset")
      assert(ok, err)
    end,
  },
  {
    "the log tells what git finds with --check, and leads to its commit",
    function()
      local dir = repository()
      h.write(dir .. "/a.lua", { "blank ahead " })
      h.commit(dir, "four")
      open("GinLog --check -1", "log")
      h.truthy(h.lines()[1]:find("^● %x+ .*four$"), h.lines()[1])
      h.press("four$", "<CR>")
      h.view("show")
    end,
  },
  {
    "the log leads to a commit from the graph and from any built-in format",
    function()
      local dir = repository()
      for _, args in ipairs({ "", "--oneline", "--graph --oneline", "--graph", "--format=raw" }) do
        open("GinLog " .. args, "log")
        h.press("two", "<S-CR>")
        h.view("diff")
        h.truthy(
          tostring(vim.fn.bufname("%")):find("#" .. rev(dir, "HEAD~") .. "^ ", 1, true),
          args .. " led to " .. tostring(vim.fn.bufname("%"))
        )
      end
    end,
  },
  {
    "the log names the branches of a commit, as in a terminal, unless told not to",
    function()
      local dir = repository()
      h.git(dir, "branch", "-M", "main")
      open("GinLog -1 --oneline", "log")
      h.truthy(h.lines()[1]:find("(HEAD -> main) three", 1, true), h.lines()[1])
      h.git(dir, "config", "log.decorate", "false")
      open("GinLog! -1 --oneline", "log")
      h.eventually(function()
        return h.lines()[1]:find("%x three$") ~= nil
      end)
    end,
  },
  {
    "x selects a commit, which gd compares with another",
    function()
      local dir = repository()
      open("GinLog --oneline", "log")
      h.press("one$", "x")
      h.press("three$", "gd")
      h.view("diff")
      h.press("^+three", "<CR>")
      h.view("file")
      h.eq({ "one", "two", "three" }, h.lines())
      open("GinLog --oneline", "log")
      h.press("one$", "X")
      h.eq({}, require("gin.selection").list(require("gin.host"), dir))
    end,
  },
  {
    "the log switches, makes and moves branches",
    function()
      local dir = repository()
      h.git(dir, "branch", "-M", "main")
      local host = require("gin.host")
      local input = host.input
      local answers = { "topic", "main" }
      ---@diagnostic disable-next-line: duplicate-set-field
      host.input = function()
        return table.remove(answers, 1)
      end
      open("GinLog --all --oneline", "log")
      h.press("two$", "o")
      h.eventually(function()
        return h.git(dir, "branch", "--show-current") == "topic\n"
      end, h.messages)
      eventually_head(dir, "two")
      h.press("one$", "gB")
      h.eventually(function()
        return rev(dir, "main") == rev(dir, "topic~")
      end, h.messages)
      host.input = input
      h.press("one$", "i")
      h.eventually(function()
        return h.git(dir, "branch", "--show-current") == "main\n"
      end, h.messages)
    end,
  },
  {
    "p puts the selected commit on HEAD, leaving none selected",
    function()
      local dir = repository()
      h.git(dir, "switch", "--quiet", "--detach", "HEAD~")
      open("GinLog --oneline --branches", "log")
      h.press("three$", "x")
      h.press("two$", "p")
      eventually_head(dir, "three")
      h.eventually(function()
        return #require("gin.selection").list(require("gin.host"), dir) == 0
      end)
    end,
  },
  {
    "reset:hard asks before it loses what is not committed",
    function()
      local dir = repository()
      h.write(dir .. "/a.lua", { "lost" })
      local asked = h.answers(false, true)
      open("GinLog --oneline", "log")
      vim.fn.search("two$", "cw")
      local function reset()
        require("gin.action").run(
          require("gin"),
          require("gin.host"),
          vim.fn.bufnr(),
          "reset:hard",
          vim.fn.line("."),
          vim.fn.line(".")
        )
      end
      reset()
      h.eq("three", head(dir))
      reset()
      eventually_head(dir, "two")
      h.eq(2, #asked())
      h.eventually(function()
        return h.git(dir, "status", "--short") == ""
      end)
    end,
  },
  {
    "a commit leads to the lines it changed, and to its parent and child",
    function()
      local dir = repository()
      open("GinShow HEAD~", "show")
      h.press("^+two", "<CR>")
      h.view("file")
      h.eq({ "one", "two" }, h.lines())
      h.eq(2, vim.fn.line("."))
      open("GinShow HEAD~", "show")
      h.press("^+two", "gp")
      h.eventually(function()
        return vim.fn.search("^+one", "cnw") > 0
      end, h.messages)
      h.eventually(function()
        return vim.fn.getline(".") == "+one"
      end, function()
        return vim.fn.getline(".") .. table.concat(h.lines(), "|") .. h.messages()
      end)
      h.press("^+one", "gc")
      h.eventually(function()
        return vim.fn.search("^+two", "cnw") > 0
      end)
      h.truthy(tostring(vim.fn.bufname("%")):find(rev(dir, "HEAD~"), 1, true))
    end,
  },
  {
    "blame tells the summary of a commit once for each run of its lines",
    function()
      local dir = h.repository()
      h.git(dir, "config", "user.name", "Me")
      h.write(dir .. "/a.lua", { "one", "two\r", "three" })
      h.commit(dir, "first")
      h.write(dir .. "/a.lua", { "one", "two\r", "three", "four" })
      h.ex("silent! only")
      open("GinBlame a.lua", "blame")
      h.eq({ "one", "two", "three", "four" }, h.lines())
      local function told(lnum)
        local meta = require("gin.view").meta(require("gin.host"), vim.fn.bufnr())
        local text = ""
        for _, chunk in ipairs(assert(meta).data.annotations[lnum]) do
          text = text .. chunk.text
        end
        return text
      end
      h.truthy(told(1):find("^%d+ seconds? ago +Me  first +1 ╭$"), told(1))
      h.truthy(told(2):find("^ +2 │$"), told(2))
      h.truthy(told(3):find("^ +3 ╰$"), told(3))
      h.truthy(told(4):find("^Not committed yet +4 ─$"), told(4))
      h.truthy(before(4):find("Not committed yet", 1, true), before(4))
      h.press("^two", "<CR>")
      h.view("show")

      h.git(dir, "config", "i18n.logOutputEncoding", "ISO-8859-1")
      h.git(dir, "commit", "--quiet", "-a", "-m", "résumé")
      h.write(dir .. "/a.lua", { "one", "two\r", "three", "four", "five" })
      h.git(dir, "commit", "--quiet", "-a", "-m", "last")
      open("GinBlame HEAD^! a.lua", "blame")
      h.truthy(told(1):find("^%^%d+ seconds? ago +Me  résumé +1 ╭$"), told(1))
      h.truthy(told(4):find("^ +4 ╰$"), told(4))
      h.truthy(told(5):find("^%d+ seconds? ago +Me  last +5 ─$"), told(5))

      h.git(dir, "config", "blame.date", "short")
      open("GinBlame! a.lua", "blame")
      h.eventually(function()
        return told(2):find("%(Me +%d+%-%d+%-%d+ 2%)") ~= nil
      end, function()
        return told(2)
      end)
    end,
  },
  {
    "blame shows the file, and who wrote each line before it",
    function()
      local dir = repository()
      h.write(dir .. "/a.lua", { "one", "two", "three", "four" })
      h.ex("edit a.lua")
      vim.fn.cursor(2, 1)
      open("GinBlame -s", "blame")
      h.eq({ "one", "two", "three", "four" }, h.lines())
      h.eq(2, vim.fn.line("."))
      h.eq("lua", vim.fn.getbufvar("%", "&filetype"))
      h.truthy(before(2):find(rev(dir, "HEAD~"):sub(1, 7), 1, true), before(2))
      h.truthy(before(4):find("00000000", 1, true), before(4))
      h.press("^two", "<CR>")
      h.view("show")
      h.truthy(tostring(vim.fn.bufname("%")):find(rev(dir, "HEAD~"), 1, true))
    end,
  },
  {
    "<S-CR> goes back past the commit that wrote the line, following it",
    function()
      local dir = h.repository()
      h.write(dir .. "/old name", { "x", "target", "a", "b", "c", "d", "e" })
      h.commit(dir, "first")
      vim.fn.rename(dir .. "/old name", dir .. "/new")
      h.write(dir .. "/new", { "0", "1", "x", "Target", "a", "b", "c", "d", "e" })
      h.commit(dir, "second")
      h.ex("silent! only")
      open("GinBlame HEAD new", "blame")
      h.press("^Target", "<S-CR>")
      h.eventually(function()
        return vim.fn.getline(".") == "target"
      end, h.messages)
    end,
  },
  {
    "the reflog leads back to a commit no branch has any more",
    function()
      local dir = repository()
      local lost = rev(dir, "HEAD")
      h.git(dir, "reset", "--quiet", "--hard", "HEAD~2")
      open("GinReflog", "reflog")
      h.eq(4, #h.lines())
      h.press("three$", "<CR>")
      h.view("show")
      h.truthy(tostring(vim.fn.bufname("%")):find(lost, 1, true))
    end,
  },
  {
    "says what git says of a commit there is none of",
    function()
      repository()
      open("GinLog nowhere", "log")
      h.truthy(h.lines()[1]:find("^fatal: "), h.lines()[1])
    end,
  },
  {
    "the components follow the worktree, and draw the statusline again",
    function()
      local dir = repository()
      h.git(dir, "branch", "-M", "main")
      h.ex("enew")
      h.eventually(function()
        return vim.fn.eval("gin#component#get('branch')") == "main"
      end)
      h.eq("main", vim.fn.eval("gin#component#branch#ascii()"))
      h.eq("", vim.fn.eval("gin#component#traffic#unicode()"))
      h.eq(dir, vim.fn.eval("gin#component#worktree#full()"))
      h.ex("Gin switch --quiet --create topic")
      h.eventually(function()
        return vim.fn.eval("gin#component#get('branch')") == "topic"
      end)
    end,
  },
  {
    "the statusline tells the commit under the cursor",
    function()
      local dir = repository()
      open("GinLog --oneline", "log")
      local function drawn()
        return vim.fn.luaeval('require("gin.host.entry").statusline(_A, true)', vim.fn.win_getid())
      end
      vim.fn.cursor(2, 1)
      drawn()
      h.eventually(function()
        return drawn():find("two", 1, true) and drawn():find(rev(dir, "HEAD~"):sub(1, 7), 1, true)
      end, drawn)
    end,
  },
  {
    "every line of a log with diffs leads to its own commit",
    function()
      local dir = repository()
      local other = rev(dir, "HEAD~")
      h.write(dir .. "/a.lua", { other, "- " .. other:sub(1, 7) .. " fix", "one" })
      h.commit(dir, "listing")
      local id = rev(dir, "HEAD")
      for _, args in ipairs({
        "--oneline -p",
        "--graph --oneline -p",
        "--pretty=oneline -p",
        "--graph -p",
        "-p",
        "--format=%h -p",
      }) do
        open("GinLog -1 " .. args, "log")
        h.truthy(vim.fn.search("^[| ]*+" .. other, "cnw") > 0, args)
        local meta = assert(require("gin.view").meta(require("gin.host"), vim.fn.bufnr()))
        for lnum, entry in ipairs(meta.entries) do
          h.eq(id, entry and entry[1] or args .. " " .. lnum)
        end
      end
    end,
  },
  {
    "the graph of a format that ends with a body is the one git draws",
    function()
      local dir = repository()
      h.git(dir, "commit", "--quiet", "--amend", "-m", "three", "-m", "body")
      open("GinLog --graph --format='format:%s%n%b' --stat", "log")
      local drawn = h.git(dir, "log", "--graph", "--format=format:%s%n%b", "--stat")
      h.eq((drawn:gsub("\n$", "")), table.concat(h.lines(), "\n"))
    end,
  },
  {
    "blame of some lines counts them as the file does",
    function()
      local dir = h.repository()
      local lines = {}
      for i = 1, 30 do
        lines[i] = "line " .. i
      end
      h.write(dir .. "/a", lines)
      h.commit(dir, "first")
      lines[21] = "changed"
      table.insert(lines, 1, "zero")
      h.write(dir .. "/a", lines)
      h.commit(dir, "second")
      h.ex("silent! only")
      h.ex("edit a")
      vim.fn.cursor(23, 1)
      open("GinBlame -L 21,25", "blame")
      h.eq(5, #h.lines())
      h.eq("line 22", vim.fn.getline("."))
      h.press("line 22", "gf")
      h.eq(23, vim.fn.line("."))
      open("GinBlame HEAD -L 21,25 a", "blame")
      h.press("^changed", "gp")
      h.eventually(function()
        return vim.fn.getline(".") == "line 21"
      end, h.messages)
    end,
  },
  {
    "a branch named like a tag is still known by its name",
    function()
      local dir = repository()
      h.git(dir, "branch", "-M", "main")
      h.git(dir, "branch", "topic", "HEAD~")
      h.git(dir, "tag", "main")
      h.git(dir, "tag", "topic", "HEAD~")
      h.ex("enew")
      h.eventually(function()
        return vim.fn.eval("gin#component#get('branch')") == "main"
      end)
      open("GinLog --oneline", "log")
      h.press("two$", "i")
      h.eventually(function()
        return h.git(dir, "branch", "--show-current") == "topic\n"
      end, h.messages)
    end,
  },
  {
    "the panel tells a signed commit apart from its signature",
    function()
      local dir = repository()
      h.git(dir, "config", "log.showSignature", "true")
      local program = dir .. "/.git/gpg"
      h.write(program, {
        "#!/bin/sh",
        "case \"$*\" in *--verify*) echo 'gpg: good' >&2; echo '[GNUPG:] GOODSIG x me'; exit;; esac",
        "echo '[GNUPG:] SIG_CREATED ' >&2",
        "echo '-----BEGIN PGP SIGNATURE-----'",
        "echo '-----END PGP SIGNATURE-----'",
      })
      vim.fn.setfperm(program, "rwxr-xr-x")
      h.git(dir, "config", "gpg.program", program)
      h.git(dir, "commit", "--quiet", "--allow-empty", "--gpg-sign", "-m", "signed")
      open("GinLog --graph --format=%s", "log")
      h.eq("* signed", h.lines()[1])
      local details
      require("gin.view.commit_detail").fetch(require("gin"), dir, rev(dir, "HEAD"), function(told)
        details = told
      end)
      h.eventually(function()
        return details ~= nil
      end)
      h.eq(rev(dir, "HEAD"):sub(1, 7), details.short)
    end,
  },
  {
    "a name with a line break is told of in the panel",
    function()
      local dir = repository()
      h.write(dir .. "/x\ny", { "x" })
      h.commit(dir, "odd")
      h.write(dir .. "/x\ny", { "z" })
      open("GinStatus", "status")
      h.eventually(function()
        return h.lines()[2] == ' M "x\\ny"'
      end, function()
        return table.concat(h.lines(), "|")
      end)
      h.ex("let v:errmsg = ''")
      h.press('"x', "0")
      require("gin.view.detail").reread(require("gin"), require("gin.host"), vim.fn.bufnr())
      require("gin.host").wait(300, function()
        return false
      end)
      h.eq("", tostring(vim.fn.eval("v:errmsg")))
    end,
  },
}
