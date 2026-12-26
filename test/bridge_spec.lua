-- Tests replace functions of the fake host.
---@diagnostic disable: duplicate-set-field

local fake_host = require("support.fake_host")
local api = require("gin.api")
local bare = require("gin.command.bare")
local bridge = require("gin.bridge")
local view = require("gin.view")

local EDITMSG = "/repo/.git/COMMIT_EDITMSG"
local COMMENTS = "# Please enter the commit message\n"

local function setup()
  local host = fake_host.new({ cwd = "/repo", dirs = { "/repo", "/repo/.git" } })
  local gin = api.new(function()
    return host
  end)
  -- The editor reads a buffer it opens through BufReadCmd.
  local open = host.open
  function host.open(name, opts)
    local bufnr = open(name, opts)
    view.read(gin, host, bufnr, name)
    host.contents[name] = host.rendered[bufnr].lines
    return bufnr
  end
  return host, gin
end

---The process running `git {name}`, the latest one.
local function process(host, name)
  for i = #host.runs, 1, -1 do
    for _, word in ipairs(host.runs[i].argv) do
      if word == name and not host.runs[i].finished then
        return host.runs[i]
      end
    end
  end
  error("no git " .. name .. " is running")
end

---Make the running `git {name}` exit.
local function exit(host, name, code, stderr)
  local run = process(host, name)
  run.finished = true
  run.on_exit({ code = code, stdout = "", stderr = stderr or "" })
end

---Make the running `git {name}` ask for an edit of `path` holding `text`, and
---return the buffer opened for it.
local function ask_edit(host, name, text, path, pipe)
  host.fs[path or EDITMSG] = text
  process(host, name).on_stderr(
    ("\30gin-editor\31%s\31%s"):format(pipe or "/tmp/p1", path or EDITMSG)
  )
  if (path or EDITMSG) == EDITMSG then
    exit(host, "config", 1)
  end
  return #host.loaded
end

---Put `lines` in `bufnr` and write it, as :w does.
local function write(host, gin, bufnr, lines)
  host.contents[host.buffer_name(bufnr)] = lines
  view.write(gin, host, bufnr)
end

---Unload `bufnr`, as closing its window does.
local function unload(host, bufnr)
  host.unloaded = host.unloaded or {}
  view.forget(host, bufnr)
  host.loaded[bufnr].name = ""
  host.fire_timers()
end

