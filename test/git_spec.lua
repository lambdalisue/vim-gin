local fake_host = require("support.fake_host")
local git = require("gin.git")

local function ok(stdout)
  return { code = 0, stdout = stdout or "", stderr = "" }
end

describe("gin.git.run", function()
  it("runs git with the arguments after options that keep it to reading plain output", function()
    local host = fake_host.new()
    git.run(host, { "log", "-n", "5" }, {}, function() end)
    assert.same({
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
      "--no-optional-locks",
      "-c",
      "core.quotePath=false",
      "-c",
      "log.showSignature=false",
      "log",
      "-n",
      "5",
    }, host.runs[1].argv)
  end)

  it("asks git for color when told to", function()
    local host = fake_host.new()
    git.run(host, { "log" }, { color = true }, function() end)
    assert.equal("color.ui=always", host.runs[1].argv[4])
  end)

  it("keeps git from asking in a terminal nobody sees", function()
    local host = fake_host.new()
    git.run(host, { "fetch" }, {}, function() end)
    assert.same(
      { GIT_EDITOR = "false", GIT_SEQUENCE_EDITOR = "false", GIT_TERMINAL_PROMPT = "0" },
      host.runs[1].env
    )
  end)

  it("runs in the worktree of the current buffer, like :Gin", function()
    local host = fake_host.new({ cwd = "/other", bufname = "/repo/a.txt", dirs = { "/repo/.git" } })
    git.run(host, { "status" }, {}, function() end)
    assert.equal("/repo", host.runs[1].cwd)
  end)

  it("follows a symlinked buffer to the worktree it points into", function()
    local host = fake_host.new({
      cwd = "/other",
      bufname = "/home/notes.md",
      links = { ["/home/notes.md"] = "/repo/notes.md" },
      dirs = { "/repo/.git", "/other/.git" },
    })
    git.run(host, { "status" }, {}, function() end)
    assert.equal("/repo", host.runs[1].cwd)
  end)

  it("looks from a directory buffer itself, not from its parent", function()
    local host = fake_host.new({
      cwd = "/other",
      bufname = "/repo/",
      dirs = { "/repo", "/repo/.git", "/other/.git" },
    })
    git.run(host, { "status" }, {}, function() end)
    assert.equal("/repo", host.runs[1].cwd)
  end)

  it("runs in the worktree a vim-gin buffer shows", function()
    local host = fake_host.new({
      cwd = "/other",
      bufname = "gin:///repo;monochrome#log",
      dirs = { "/repo", "/repo/.git", "/other/.git" },
    })
    git.run(host, { "commit" }, {}, function() end)
    assert.equal("/repo", host.runs[1].cwd)
  end)

  it("runs in the linked worktree or the submodule a buffer is in", function()
    local host = fake_host.new({ bufname = "/repo/lib/a.txt", dirs = { "/repo/.git" } })
    host.fs["/repo/lib/.git"] = "gitdir: ../.git/modules/lib\n"
    git.run(host, { "status" }, {}, function() end)
    assert.equal("/repo/lib", host.runs[1].cwd)
  end)

  it("falls back to the worktree of the current directory", function()
    local host =
      fake_host.new({ cwd = "/repo/sub", bufname = "/tmp/x.txt", dirs = { "/repo/.git" } })
    git.run(host, { "status" }, {}, function() end)
    assert.equal("/repo", host.runs[1].cwd)
  end)

  it("runs in the current directory outside any worktree", function()
    local host = fake_host.new({ cwd = "/new-project" })
    git.run(host, { "init" }, {}, function() end)
    assert.equal("/new-project", host.runs[1].cwd)
  end)

  it("runs in the worktree that holds the given directory", function()
    local host =
      fake_host.new({ bufname = "/repo/a.txt", dirs = { "/repo/.git", "/lib/.git", "/lib/src" } })
    git.run(host, { "status" }, { cwd = "/lib/src" }, function() end)
    assert.equal("/lib", host.runs[1].cwd)
  end)

  it("takes a relative directory from the current directory", function()
    local host = fake_host.new({ cwd = "/repo/sub", dirs = { "/repo/sub", "/repo/.git" } })
    git.run(host, { "status" }, { cwd = "." }, function() end)
    assert.equal("/repo", host.runs[1].cwd)
  end)

  it("hands a directory that does not exist to git as given, to fail there", function()
    local host = fake_host.new({ cwd = "/", dirs = { "/tmp/.git" } })
    git.run(host, { "init" }, { cwd = "/tmp/missing/.." }, function() end)
    assert.equal("/tmp/missing/..", host.runs[1].cwd)
  end)

  it("runs in the given directory when it is in no worktree", function()
    local host = fake_host.new({ dirs = { "/repo/.git" } })
    git.run(host, { "init" }, { cwd = "/new" }, function() end)
    assert.equal("/new", host.runs[1].cwd)
  end)

  it("hands stdin to git", function()
    local host = fake_host.new()
    git.run(host, { "commit", "-F", "-" }, { stdin = "feat: x\n" }, function() end)
    assert.equal("feat: x\n", host.runs[1].stdin)
  end)

  it("hands over the lines of stderr as git prints them", function()
    local host = fake_host.new()
    local function on_stderr() end
    git.run(host, { "fetch" }, { on_stderr = on_stderr }, function() end)
    assert.equal(on_stderr, host.runs[1].on_stderr)
  end)

  it("adds env to the environment, over what vim-gin sets itself", function()
    local host = fake_host.new()
    git.run(host, { "status" }, { env = { GIT_DIR = "/x", GIT_EDITOR = "ed" } }, function() end)
    assert.equal("/x", host.runs[1].env.GIT_DIR)
    assert.equal("ed", host.runs[1].env.GIT_EDITOR)
  end)

  it("hands the result to on_exit without echoing or firing events", function()
    local host = fake_host.new()
    local got
    git.run(host, { "log" }, {}, function(result)
      got = result
    end)
    host.finish(ok("out\n"))
    host.fire_timers()
    assert.same(ok("out\n"), got)
    assert.same({}, host.messages)
    assert.same({}, host.events)
  end)

  it("returns the result when no on_exit is given", function()
    local host = fake_host.new()
    host.results = { ok("out\n") }
    assert.same(ok("out\n"), git.run(host, { "log" }, {}))
  end)
end)

describe("gin.git.root", function()
  it("returns the worktree of the current buffer or directory", function()
    local host = fake_host.new({ cwd = "/repo/sub", dirs = { "/repo/.git" } })
    assert.equal("/repo", git.root(host))
  end)

  it("returns the worktree that holds the given path", function()
    local host = fake_host.new({ dirs = { "/repo/.git", "/repo/src" } })
    assert.equal("/repo", git.root(host, "/repo/src"))
    assert.equal("/repo", git.root(host, "/repo/src/main.lua"))
  end)

  it("takes a relative path from the current directory", function()
    local host = fake_host.new({ cwd = "/repo/sub", dirs = { "/repo/sub", "/repo/.git" } })
    assert.equal("/repo", git.root(host, "."))
    assert.equal("/repo", git.root(host, "../a.txt"))
  end)

  it("takes .. after a symlink from where the link points", function()
    local host = fake_host.new({
      links = { ["/outside/link"] = "/repo/sub" },
      dirs = { "/repo", "/repo/.git", "/outside/.git" },
    })
    assert.equal("/repo", git.root(host, "/outside/link/.."))
  end)

  it("returns nil outside any worktree", function()
    local host = fake_host.new({ cwd = "/tmp" })
    assert.is_nil(git.root(host))
    assert.is_nil(git.root(host, "/tmp/x"))
  end)
end)
