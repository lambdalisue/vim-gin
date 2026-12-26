local fake_host = require("support.fake_host")
local api = require("gin.api")
local buffer = require("gin.command.buffer")
local view = require("gin.view")

local ESC = "\27"

local function setup(opts)
  local host = fake_host.new(opts or { cwd = "/repo", dirs = { "/repo", "/repo/.git" } })
  local gin = api.new(function()
    return host
  end)
  return host, gin
end

local function ok(stdout, stderr)
  return { code = 0, stdout = stdout or "", stderr = stderr or "" }
end

describe("gin.command.buffer.open", function()
  it("names the buffer after the worktree, the options and the arguments", function()
    local host, gin = setup()
    buffer.open(
      gin,
      host,
      { "log", "-n", "5" },
      { monochrome = true, filetype = "x", processor = "delta -s" }
    )
    assert.equal(
      "gin:///repo;filetype=x;monochrome;processor=delta -s#log -n 5",
      host.opened[1].name
    )
  end)

  it("opens it with the opener and modifiers given", function()
    local host, gin = setup()
    buffer.open(gin, host, { "log" }, { opener = "vsplit", mods = "botright" })
    assert.same({ name = "gin:///repo#log", opener = "vsplit", mods = "botright" }, host.opened[1])
  end)

  it("names the buffer after the worktree of the given directory", function()
    local host, gin = setup({ cwd = "/", dirs = { "/repo", "/repo/sub", "/repo/.git" } })
    buffer.open(gin, host, { "log" }, { cwd = "/repo/sub" })
    assert.equal("gin:///repo#log", host.opened[1].name)
  end)

  it("names the buffer after the current directory outside any worktree", function()
    local host, gin = setup({ cwd = "/tmp", dirs = { "/tmp" } })
    buffer.open(gin, host, { "version" }, {})
    assert.equal("gin:///tmp#version", host.opened[1].name)
  end)

  it("leaves reading a buffer it has just created to the editor", function()
    local host, gin = setup()
    buffer.open(gin, host, { "log" }, { reload = true })
    assert.same({}, host.runs)
  end)

  it("reads an open buffer again when told to reload", function()
    local host, gin = setup()
    buffer.open(gin, host, { "log" }, {})
    buffer.open(gin, host, { "log" }, { reload = true })
    host.finish(ok("fresh\n"))
    assert.same({ "fresh" }, host.rendered[1].lines)
  end)
end)

describe("gin.view.read of the raw view", function()
  it("shows what git prints, with its colors as highlights", function()
    local host, gin = setup()
    local bufnr = host.load("gin:///repo#log")
    view.read(gin, host, bufnr, "gin:///repo#log")
    host.finish(ok(ESC .. "[1;31mabc" .. ESC .. "[0m def\nsecond\n"))
    local argv = host.runs[1].argv
    assert.equal("color.ui=always", argv[4])
    assert.equal("log", argv[#argv])
    assert.equal("/repo", host.runs[1].cwd)
    assert.same({
      lines = { "abc def", "second" },
      highlights = { { line = 1, col = 1, end_col = 4, group = "GinAnsiF1b" } },
      groups = { GinAnsiF1b = { fg = 1, bold = true } },
      filetype = "gin-buffer",
      title = "git log",
      fresh = true,
    }, host.rendered[bufnr])
  end)

  it("asks git for no colors with monochrome", function()
    local host, gin = setup()
    local bufnr = host.load("gin:///repo;monochrome#log")
    view.read(gin, host, bufnr, "gin:///repo;monochrome#log")
    host.finish(ok("plain\n"))
    assert.equal("color.ui=false", host.runs[1].argv[4])
    assert.same({}, host.rendered[bufnr].highlights)
  end)

  it("sets the filetype given", function()
    local host, gin = setup()
    local bufnr = host.load("gin:///repo;filetype=diff#diff")
    view.read(gin, host, bufnr, "gin:///repo;filetype=diff#diff")
    host.finish(ok(""))
    assert.equal("diff", host.rendered[bufnr].filetype)
  end)

  it("shows nothing for empty output, and leaves stderr out when git succeeds", function()
    local host, gin = setup()
    local bufnr = host.load("gin:///repo#gc")
    view.read(gin, host, bufnr, "gin:///repo#gc")
    host.finish(ok("", "warning: something\n"))
    assert.same({}, host.rendered[bufnr].lines)
  end)

  it("shows what git printed on stderr as well when it fails", function()
    local host, gin = setup()
    local bufnr = host.load("gin:///repo#log nope")
    view.read(gin, host, bufnr, "gin:///repo#log nope")
    host.finish({ code = 1, stdout = "partial\n", stderr = "fatal: bad revision\n" })
    assert.same({ "partial", "fatal: bad revision" }, host.rendered[bufnr].lines)
  end)

  it("rejects a name that is not a vim-gin buffer", function()
    local host, gin = setup()
    assert.has_error(function()
      view.read(gin, host, 1, "/repo/file.lua")
    end, "gin: not a vim-gin buffer: /repo/file.lua")
  end)
end)

describe("gin.view.reload", function()
  it("reads every loaded vim-gin buffer again, and nothing else", function()
    local host, gin = setup()
    host.load("gin:///repo#log")
    host.load("/repo/file.lua")
    host.load("gin:///repo#status")
    view.reload(gin, host)
    host.finish(ok("one\n"))
    host.finish(ok("two\n"))
    assert.same({ "one" }, host.rendered[1].lines)
    assert.is_nil(host.rendered[2])
    assert.same({ "two" }, host.rendered[3].lines)
  end)
end)

describe("gin.command.buffer.command", function()
  it("takes the leading ++ options and runs the rest", function()
    local host, gin = setup()
    buffer.command(
      gin,
      host,
      [[++opener=botright\ split ++processor="delta -s" ++monochrome log --format='a | b']],
      {}
    )
    assert.same({
      name = [[gin:///repo;monochrome;processor=delta -s#log --format=a\ |\ b]],
      opener = "botright split",
    }, host.opened[1])
  end)

  it("reloads with a bang and passes the modifiers on", function()
    local host, gin = setup()
    buffer.command(gin, host, "log", { mods = "tab" })
    buffer.command(gin, host, "log", { bang = true, mods = "tab" })
    host.finish(ok("again\n"))
    assert.equal("tab", host.opened[2].mods)
    assert.same({ "again" }, host.rendered[1].lines)
  end)

  it("rejects an unknown ++ option without opening anything", function()
    local host, gin = setup()
    assert.has_error(function()
      buffer.command(gin, host, "++wait log", {})
    end, "gin: unknown option ++wait")
    assert.same({}, host.opened)
  end)
end)
