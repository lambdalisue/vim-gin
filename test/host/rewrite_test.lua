local h = dofile("test/host/helper.lua")

---A repository of the commits one, two, three and four, each adding a file.
local function repository()
  local dir = h.repository()
  for _, name in ipairs({ "one", "two", "three", "four" }) do
    h.write(dir .. "/" .. name, { name })
    h.commit(dir, name)
  end
  h.ex("silent! only")
  h.ex("GinLog --format=%s")
  h.view("log")
  return dir
end

---The subjects of the history, the first commit first.
local function history(dir)
  return (h.git(dir, "log", "--reverse", "--format=%s"):gsub("\n$", ""):gsub("\n", " "))
end

local function eventually_history(dir, expected)
  h.eventually(function()
    return history(dir) == expected and not require("gin.operation").read(require("gin.host"), dir)
  end, function()
    return "history: " .. history(dir) .. h.messages()
  end)
end

local function files_of(dir, rev)
  return (h.git(dir, "show", "--name-only", "--format=", rev):gsub("\n$", ""):gsub("\n", " "))
end

---What the next echoes say, told by the function returned, which ends it.
local function echoes()
  local host = require("gin.host")
  local before, said = host.echo, {}
  ---@diagnostic disable-next-line: duplicate-set-field
  host.echo = function(text)
    said[#said + 1] = text
  end
  return function()
    host.echo = before
    return table.concat(said, "\n")
  end
end

local function going_on(dir)
  return require("gin.operation").read(require("gin.host"), dir)
end

---Run the action `name` on the lines `first`..`last`.
local function act(name, first, last)
  local bufnr = vim.fn.bufnr()
  require("gin.action").run(require("gin"), require("gin.host"), bufnr, name, first, last or first)
end

local function no_git_runs()
  return next(require("gin.bridge").running(require("gin.host"))) == nil
end

---A repository in whose log dropping the commit of line 4 stops at a conflict.
local function conflicting()
  local dir = repository()
  h.write(dir .. "/two", { "changed" })
  h.commit(dir, "five")
  h.ex("GinLog! --format=%s")
  h.eventually(function()
    return h.lines()[1] == "five"
  end)
  return dir
end

---Have a file staged, and changed again since.
local function stage_and_change(dir)
  h.write(dir .. "/one", { "staged" })
  h.git(dir, "add", "one")
  h.write(dir .. "/one", { "loose" })
end

local function eventually_stopped(dir)
  h.eventually(function()
    return going_on(dir) and no_git_runs()
  end, h.messages)
end

---Abort the rebase as in a terminal, and wait until the log, which may show
---the history of the stopped rebase, shows `expected` again.
local function abort_elsewhere(dir, expected)
  h.git(dir, "rebase", "--abort")
  h.ex("GinLog! --format=%s")
  h.eventually_lines(expected)
end

---Open the status and run its abort, agreeing to what it asks.
local function abort_in_status()
  h.ex("silent! only")
  h.ex("GinStatus!")
  h.view("status")
  h.eventually(function()
    return vim.fn.eval("index(b:gin_actions, 'abort')") >= 0
  end)
  local asked = h.answers(true)
  act("abort", 1)
  return asked
end

return {
  {
    "J joins a commit to its parent, whose message stays, leaving other changes alone",
    function()
      local dir = repository()
      h.write(dir .. "/one", { "changed" })
      h.press("three", "J")
      eventually_history(dir, "one two four")
      h.eq("three two", files_of(dir, "HEAD^"))
      h.eq(" M one\n", h.git(dir, "status", "--short"))
      h.eventually_lines({ "four", "two", "one" })
    end,
  },
  {
    "J joins a commit to the selected one, wherever it is",
    function()
      local dir = repository()
      h.press("one", "x")
      h.press("four", "J")
      eventually_history(dir, "one two three")
      h.eq("four one", files_of(dir, "HEAD~2"))
      h.eventually_lines({ "three", "two", "one" })
      h.eq(0, #require("gin.selection").list(require("gin.host"), dir))
    end,
  },
  {
    "J in visual mode joins the lines to the first commit of them made",
    function()
      local dir = repository()
      h.press("four", "VjjJ")
      eventually_history(dir, "one two")
      h.eq("four three two", files_of(dir, "HEAD"))
    end,
  },
  {
    "squash asks for the message of both",
    function()
      local dir = repository()
      act("squash", 1)
      h.view("editor")
      h.ex("silent! %delete _")
      vim.fn.setline(1, "both")
      h.ex("silent wq")
      eventually_history(dir, "one two both")
    end,
  },
  {
    "cw edits the message of a commit, and giving it up changes nothing",
    function()
      local dir = repository()
      local before = h.git(dir, "rev-parse", "HEAD")
      h.press("two", "cw")
      h.view("editor")
      h.eq("two", h.lines()[1])
      h.ex("silent! bdelete!")
      h.eventually(function()
        return not going_on(dir) and no_git_runs()
      end, h.messages)
      h.eq(before, h.git(dir, "rev-parse", "HEAD"))
      h.eq("## main\n", h.git(dir, "status", "--short", "--branch"))
      h.ex("silent! only")
      h.press("two", "cw")
      h.view("editor")
      vim.fn.setline(1, "second")
      h.ex("silent wq")
      eventually_history(dir, "one second three four")
    end,
  },
  {
    "cw on the last commit leaves out what is staged",
    function()
      local dir = repository()
      h.write(dir .. "/five", { "five" })
      h.git(dir, "add", "five")
      h.press("four", "cw")
      h.view("editor")
      vim.fn.setline(1, "last")
      h.ex("silent wq")
      eventually_history(dir, "one two three last")
      h.eq("four", files_of(dir, "HEAD"))
      h.eq("A  five\n", h.git(dir, "status", "--short"))
    end,
  },
  {
    "dd takes commits out, the first one of all too",
    function()
      local dir = repository()
      h.press("one", "dd")
      eventually_history(dir, "two three four")
      h.eventually_lines({ "four", "three", "two" })
      h.press("three", "Vjd")
      eventually_history(dir, "four")
    end,
  },
  {
    "fixup:staged puts what is staged in a commit",
    function()
      local dir = repository()
      h.write(dir .. "/two", { "better" })
      h.git(dir, "add", "two")
      act("fixup:staged", 3)
      h.eventually(function()
        return h.git(dir, "show", "main~2:two") == "better\n"
      end, h.messages)
      eventually_history(dir, "one two three four")
      h.eq("", h.git(dir, "status", "--short"))
    end,
  },
  {
    "gS takes a commit apart in the status, its message at hand for each part",
    function()
      local dir = repository()
      h.write(dir .. "/extra", { "extra" })
      h.write(dir .. "/three", { "3" })
      h.commit(dir, "wide\n\nwith a body")
      h.write(dir .. "/six", { "six" })
      h.commit(dir, "six")
      h.ex("GinLog! --format=%s")
      h.eventually(function()
        return h.lines()[1] == "six"
      end)
      h.press("wide", "gS")
      h.view("status")
      h.eq({ "## HEAD (no branch)", " A extra", " M three" }, h.lines())
      h.press("extra", "x")
      h.eventually(function()
        return h.lines()[2] == "A  extra"
      end, h.messages)
      h.press("extra", "cc")
      h.view("editor")
      local text = table.concat(h.lines(), "\n")
      h.truthy(text:find("#   wide\n#\n#   with a body\n", 1, true), text)
      vim.fn.setline(1, "extra")
      h.ex("silent wq")
      h.eventually(function()
        return history(dir) == "one two three four extra"
      end, h.messages)
      h.git(dir, "commit", "-qam", "rest")
      h.ex("silent! only")
      h.ex("GinStatus!")
      h.eventually(function()
        return h.lines()[2] == nil
      end)
      act("continue", 1)
      eventually_history(dir, "one two three four extra rest six")
    end,
  },
  {
    "what a published commit is changed by asks first",
    function()
      local dir = repository()
      h.git(dir, "update-ref", "refs/remotes/origin/main", "HEAD^")
      local before = h.git(dir, "rev-parse", "HEAD")
      local asked = h.answers(false)
      h.press("two", "dd")
      h.eq(1, #asked())
      h.eq(before, h.git(dir, "rev-parse", "HEAD"))
      asked = h.answers()
      h.press("four", "dd")
      h.eq(0, #asked())
      eventually_history(dir, "one two three")
    end,
  },
  {
    "a merge between is made again",
    function()
      local dir = repository()
      h.git(dir, "switch", "-qc", "side", "HEAD~2")
      h.write(dir .. "/side", { "side" })
      h.commit(dir, "side")
      h.git(dir, "switch", "-q", "main")
      h.git(dir, "merge", "-q", "--no-edit", "side")
      h.ex("GinLog! --format=%s")
      h.eventually(function()
        return h.lines()[1]:find("^Merge") ~= nil
      end)
      h.press("^two", "dd")
      h.eventually(function()
        return not history(dir):find("two")
          and h.git(dir, "log", "-1", "--format=%s"):find("^Merge")
      end, h.messages)
      h.eq("1\n", h.git(dir, "rev-list", "--merges", "--count", "HEAD"))
    end,
  },
  {
    "merge and rebase bring a branch in",
    function()
      local dir = repository()
      h.git(dir, "switch", "-qc", "topic", "HEAD~2")
      h.write(dir .. "/topic", { "topic" })
      h.commit(dir, "topic")
      h.ex("GinBranch")
      h.view("branch")
      local line = vim.fn.search("main", "n")
      act("rebase", line)
      eventually_history(dir, "one two three four topic")
      h.git(dir, "switch", "-q", "main")
      h.ex("GinBranch!")
      h.eventually(function()
        return vim.fn.search("^\\* main", "n") > 0
      end)
      act("merge:ff-only", vim.fn.search("topic", "n"))
      eventually_history(dir, "one two three four topic")
      h.eq("main\n", h.git(dir, "branch", "--show-current"))
    end,
  },
  {
    "nothing is committed for fixup:staged while git is in the middle of something",
    function()
      local dir = repository()
      h.git(dir, "bisect", "start")
      h.write(dir .. "/two", { "better" })
      h.git(dir, "add", "two")
      local before = h.git(dir, "rev-parse", "HEAD")
      local ok, err = pcall(act, "fixup:staged", 3)
      h.truthy(not ok and tostring(err):find("BISECT is going on", 1, true), tostring(err))
      h.eq(before, h.git(dir, "rev-parse", "HEAD"))
      h.eq("M  two\n", h.git(dir, "status", "--short"))
    end,
  },
  {
    "fixup:staged asks once about a published commit, and gives up whole",
    function()
      local dir = repository()
      h.write(dir .. "/two", { "changed" })
      h.commit(dir, "five")
      h.git(dir, "update-ref", "refs/remotes/origin/main", "HEAD")
      h.write(dir .. "/two", { "better" })
      h.git(dir, "add", "two")
      h.ex("GinLog! --format=%s")
      h.eventually(function()
        return h.lines()[1] == "five"
      end)
      local before = h.git(dir, "rev-parse", "HEAD")
      local asked = h.answers(true)
      act("fixup:staged", 4)
      h.eventually(function()
        return going_on(dir)
      end, h.messages)
      h.eq(1, #asked())
      h.ex("silent! only")
      h.ex("GinStatus")
      h.view("status")
      h.eventually(function()
        return vim.fn.eval("index(b:gin_actions, 'abort')") >= 0
      end)
      asked = h.answers(true)
      act("abort", 1)
      h.eventually(function()
        return not going_on(dir) and h.git(dir, "rev-parse", "HEAD") == before
      end, h.messages)
      asked()
      h.eq("M  two\n", h.git(dir, "status", "--short"))
    end,
  },
  {
    "J on lines that branched off each other joins them to the first of them",
    function()
      local dir = repository()
      h.git(dir, "switch", "-qc", "side", "HEAD~2")
      h.write(dir .. "/side", { "side" })
      h.commit(dir, "side")
      h.git(dir, "switch", "-q", "main")
      h.git(dir, "merge", "-q", "--no-edit", "side")
      local two = h.git(dir, "rev-parse", "main~3"):gsub("\n", "")
      h.ex("GinLog! --format=%s --topo-order")
      h.eventually(function()
        return h.lines()[1]:find("^Merge") ~= nil
      end)
      local ids = {}
      for lnum, line in ipairs(h.lines()) do
        if line == "side" or line == "three" then
          ids[#ids + 1] = lnum
        end
      end
      h.eq(2, #ids)
      h.git(dir, "branch", "keep")
      act("fixup", ids[1], ids[2])
      h.eventually(function()
        return h.git(dir, "rev-parse", "main") ~= h.git(dir, "rev-parse", "keep")
          and not going_on(dir)
      end, h.messages)
      h.eq("0\n", h.git(dir, "rev-list", "--count", two, "--not", "main"))
    end,
  },
  {
    "what is staged stays staged, apart from what is not",
    function()
      local dir = repository()
      local function change()
        h.write(dir .. "/one", { "staged" })
        h.write(dir .. "/new", { "new" })
        h.git(dir, "add", "one", "new")
        h.write(dir .. "/one", { "staged", "more" })
      end
      change()
      h.press("three", "J")
      eventually_history(dir, "one two four")
      h.eventually(function()
        return h.git(dir, "status", "--short") == "A  new\nMM one\n"
      end, function()
        return h.git(dir, "status", "--short") .. h.messages()
      end)
      h.eq("staged\n", h.git(dir, "show", ":one"))
      h.eventually_lines({ "four", "two", "one" })
      h.press("two", "cw")
      h.view("editor")
      h.ex("silent! bdelete!")
      h.eventually(function()
        return not going_on(dir) and h.git(dir, "status", "--short") == "A  new\nMM one\n"
      end, function()
        return h.git(dir, "status", "--short") .. h.messages()
      end)
    end,
  },
  {
    "a message left empty is given up like one not written",
    function()
      local dir = repository()
      local before = h.git(dir, "rev-parse", "HEAD")
      h.press("two", "cw")
      h.view("editor")
      h.ex("silent! %delete _")
      h.ex("silent wq")
      h.eventually(function()
        return not going_on(dir) and h.git(dir, "branch", "--show-current") == "main\n"
      end, h.messages)
      h.eq(before, h.git(dir, "rev-parse", "HEAD"))
    end,
  },
  {
    "what a merge was given by hand is told of when making it again loses it",
    function()
      local dir = repository()
      h.git(dir, "switch", "-qc", "side", "HEAD~2")
      h.write(dir .. "/side", { "side" })
      h.commit(dir, "side")
      h.git(dir, "switch", "-q", "main")
      h.git(dir, "merge", "-q", "--no-edit", "side")
      h.write(dir .. "/side", { "by hand" })
      h.git(dir, "commit", "-qa", "--amend", "--no-edit")
      local before = h.git(dir, "rev-parse", "HEAD")
      h.ex("GinLog! --format=%s")
      h.eventually(function()
        return h.lines()[1]:find("^Merge") ~= nil
      end)
      local said = echoes()
      h.press("^one", "cw")
      h.view("editor")
      vim.fn.setline(1, "first")
      h.ex("silent wq")
      h.eventually(function()
        return h.git(dir, "rev-parse", "HEAD") ~= before and not going_on(dir)
      end, h.messages)
      require("gin.host").wait(300, function()
        return false
      end)
      local text = said()
      h.truthy(text:find("merge", 1, true), "said: " .. text)
    end,
  },
  {
    "revert takes several commits on through a conflict",
    function()
      local dir = repository()
      h.write(dir .. "/three", { "3" })
      h.commit(dir, "five")
      h.ex("GinLog! --format=%s")
      h.eventually(function()
        return h.lines()[1] == "five"
      end)
      -- Without five reverted first, three cannot be.
      act("revert", 3, 4)
      h.eventually(function()
        return going_on(dir) and next(require("gin.bridge").running(require("gin.host"))) == nil
      end, h.messages)
      h.git(dir, "rm", "-qf", "three")
      h.git(dir, "-c", "core.editor=true", "revert", "--continue")
      h.truthy(history(dir):find('Revert "two"$'), history(dir))
    end,
  },
  {
    "cherry-pick makes the selected commits in the order they were made",
    function()
      local dir = repository()
      h.write(dir .. "/four", { "4" })
      h.commit(dir, "five")
      h.git(dir, "switch", "-qc", "other", "HEAD~3")
      h.ex("GinLog! main --format=%s")
      h.ex("GinLog main --format=%s")
      h.eventually(function()
        return h.lines()[1] == "five"
      end)
      h.press("five", "x")
      h.press("four", "x")
      act("cherry-pick", 1)
      eventually_history(dir, "one two four five")
    end,
  },
  {
    "a stash made meanwhile keeps nothing from being taken back",
    function()
      local dir = repository()
      h.write(dir .. "/two", { "changed" })
      h.commit(dir, "five")
      h.write(dir .. "/two", { "better" })
      h.git(dir, "add", "two")
      h.ex("GinLog! --format=%s")
      h.eventually(function()
        return h.lines()[1] == "five"
      end)
      local before = h.git(dir, "rev-parse", "HEAD")
      act("fixup:staged", 4)
      h.eventually(function()
        return going_on(dir)
      end, h.messages)
      h.git(
        dir,
        "update-ref",
        "--create-reflog",
        "-m",
        "On main: add autostash",
        "refs/stash",
        "main"
      )
      h.ex("silent! only")
      h.ex("GinStatus")
      h.view("status")
      h.eventually(function()
        return vim.fn.eval("index(b:gin_actions, 'abort')") >= 0
      end)
      local said, asked = echoes(), h.answers(true)
      act("abort", 1)
      h.eventually(function()
        return not going_on(dir) and h.git(dir, "rev-parse", "HEAD") == before
      end, h.messages)
      asked()
      h.eq("M  two\n", h.git(dir, "status", "--short"))
      h.eq(nil, said():find("GinStash", 1, true))
    end,
  },
  {
    "abort takes all back even before the rebase told that it stopped",
    function()
      local dir = repository()
      h.write(dir .. "/two", { "changed" })
      h.commit(dir, "five")
      h.write(dir .. "/two", { "better" })
      h.git(dir, "add", "two")
      h.ex("GinLog! --format=%s")
      h.eventually(function()
        return h.lines()[1] == "five"
      end)
      local before = h.git(dir, "rev-parse", "HEAD")
      local gin, host = require("gin"), require("gin.host")
      -- A rebase whose end is told only after the abort.
      local command, held = gin.command, nil
      ---@diagnostic disable-next-line: duplicate-set-field
      gin.command = function(argv, opts, on_exit)
        if vim.fn.index(host.to_list(argv), "--interactive") >= 0 then
          command(argv, opts, function(...)
            local result = { ... }
            held = function()
              on_exit(result[1], result[2])
            end
          end)
        else
          command(argv, opts, on_exit)
        end
      end
      act("fixup:staged", 4)
      h.eventually(function()
        return held ~= nil and going_on(dir)
      end, h.messages)
      gin.command = command
      h.ex("silent! only")
      h.ex("GinStatus")
      h.view("status")
      h.eventually(function()
        return vim.fn.eval("index(b:gin_actions, 'abort')") >= 0
      end)
      local asked = h.answers(true)
      act("abort", 1)
      h.eventually(function()
        return not going_on(dir) and h.git(dir, "rev-parse", "HEAD") == before
      end, h.messages)
      asked()
      h.write(dir .. "/six", { "six" })
      h.git(dir, "add", "six")
      assert(held, "the rebase never ended")()
      h.eq(before, h.git(dir, "rev-parse", "HEAD"))
      h.eq("A  six\nM  two\n", h.git(dir, "status", "--short"))
    end,
  },
  {
    "what is staged after giving a rewrite up stays staged when its git ends",
    function()
      local dir = repository()
      h.write(dir .. "/one", { "staged" })
      h.git(dir, "add", "one")
      h.press("two", "cw")
      h.view("editor")
      local editor = vim.fn.bufnr()
      -- Beside the message, which leaving its window would give up.
      h.ex("GinStatus ++opener=split")
      h.view("status")
      h.eventually(function()
        return vim.fn.eval("index(b:gin_actions, 'abort')") >= 0
      end)
      local ok, refused = pcall(act, "continue", 1)
      h.eq(
        { false, "gin: git waits for the message; accept it or give it up first" },
        { ok, refused }
      )
      local asked = h.answers(true)
      act("abort", 1)
      -- The git that waited for the message is gone before the abort.
      h.eq(0, vim.fn.bufexists(editor))
      h.eventually(function()
        -- git has it staged for a moment on its way too.
        return no_git_runs() and h.git(dir, "status", "--short") == "M  one\n"
      end, h.messages)
      asked()
      h.write(dir .. "/six", { "six" })
      h.git(dir, "add", "six")
      h.eventually(function()
        return next(require("gin.bridge").running(require("gin.host"))) == nil
      end)
      require("gin.host").wait(300, function()
        return false
      end)
      h.eq("M  one\nA  six\n", h.git(dir, "status", "--short"))
    end,
  },
  {
    "a rewrite whose message is given up is not given up twice",
    function()
      local gin = require("gin")
      local command = gin.command
      local dir = repository()
      h.write(dir .. "/one", { "staged" })
      h.git(dir, "add", "one")
      local aborts = {}
      ---@diagnostic disable-next-line: duplicate-set-field
      gin.command = function(argv, ...)
        if argv[2] ~= "--abort" then
          return command(argv, ...)
        end
        local given = { ... }
        aborts[#aborts + 1] = function()
          command(argv, given[1], given[2])
        end
      end
      h.press("two", "cw")
      h.view("editor")
      h.ex("GinStatus")
      h.view("status")
      h.eventually(function()
        return #aborts == 1 and vim.fn.eval("index(b:gin_actions, 'abort')") >= 0
      end, h.messages)
      local asked = h.answers(true)
      local ok, refused = pcall(act, "abort", 1)
      asked()
      gin.command = command
      h.eq({ false, "gin: the rebase is being given up already" }, { ok, refused })
      h.eq(1, #aborts)
      aborts[1]()
      h.eventually(function()
        return h.git(dir, "status", "--short") == "M  one\n"
      end, h.messages)
    end,
  },
  {
    "a rebase that tells it stopped while it is given up takes nothing back too early",
    function()
      local gin = require("gin")
      local command, held = gin.command, nil
      local dir = repository()
      h.write(dir .. "/two", { "changed" })
      h.commit(dir, "five")
      h.write(dir .. "/two", { "better" })
      h.git(dir, "add", "two")
      h.ex("GinLog! --format=%s")
      h.eventually(function()
        return h.lines()[1] == "five"
      end)
      local before = h.git(dir, "rev-parse", "HEAD")
      ---@diagnostic disable-next-line: duplicate-set-field
      gin.command = function(argv, opts, on_exit)
        if vim.fn.index(require("gin.host").to_list(argv), "--interactive") >= 0 then
          command(argv, opts, function(...)
            local result = { ... }
            held = function()
              on_exit(result[1], result[2])
            end
          end)
        elseif argv[2] == "--abort" then
          -- As git does it: the rebase is gone before HEAD is back.
          local at = dir .. "/.git/rebase-merge"
          vim.fn.rename(at, at .. "-aside")
          assert(held, "the rebase never ended")()
          vim.fn.rename(at .. "-aside", at)
          command(argv, opts, on_exit)
        else
          command(argv, opts, on_exit)
        end
      end
      act("fixup:staged", 4)
      h.eventually(function()
        return held ~= nil and going_on(dir)
      end, h.messages)
      h.ex("silent! only")
      h.ex("GinStatus")
      h.view("status")
      h.eventually(function()
        return vim.fn.eval("index(b:gin_actions, 'abort')") >= 0
      end)
      local asked = h.answers(true)
      act("abort", 1)
      asked()
      gin.command = command
      h.eventually(function()
        return not going_on(dir) and h.git(dir, "rev-parse", "HEAD") == before
      end, h.messages)
      h.eventually(function()
        return h.git(dir, "status", "--short") == "M  two\n"
      end, h.messages)
    end,
  },
  {
    "abort waits for a rebase still running to stop",
    function()
      local dir = repository()
      h.write(dir .. "/two", { "changed" })
      h.commit(dir, "five")
      local before = h.git(dir, "rev-parse", "HEAD")
      -- The rebase is under way, and shows as such, until the hook ends.
      local hook = dir .. "/.git/hooks/post-checkout"
      h.write(
        hook,
        { "#!/bin/sh", "echo > .git/reached; while ! test -e .git/go; do sleep 0.05; done" }
      )
      require("gin.host").set_executable(hook, true)
      h.ex("GinLog! --format=%s")
      h.eventually(function()
        return h.lines()[1] == "five"
      end)
      act("drop", 4)
      h.eventually(function()
        return going_on(dir) and vim.fn.filereadable(dir .. "/.git/reached") == 1
      end, h.messages)
      h.ex("silent! only")
      h.ex("GinStatus")
      h.view("status")
      h.eventually(function()
        return vim.fn.eval("index(b:gin_actions, 'abort')") >= 0
      end)
      require("gin.host").defer(200, function()
        h.write(dir .. "/.git/go", {})
      end)
      local gin = require("gin")
      local command, stopped = gin.command, nil
      ---@diagnostic disable-next-line: duplicate-set-field
      gin.command = function(argv, ...)
        stopped = vim.fn.filereadable(dir .. "/.git/go") == 1
        command(argv, ...)
      end
      local asked = h.answers(true)
      pcall(act, "abort", 1)
      asked()
      gin.command = command
      h.eq(true, stopped)
      vim.fn.delete(hook)
      h.eventually(function()
        return not going_on(dir) and next(require("gin.bridge").running(require("gin.host"))) == nil
      end, h.messages)
      h.eq(before, h.git(dir, "rev-parse", "HEAD"))
      h.eq("", h.git(dir, "status", "--short"))
    end,
  },
  {
    "a rebase git failed to give up can still be given up from the status",
    function()
      local gin = require("gin")
      local command, failed = gin.command, false
      local dir = repository()
      h.write(dir .. "/one", { "staged" })
      h.git(dir, "add", "one")
      ---@diagnostic disable-next-line: duplicate-set-field
      gin.command = function(argv, opts, on_exit)
        if argv[2] == "--abort" then
          gin.command = command
          failed = true
          on_exit({ code = 128, stdout = "", stderr = "" }, false)
        else
          command(argv, opts, on_exit)
        end
      end
      h.press("two", "cw")
      h.view("editor")
      h.ex("GinStatus")
      h.view("status")
      h.eventually(function()
        return failed and vim.fn.eval("index(b:gin_actions, 'abort')") >= 0
      end, h.messages)
      gin.command = command
      local asked = h.answers(true)
      act("abort", 1)
      asked()
      h.eventually(function()
        return not going_on(dir) and h.git(dir, "status", "--short") == "M  one\n"
      end, h.messages)
    end,
  },
  {
    "abort puts back nothing that was staged for another rebase before",
    function()
      local dir = repository()
      h.write(dir .. "/two", { "changed" })
      h.commit(dir, "five")
      h.write(dir .. "/one", { "early" })
      h.git(dir, "add", "one")
      h.ex("GinLog! --format=%s")
      h.eventually(function()
        return h.lines()[1] == "five"
      end)
      act("drop", 4)
      h.eventually(function()
        return going_on(dir) and next(require("gin.bridge").running(require("gin.host"))) == nil
      end, h.messages)
      -- As in a terminal, unseen by vim-gin.
      h.git(dir, "rebase", "--abort")
      h.git(dir, "reset", "--quiet", "--hard")
      h.write(dir .. "/four", { "late" })
      local other = h.git(dir, "commit-tree", "HEAD~4^{tree}", "-m", "other"):match("%x+")
      require("gin").git({ "rebase", "--autostash", "--onto", other, "HEAD~1" }, { cwd = dir })
      h.truthy(going_on(dir), "the rebase met no conflict")
      h.ex("silent! only")
      h.ex("GinStatus!")
      h.view("status")
      h.eventually(function()
        return vim.fn.eval("index(b:gin_actions, 'abort')") >= 0
      end)
      local asked = h.answers(true)
      act("abort", 1)
      h.eventually(function()
        return not going_on(dir) and next(require("gin.bridge").running(require("gin.host"))) == nil
      end, h.messages)
      asked()
      h.eq(" M four\n", h.git(dir, "status", "--short"))
    end,
  },
  {
    "what was staged and fits the new commits no more waits in the stash",
    function()
      local dir = h.repository()
      h.write(dir .. "/f", { "a", "b", "c" })
      h.commit(dir, "one")
      h.write(dir .. "/f", { "a", "B", "c" })
      h.commit(dir, "two")
      h.write(dir .. "/g", { "g" })
      h.commit(dir, "three")
      h.write(dir .. "/f", { "a", "B", "staged alone" })
      h.git(dir, "add", "f")
      h.write(dir .. "/f", { "a", "B", "c" })
      h.ex("silent! only")
      h.ex("GinLog --format=%s")
      h.view("log")
      local said = echoes()
      h.press("two", "dd")
      eventually_history(dir, "one three")
      h.eventually(function()
        return h.git(dir, "stash", "list") ~= ""
      end, h.messages)
      h.eq("a\nB\nstaged alone\n", h.git(dir, "show", "stash@{0}:f"))
      h.eventually(function()
        return next(require("gin.bridge").running(require("gin.host"))) == nil
      end)
      h.truthy(said():find("GinStash", 1, true))
    end,
  },
  {
    "a rewrite does not start while another is starting",
    function()
      local dir = repository()
      h.write(dir .. "/one", { "staged" })
      h.git(dir, "add", "one")
      act("drop", 1)
      local ok, refused = pcall(act, "drop", 2)
      h.eq({ false, "gin: git is still at work here" }, { ok, refused })
      eventually_history(dir, "one two three")
      h.eventually(function()
        return h.git(dir, "status", "--short") == "M  one\n"
      end, h.messages)
    end,
  },
  {
    "a list of steps that cannot be written gives the rewrite up",
    function()
      local host = require("gin.host")
      local dir = repository()
      local before = h.git(dir, "rev-parse", "HEAD")
      local write, said = host.write_file, echoes()
      ---@diagnostic disable-next-line: duplicate-set-field
      host.write_file = function(path, ...)
        if path:find("git-rebase-todo", 1, true) then
          error("no space left", 0)
        end
        return write(path, ...)
      end
      act("drop", 2)
      h.eventually(function()
        return next(require("gin.bridge").running(host)) == nil and not going_on(dir)
      end)
      host.write_file = write
      h.truthy(said():find("no space left", 1, true))
      h.eq(before, h.git(dir, "rev-parse", "HEAD"))
    end,
  },
  {
    "a pull is a rebase at work too",
    function()
      local bridge, host = require("gin.bridge"), require("gin.host")
      local running = bridge.running
      ---@diagnostic disable-next-line: duplicate-set-field
      bridge.running = function()
        return { [{ argv = { "pull", "--rebase" }, root = "/r", edits = {} }] = true }
      end
      local at, elsewhere = bridge.at(host, "/r", "rebase"), bridge.at(host, "/s", "rebase")
      bridge.running = running
      h.eq("work", at)
      h.eq(nil, elsewhere)
    end,
  },
  {
    "a rebase stopped before the editor was started anew takes back what was staged",
    function()
      local dir = repository()
      h.write(dir .. "/two", { "changed" })
      h.commit(dir, "five")
      h.write(dir .. "/one", { "staged" })
      h.git(dir, "add", "one")
      h.write(dir .. "/one", { "loose" })
      h.ex("GinLog! --format=%s")
      h.eventually(function()
        return h.lines()[1] == "five"
      end)
      act("drop", 4)
      h.eventually(function()
        return going_on(dir) and next(require("gin.bridge").running(require("gin.host"))) == nil
      end, h.messages)
      h.ex("silent! only")
      h.ex("GinStatus")
      h.view("status")
      h.eventually(function()
        return vim.fn.eval("index(b:gin_actions, 'abort')") >= 0
      end)
      local asked = h.answers(true)
      act("abort", 1)
      asked()
      h.eventually(function()
        return h.git(dir, "status", "--short") == "MM one\n"
      end, h.messages)
      h.eq("staged\n", h.git(dir, "show", ":one"))
    end,
  },
  {
    "what was staged waits in the stash when the rebase ended elsewhere",
    function()
      local dir = repository()
      h.write(dir .. "/two", { "changed" })
      h.commit(dir, "five")
      h.write(dir .. "/one", { "staged" })
      h.git(dir, "add", "one")
      h.write(dir .. "/one", { "loose" })
      h.ex("GinLog! --format=%s")
      h.eventually(function()
        return h.lines()[1] == "five"
      end)
      act("drop", 4)
      h.eventually(function()
        return going_on(dir) and next(require("gin.bridge").running(require("gin.host"))) == nil
      end, h.messages)
      h.git(dir, "rebase", "--abort")
      h.eq(" M one\n", h.git(dir, "status", "--short"))
      local said = echoes()
      h.ex("silent! only")
      h.ex("GinStatus!")
      h.view("status")
      h.eventually(function()
        return h.git(dir, "stash", "list") ~= ""
      end, h.messages)
      h.eventually(function()
        return next(require("gin.bridge").running(require("gin.host"))) == nil
      end)
      h.eq("staged\n", h.git(dir, "show", "stash@{0}:one"))
      h.truthy(said():find("GinStash", 1, true))
    end,
  },
  {
    "giving a message up loses nothing written meanwhile",
    function()
      local dir = repository()
      h.press("two", "cw")
      h.view("editor")
      h.write(dir .. "/one", { "written meanwhile" })
      local said = echoes()
      h.ex("quit!")
      h.eventually(function()
        return next(require("gin.bridge").running(require("gin.host"))) == nil
      end)
      require("gin.host").wait(300, function()
        return false
      end)
      h.eq("written meanwhile\n", require("gin.host").read_file(dir .. "/one"))
      h.truthy(going_on(dir), "the rebase was given up")
      h.truthy(said():find("abort", 1, true))
      h.git(dir, "rebase", "--abort")
    end,
  },
  {
    "what was staged is saved before another rewrite starts",
    function()
      local dir = conflicting()
      stage_and_change(dir)
      act("drop", 4)
      eventually_stopped(dir)
      abort_elsewhere(dir, { "five", "four", "three", "two", "one" })
      act("drop", 2)
      eventually_history(dir, "one two three five")
      h.eventually(no_git_runs)
      h.eq("staged\n", h.git(dir, "show", "stash@{0}:one"))
      h.eq(" M one\n", h.git(dir, "status", "--short"))
    end,
  },
  {
    "the commit made for fixup:staged is told of when the rebase was aborted elsewhere",
    function()
      local dir = conflicting()
      h.write(dir .. "/two", { "better" })
      h.git(dir, "add", "two")
      act("fixup:staged", 4)
      eventually_stopped(dir)
      h.git(dir, "rebase", "--abort")
      h.eq("one two three four five fixup! two", history(dir))
      local said = echoes()
      h.ex("silent! only")
      h.ex("GinStatus!")
      h.view("status")
      h.eventually(function()
        return #h.lines() > 0 and no_git_runs()
      end)
      h.truthy(said():find("git reset --soft HEAD^", 1, true))
      h.eq("one two three four five fixup! two", history(dir))
    end,
  },
  {
    "giving up the message of a squash takes everything back",
    function()
      local dir = repository()
      local before = h.git(dir, "rev-parse", "HEAD")
      stage_and_change(dir)
      act("squash", 2)
      h.view("editor")
      h.ex("quit!")
      h.eventually(function()
        return not going_on(dir) and h.git(dir, "status", "--short") == "MM one\n"
      end, h.messages)
      h.eq(before, h.git(dir, "rev-parse", "HEAD"))
      h.eq("refs/heads/main\n", h.git(dir, "symbolic-ref", "HEAD"))
      h.eq("staged\n", h.git(dir, "show", ":one"))
    end,
  },
  {
    "giving up the message of a squash loses nothing written meanwhile",
    function()
      local dir = repository()
      act("squash", 2)
      h.view("editor")
      h.write(dir .. "/one", { "written meanwhile" })
      h.ex("quit!")
      eventually_stopped(dir)
      require("gin.host").wait(300, function()
        return false
      end)
      h.eq("written meanwhile\n", require("gin.host").read_file(dir .. "/one"))
      h.truthy(going_on(dir), "the rebase was given up")
      h.git(dir, "rebase", "--abort")
    end,
  },
  {
    "what was staged outlives an editor that dies while a message is open",
    function()
      local dir = repository()
      stage_and_change(dir)
      h.press("two", "cw")
      h.view("editor")
      -- Another editor, which knows only what is on the disk.
      local host = setmetatable({}, { __index = require("gin.host") })
      local gin = require("gin.api").new(function()
        return host
      end)
      local asked, actions = h.answers(true), {}
      require("gin.view.paused").add(actions)
      actions.abort.fn({
        gin = gin,
        host = host,
        meta = { parsed = { root = dir }, data = { stopped = going_on(dir) } },
      })
      h.eventually(function()
        return not going_on(dir) and h.git(dir, "status", "--short") == "MM one\n"
      end, h.messages)
      asked()
      h.eq("staged\n", h.git(dir, "show", ":one"))
      h.ex("silent! bdelete!")
      h.eventually(no_git_runs)
    end,
  },
  {
    "what another worktree left in the stash is not taken for its own",
    function()
      local dir = conflicting()
      stage_and_change(dir)
      act("drop", 4)
      eventually_stopped(dir)
      local function commit(...)
        return h.git(dir, "commit-tree", "main^{tree}", "-m", "theirs", ...):match("%x+")
      end
      local theirs = commit("-p", "main", "-p", commit("-p", "main"))
      h.git(dir, "stash", "store", "-m", "autostash", theirs)
      local said = echoes()
      local asked = abort_in_status()
      h.eventually(function()
        return not going_on(dir) and h.git(dir, "status", "--short") == "MM one\n"
      end, h.messages)
      asked()
      h.eq("staged\n", h.git(dir, "show", ":one"))
      h.eq(nil, said():find("GinStash", 1, true))
    end,
  },
  {
    "giving a message up keeps what was staged after an abort elsewhere",
    function()
      local dir = repository()
      h.write(dir .. "/new", { "new" })
      h.git(dir, "add", "new")
      h.write(dir .. "/new", { "newer" })
      stage_and_change(dir)
      h.press("two", "cw")
      h.view("editor")
      h.git(dir, "rebase", "--abort")
      h.write(dir .. "/four", { "since" })
      h.write(dir .. "/six", { "six" })
      h.git(dir, "add", "four", "six")
      h.write(dir .. "/four", { "since", "more" })
      h.ex("quit!")
      h.eventually(function()
        return no_git_runs() and h.git(dir, "stash", "list") ~= ""
      end, h.messages)
      h.eq("since\n", h.git(dir, "show", ":four"))
      h.eq("six\n", h.git(dir, "show", ":six"))
      h.eq("staged\n", h.git(dir, "show", "stash@{0}:one"))
      h.eq("new\n", h.git(dir, "show", "stash@{0}:new"))
    end,
  },
  {
    "a new file staged and changed since is staged again as it was",
    function()
      local dir = repository()
      h.write(dir .. "/new", { "new" })
      h.git(dir, "add", "new")
      h.write(dir .. "/new", { "newer" })
      act("drop", 1)
      eventually_history(dir, "one two three")
      h.eventually(function()
        return no_git_runs() and h.git(dir, "status", "--short") == "AM new\n"
      end, h.messages)
      h.eq("new\n", h.git(dir, "show", ":new"))
      h.eq("", h.git(dir, "stash", "list"))
    end,
  },
  {
    "another fixup:staged tells of the commit the one before left",
    function()
      local dir = conflicting()
      h.write(dir .. "/two", { "better" })
      h.git(dir, "add", "two")
      act("fixup:staged", 4)
      eventually_stopped(dir)
      abort_elsewhere(dir, { "fixup! two", "five", "four", "three", "two", "one" })
      h.write(dir .. "/three", { "third" })
      h.git(dir, "add", "three")
      local said = echoes()
      act("fixup:staged", 4)
      h.eventually(no_git_runs)
      h.truthy(said():find("git reset --soft HEAD^", 1, true))
    end,
  },
}
