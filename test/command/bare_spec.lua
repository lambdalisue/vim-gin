local fake_host = require("support.fake_host")
local bare = require("gin.command.bare")

local PLAIN = {
  "git",
  "--no-pager",
  "-c",
  "color.ui=false",
  "-c",
  "color.diff=false",
  "-c",
  "color.status=false",
  "-c",
  "color.branch=false",
}

local function plain(...)
  local argv = {}
  for _, a in ipairs(PLAIN) do
    argv[#argv + 1] = a
  end
  for _, a in ipairs({ ... }) do
    argv[#argv + 1] = a
  end
  return argv
end

local function ok(stdout, stderr)
  return { code = 0, stdout = stdout or "", stderr = stderr or "" }
end

describe("gin.command.bare.command", function()
  it("splits the typed line with shell-like quoting before running git", function()
    local host = fake_host.new()
    bare.command(host, [[commit -m "feat: add parser" --trailer 'a|b']])
    assert.same(plain("commit", "-m", "feat: add parser", "--trailer", "a|b"), host.runs[1].argv)
  end)

  it("rejects an unterminated quote without running git", function()
    local host = fake_host.new()
    assert.has_error(function()
      bare.command(host, [[commit -m "wip]])
    end, "gin: unterminated quote")
    assert.same({}, host.runs)
  end)

  it("leaves the leading ++ options out of what git receives", function()
    local host = fake_host.new()
    host.results = { ok() }
    bare.command(host, "++wait status")
    assert.same(plain("status"), host.runs[1].argv)
  end)

  it("waits for git with ++wait", function()
    local host = fake_host.new()
    host.results = { ok("done\n") }
    bare.command(host, "++wait status")
    assert.is_true(host.runs[1].finished)
  end)

  it("runs bare git for an empty line", function()
    local host = fake_host.new()
    bare.command(host, "")
    assert.same(plain(), host.runs[1].argv)
  end)

  it("rejects an unknown ++ option without running git", function()
    local host = fake_host.new()
    assert.has_error(function()
      bare.command(host, "++wiat status")
    end, "gin: unknown option ++wiat")
    assert.same({}, host.runs)
  end)
end)

describe("gin.command.bare.run", function()
  describe("what it runs", function()
    it("runs git with the arguments unchanged, after flags that keep output plain", function()
      local host = fake_host.new()
      bare.run(host, { "log", "-n", "5", "--color=always" }, {})
      assert.same(plain("log", "-n", "5", "--color=always"), host.runs[1].argv)
    end)

    it("passes ++-looking arguments to git, as options come in opts", function()
      local host = fake_host.new()
      bare.run(host, { "++wait" }, {})
      assert.same(plain("++wait"), host.runs[1].argv)
    end)

    it("runs where gin.git would run", function()
      local host =
        fake_host.new({ bufname = "/repo/a.txt", dirs = { "/repo/.git", "/lib/.git", "/lib/src" } })
      bare.run(host, { "status" }, {})
      bare.run(host, { "status" }, { cwd = "/lib/src" })
      assert.equal("/repo", host.runs[1].cwd)
      assert.equal("/lib", host.runs[2].cwd)
    end)

    it("takes no optional-locks flag, as the command may be there to write", function()
      local host = fake_host.new()
      bare.run(host, { "status" }, {})
      assert.same(plain("status"), host.runs[1].argv)
    end)

    it("hands stdin to git", function()
      local host = fake_host.new()
      bare.run(host, { "commit", "-F", "-" }, { stdin = "feat: x\n" })
      assert.equal("feat: x\n", host.runs[1].stdin)
    end)

    it("hands over the lines of stderr as git prints them", function()
      local host = fake_host.new()
      local seen = {}
      bare.run(host, { "fetch" }, {
        on_stderr = function(line)
          seen[#seen + 1] = line
        end,
      })
      host.runs[1].on_stderr("From /a")
      assert.same({ "From /a" }, seen)
    end)
  end)

  describe("what it shows", function()
    it("echoes stdout, then stderr, without the final newline", function()
      local host = fake_host.new()
      bare.run(host, { "commit" }, {})
      host.finish(ok("out\n", "[main abc] x\n"))
      assert.same({ { text = "out\n[main abc] x" } }, host.messages)
    end)

    it("echoes in the error highlight when git fails", function()
      local host = fake_host.new()
      bare.run(host, { "nonsense" }, {})
      host.finish({ code = 2, stdout = "", stderr = "git: 'nonsense' is not a git command\n" })
      assert.same(
        { { text = "git: 'nonsense' is not a git command", hl = "ErrorMsg" } },
        host.messages
      )
    end)

    it("echoes nothing with quiet unless git fails, and still fires GinCommandPost", function()
      local host = fake_host.new()
      bare.run(host, { "commit", "-F", "-" }, { quiet = true })
      host.finish(ok("", "[main abc] x\n"))
      assert.same({}, host.messages)
      host.fire_timers()
      assert.same({ "GinCommandPost" }, host.events)
      bare.run(host, { "commit", "-F", "-" }, { quiet = true })
      host.finish({ code = 1, stdout = "", stderr = "Error: pathspec\n" })
      assert.same({ { text = "Error: pathspec", hl = "ErrorMsg" } }, host.messages)
    end)

    it("echoes nothing at all with silent, failures included, for the caller to tell", function()
      local host = fake_host.new()
      bare.run(host, { "fetch" }, { silent = true })
      host.finish({ code = 1, stdout = "", stderr = "Error: no such remote\n" })
      assert.same({}, host.messages)
    end)

    it("echoes a line git drew again and again as it was drawn last, without escapes", function()
      local host = fake_host.new()
      bare.run(host, { "rebase" }, {})
      host.finish(ok("", "Rebasing (1/2)\rRebasing (2/2)\r\27[KSuccessfully rebased.\n"))
      assert.same({ { text = "Successfully rebased." } }, host.messages)
    end)

    it("echoes nothing when git prints nothing", function()
      local host = fake_host.new()
      bare.run(host, { "commit", "--quiet" }, {})
      host.finish(ok())
      assert.same({}, host.messages)
    end)
  end)

  describe("when it returns", function()
    it("returns before git finishes", function()
      local host = fake_host.new()
      bare.run(host, { "status" }, {})
      assert.is_nil(host.runs[1].finished)
      assert.same({}, host.messages)
    end)

    it("returns after git finishes with wait", function()
      local host = fake_host.new()
      host.results = { ok("done\n") }
      bare.run(host, { "status" }, { wait = true })
      assert.is_true(host.runs[1].finished)
      assert.same({ { text = "done" } }, host.messages)
    end)

    it("hands the result to on_exit after echoing", function()
      local host = fake_host.new()
      local seen
      bare.run(host, { "commit" }, {}, function(result)
        seen = { result = result, messages = #host.messages }
      end)
      host.finish(ok("out\n"))
      assert.same({ result = ok("out\n"), messages = 1 }, seen)
    end)
  end)

  describe("GinCommandPost", function()
    it("fires once git finishes", function()
      local host = fake_host.new()
      bare.run(host, { "commit" }, {})
      host.fire_timers()
      assert.same({}, host.events)
      host.finish(ok())
      host.fire_timers()
      assert.same({ "GinCommandPost" }, host.events)
    end)

    it("fires after a failed command too, as git may have changed the repository", function()
      local host = fake_host.new()
      bare.run(host, { "rebase" }, {})
      host.finish({ code = 1, stdout = "", stderr = "error\n" })
      host.fire_timers()
      assert.same({ "GinCommandPost" }, host.events)
    end)

    it("fires once for commands that finish close together", function()
      local host = fake_host.new()
      bare.run(host, { "commit" }, {})
      bare.run(host, { "add", "a" }, {})
      host.finish(ok())
      host.finish(ok())
      host.fire_timers()
      assert.same({ "GinCommandPost" }, host.events)
    end)
  end)
end)

describe("gin.command.bare.complete", function()
  local function complete(line, command)
    return bare.complete(line, #line, command)
  end

  it("offers the ++ options of the command", function()
    assert.same({ "++wait", "++worktree=" }, complete("Gin ++"))
    assert.same({ "++wait", "++worktree=" }, complete("vertical Gin ++w"))
    assert.same({
      "++enc=",
      "++encoding=",
      "++ff=",
      "++fileformat=",
      "++filetype=",
      "++monochrome",
      "++opener=",
      "++processor=",
      "++worktree=",
    }, complete("GinBuffer ++", require("gin.command.buffer").COMMAND))
  end)

  it("offers them until git's own arguments start", function()
    local command = require("gin.command.buffer").COMMAND
    assert.same({ "++opener=" }, complete("GinBuffer ++monochrome ++op", command))
    assert.same({}, complete("Gin commit ++"))
    assert.same({}, complete("Gin "))
    assert.same({}, complete("Gin com"))
  end)
end)