describe("git run by :Gin", function()
  it("is given an editor and a password prompt that ask vim-gin", function()
    local host = setup()
    bare.run(host, { "commit" }, {})
    local env = host.runs[1].env
    assert.truthy(env.GIT_EDITOR:find("gin-editor", 1, true))
    assert.equal(env.GIT_EDITOR, env.GIT_SEQUENCE_EDITOR)
    assert.truthy(host.fs[env.GIT_ASKPASS]:find("gin-askpass", 1, true))
    assert.is_true(host.executables[env.GIT_ASKPASS])
    assert.equal("0", env.GIT_TERMINAL_PROMPT)
  end)

  it("keeps the editor its caller gives it", function()
    local host = setup()
    bare.run(host, { "commit" }, { env = { GIT_EDITOR = "true" } })
    assert.equal("true", host.runs[1].env.GIT_EDITOR)
  end)

  it("is given none where there are no named pipes", function()
    local host = setup()
    host.tempname = function() end
    bare.run(host, { "commit" }, {})
    assert.equal("false", host.runs[1].env.GIT_EDITOR)
  end)

  it("hands its other lines of stderr on, and none of the helpers", function()
    local host = setup()
    local seen = {}
    bare.run(host, { "commit" }, {
      on_stderr = function(line)
        seen[#seen + 1] = line
      end,
    })
    process(host, "commit").on_stderr("one")
    ask_edit(host, "commit", COMMENTS)
    assert.same({ "one" }, seen)
  end)
end)

describe("an edit git asks for", function()
  it("opens the file in a buffer of the worktree, to write", function()
    local host = setup()
    bare.run(host, { "commit" }, {})
    local bufnr = ask_edit(host, "commit", "x\n" .. COMMENTS)
    assert.truthy(host.opened[1].name:find("^gin:///repo;.*view=editor"))
    assert.same({ "split", "botright" }, { host.opened[1].opener, host.opened[1].mods })
    local shown = host.rendered[bufnr]
    assert.same({ "x", "# Please enter the commit message" }, shown.lines)
    assert.equal(EDITMSG, shown.detect)
    assert.is_true(shown.editable)
    assert.same({}, host.answered)
  end)

  it("is accepted by writing the buffer, which then goes away", function()
    local host, gin = setup()
    bare.run(host, { "commit" }, {})
    local bufnr = ask_edit(host, "commit", COMMENTS)
    write(host, gin, bufnr, { "feat: x" })
    assert.equal("feat: x\n", host.fs[EDITMSG])
    assert.same({ ["/tmp/p1"] = "done\n" }, host.answered)
    assert.is_true(host.saved[bufnr])
    host.fire_timers()
    assert.same({ { bufnr = bufnr } }, host.left)
    unload(host, bufnr)
    assert.same({ ["/tmp/p1"] = "done\n" }, host.answered)
  end)

  it("is given up by unloading the buffer without writing it", function()
    local host = setup()
    bare.run(host, { "commit" }, {})
    unload(host, ask_edit(host, "commit", COMMENTS))
    assert.same({ ["/tmp/p1"] = "abort\n" }, host.answered)
  end)

  it("goes on when the buffer is only read again, as by :edit!", function()
    local host, gin = setup()
    bare.run(host, { "commit" }, {})
    local bufnr = ask_edit(host, "commit", COMMENTS)
    view.forget(host, bufnr)
    view.read(gin, host, bufnr, assert(host.buffer_name(bufnr)))
    host.fire_timers()
    assert.same({}, host.answered)
  end)

  it("is given up when the buffer cannot be opened, telling why", function()
    local host = setup()
    host.open = function()
      error("E11: Invalid in command-line window", 0)
    end
    bare.run(host, { "commit" }, {})
    ask_edit(host, "commit", COMMENTS)
    assert.same({ ["/tmp/p1"] = "abort\n" }, host.answered)
    assert.truthy(host.messages[1].text:find("E11", 1, true))
  end)

  it("is refused once git no longer waits, so that nobody thinks it was taken", function()
    local host, gin = setup()
    bare.run(host, { "commit" }, {})
    local bufnr = ask_edit(host, "commit", COMMENTS)
    exit(host, "commit", 1)
    assert.has_error(function()
      write(host, gin, bufnr, { "x" })
    end, "gin: git no longer waits for this buffer")
    assert.same({}, host.answered)
  end)

  it("lets a caller that waits go on, as git ends only after the edit", function()
    local host = setup()
    local waited
    host.wait = function(_, cond)
      assert.is_false(cond())
      ask_edit(host, "commit", COMMENTS)
      waited = cond()
      return waited
    end
    bare.run(host, { "commit" }, { wait = true })
    assert.is_true(waited)
  end)

  it("keeps a caller that waits until git ends when it could not be opened", function()
    local host = setup()
    host.open = function()
      error("E11: Invalid in command-line window", 0)
    end
    local waited
    host.wait = function(_, cond)
      ask_edit(host, "commit", COMMENTS)
      waited = cond()
      exit(host, "commit", 1)
      return cond()
    end
    bare.run(host, { "commit" }, { wait = true })
    assert.is_false(waited)
  end)

  it("follows another, as those of a rebase do", function()
    local host, gin = setup()
    bare.run(host, { "rebase" }, {})
    local todo = "/repo/.git/rebase-merge/git-rebase-todo"
    write(host, gin, ask_edit(host, "rebase", "pick a\n", todo, "/tmp/p1"), { "reword a" })
    write(host, gin, ask_edit(host, "rebase", COMMENTS, nil, "/tmp/p2"), { "y" })
    assert.same({ ["/tmp/p1"] = "done\n", ["/tmp/p2"] = "done\n" }, host.answered)
  end)
end)

describe("what is echoed of a git that asked", function()
  it("leaves out the helpers", function()
    local host, gin = setup()
    bare.run(host, { "commit" }, {})
    write(host, gin, ask_edit(host, "commit", COMMENTS), { "x" })
    exit(host, "commit", 0, "\30gin-editor\31/tmp/p1\31/f\n[main abc] x\n")
    assert.same({ { text = "[main abc] x" } }, host.messages)
  end)

  it("is nothing when the user gave up and git has nothing else to say", function()
    local host = setup()
    bare.run(host, { "commit" }, {})
    local editor = host.runs[1].env.GIT_EDITOR
    unload(host, ask_edit(host, "commit", COMMENTS))
    exit(host, "commit", 1, "error: there was a problem with the editor '" .. editor .. "'\n")
    assert.same({}, host.messages)
  end)
end)

describe("a password git asks for", function()
  local function ask(host, prompt)
    process(host, "fetch").on_stderr("\30gin-askpass\31/tmp/p1\31" .. prompt)
  end

  it("is asked without showing it", function()
    local host = setup()
    host.secrets = { "s 'x\"" }
    bare.run(host, { "fetch" }, {})
    ask(host, "Password for 'https://a@b': ")
    assert.same({ ["/tmp/p1"] = "done s 'x\"\n" }, host.answered)
  end)

  it("is asked in the open when it is a user name", function()
    local host = setup()
    host.answers = { "alice" }
    bare.run(host, { "fetch" }, {})
    ask(host, "Username for 'https://b': ")
    assert.same({ ["/tmp/p1"] = "done alice\n" }, host.answered)
  end)

  it("is given up when nothing is entered", function()
    local host = setup()
    bare.run(host, { "fetch" }, {})
    ask(host, "Password for 'https://a@b': ")
    assert.same({ ["/tmp/p1"] = "abort\n" }, host.answered)
  end)
end)

describe("the message of a commit that failed", function()
  ---Commit "mine", which a hook refuses, and commit again, git offering
  ---`offered` as the message.
  local function again(offered, code)
    local host, gin = setup()
    bare.run(host, { "commit" }, {})
    local first = ask_edit(host, "commit", "\n" .. COMMENTS)
    write(host, gin, first, { "mine", "", "# Please enter the commit message" })
    exit(host, "commit", code or 1, "the hook refused\n")
    bare.run(host, { "commit" }, {})
    return host, gin, ask_edit(host, "commit", offered)
  end

  it("is there again on the next try", function()
    local host, _, bufnr = again("\n" .. COMMENTS)
    assert.same({ "mine", "", "# Please enter the commit message" }, host.rendered[bufnr].lines)
  end)

  it("is there on every try until one succeeds", function()
    local host, gin, bufnr = again("\n" .. COMMENTS)
    unload(host, bufnr)
    exit(host, "commit", 1)
    bare.run(host, { "commit" }, {})
    bufnr = ask_edit(host, "commit", "\n" .. COMMENTS)
    assert.equal("mine", host.rendered[bufnr].lines[1])
    write(host, gin, bufnr, { "mine" })
    exit(host, "commit", 0)
    bare.run(host, { "commit" }, {})
    bufnr = ask_edit(host, "commit", "\n" .. COMMENTS)
    assert.equal("", host.rendered[bufnr].lines[1])
  end)

  it("takes the place of no other message, such as that of an amended commit", function()
    local host, _, bufnr = again("theirs\n\n" .. COMMENTS)
    assert.equal("theirs", host.rendered[bufnr].lines[1])
  end)

  it("is not kept when the commit succeeded", function()
    local host, _, bufnr = again("\n" .. COMMENTS, 0)
    assert.equal("", host.rendered[bufnr].lines[1])
  end)
end)

describe("gin.bridge.leave", function()
  it("gives up what git waits for, and lets git finish", function()
    local host = setup()
    bare.run(host, { "commit" }, {})
    ask_edit(host, "commit", COMMENTS)
    host.results = { { code = 1, stdout = "", stderr = "" } }
    bridge.leave(host)
    assert.same({ ["/tmp/p1"] = "abort\n" }, host.answered)
    assert.is_true(host.runs[1].finished)
  end)

  it("gives up what git asks for while the editor exits", function()
    local host = setup()
    bare.run(host, { "commit" }, {})
    host.wait = function()
      process(host, "commit").on_stderr("\30gin-editor\31/tmp/p9\31" .. EDITMSG)
      return true
    end
    bridge.leave(host)
    assert.same({ ["/tmp/p9"] = "abort\n" }, host.answered)
    assert.same({}, host.opened)
  end)

  it("goes on after a git only once it no longer waits", function()
    local host = setup()
    local waiting, told = false, nil
    bridge.start(host, { "rebase" }, {}, function(result)
      told = { result.code, waiting }
    end)
    host.results = { { code = 1, stdout = "", stderr = "" } }
    local wait = host.wait
    host.wait = function(...)
      waiting = true
      wait(...)
      waiting = false
    end
    bridge.leave(host)
    assert.same({ 1, false }, told)
  end)

  it("waits for nothing when no git is running", function()
    local host = setup()
    host.wait = function()
      error("waited")
    end
    bridge.leave(host)
  end)
end)
