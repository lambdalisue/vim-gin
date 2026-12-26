require("support.probe")
local fake_host = require("support.fake_host")
local api = require("gin.api")
local view = require("gin.view")
local action = require("gin.action")

package.preload["gin.view.folding"] = function()
  return {
    command = { "folding" },
    filetype = "gin-folding",
    decorate = function(meta)
      meta.data.folds = { { 1, #meta.lines } }
      meta.data.annotations = { { { text = "1", style = { fg = 2 } }, { text = " " } } }
    end,
  }
end
view.register("folding")

local FORMAT = require("support.probe").FORMAT

local function setup()
  local host = fake_host.new({ cwd = "/repo", dirs = { "/repo", "/repo/.git" } })
  local gin = api.new(function()
    return host
  end)
  return host, gin
end

local function ok(stdout)
  return { code = 0, stdout = stdout, stderr = "" }
end

local NAME = "gin:///repo;view=probe#-n 5"

---The git words after the global options vim-gin always adds.
local function words(run)
  local w = {}
  for i = 6, #run.argv do
    w[#w + 1] = run.argv[i]
  end
  return w
end

describe("gin.view.read of a view", function()
  it("runs its command with its flags before the user's arguments", function()
    local host, gin = setup()
    view.read(gin, host, host.load(NAME), NAME)
    assert.same({ "log", FORMAT, "-n", "5" }, words(host.runs[1]))
  end)

  it("shows the text as the view has it, and keeps what each line stands for", function()
    local host, gin = setup()
    local bufnr = host.load(NAME)
    view.read(gin, host, bufnr, NAME)
    host.finish(ok("kkk\tfirst\n=\tmore\n-\tnote\n"))
    assert.same({ "first", "more", "note" }, host.rendered[bufnr].lines)
    assert.equal("gin-probe", host.rendered[bufnr].filetype)
    local meta = assert(view.meta(host, bufnr))
    assert.same({ { "kkk" }, { "kkk" }, false }, meta.entries)
    assert.equal(meta.entries[1], meta.entries[2])
    assert.equal("probe", meta.view)
  end)

  it("hands the folds and the annotations it computed to the host", function()
    local host, gin = setup()
    local name = "gin:///repo;view=folding#"
    local bufnr = host.load(name)
    view.read(gin, host, bufnr, name)
    host.finish(ok("a\nb\n"))
    local shown = host.rendered[bufnr]
    assert.same({ { 1, 2 } }, shown.folds)
    assert.same({ { { text = "1", group = "GinAnsiF2" }, { text = " " } } }, shown.annotations)
    assert.same({ GinAnsiF2 = { fg = 2 } }, shown.groups)
  end)
end)

describe("gin.view.read with a processor", function()
  local PROCESSED = [[gin:///repo;processor=delta\ --paging\ never#diff]]
  local name = PROCESSED:gsub("\\", "")

  it("shows what the processor makes of git's output", function()
    local host, gin = setup()
    local bufnr = host.load(name)
    view.read(gin, host, bufnr, name)
    host.finish(ok("raw\n"))
    assert.same({ "delta", "--paging", "never" }, host.runs[2].argv)
    assert.equal("raw\n", host.runs[2].stdin)
    assert.equal("/repo", host.runs[2].cwd)
    host.finish(ok("made up\n"))
    assert.same({ "made up" }, host.rendered[bufnr].lines)
  end)

  it("shows what git reported when git fails, without the processor", function()
    local host, gin = setup()
    local bufnr = host.load(name)
    view.read(gin, host, bufnr, name)
    host.finish({ code = 128, stdout = "", stderr = "fatal: bad revision\n" })
    assert.equal(1, #host.runs)
    assert.same({ "fatal: bad revision" }, host.rendered[bufnr].lines)
  end)

  it("shows what the processor reported when it fails", function()
    local host, gin = setup()
    local bufnr = host.load(name)
    view.read(gin, host, bufnr, name)
    host.finish(ok("raw\n"))
    host.finish({ code = -1, stdout = "", stderr = "no such command: delta\n" })
    assert.same({ "no such command: delta" }, host.rendered[bufnr].lines)
  end)
end)

describe("gin.view.read ordering", function()
  it("keeps only the result of the latest read", function()
    local host, gin = setup()
    local bufnr = host.load("gin:///repo#log")
    view.read(gin, host, bufnr, "gin:///repo#log")
    view.read(gin, host, bufnr, "gin:///repo#log")
    -- The newer read finishes first; the older one must not overwrite it.
    host.runs[2].on_exit(ok("new\n"))
    host.runs[1].on_exit(ok("old\n"))
    assert.same({ "new" }, host.rendered[bufnr].lines)
  end)

  it("writes nothing to a buffer that was closed meanwhile", function()
    local host, gin = setup()
    local bufnr = host.load("gin:///repo#log")
    view.read(gin, host, bufnr, "gin:///repo#log")
    host.loaded = {}
    host.finish(ok("late\n"))
    assert.is_nil(host.rendered[bufnr])
    assert.is_nil(view.meta(host, bufnr))
  end)

  it("forgets an unloaded buffer, ignoring a read still running for it", function()
    local host, gin = setup()
    local bufnr = host.load("gin:///repo#log")
    view.read(gin, host, bufnr, "gin:///repo#log")
    host.finish(ok("first\n"))
    view.read(gin, host, bufnr, "gin:///repo#log")
    view.forget(host, bufnr)
    assert.is_nil(view.meta(host, bufnr))
    host.finish(ok("late\n"))
    assert.same({ "first" }, host.rendered[bufnr].lines)
    assert.is_nil(view.meta(host, bufnr))
  end)

  it("writes nothing to a buffer that now holds another name", function()
    local host, gin = setup()
    local bufnr = host.load("gin:///repo#log")
    view.read(gin, host, bufnr, "gin:///repo#log")
    host.loaded[1].name = "/repo/other.txt"
    host.finish(ok("late\n"))
    assert.is_nil(host.rendered[bufnr])
  end)
end)

describe("gin.view.read again", function()
  local FOLDING = "gin:///repo;view=folding#"

  local function reread(host, gin, bufnr, stdout)
    view.read(gin, host, bufnr, FOLDING)
    host.finish(ok(stdout))
    return host.rendered[bufnr]
  end

  it(
    "tells the host the first read since the buffer was loaded, to set its filetype up anew",
    function()
      local host, gin = setup()
      local bufnr = host.load("gin:///repo#log")
      view.read(gin, host, bufnr, "gin:///repo#log")
      host.finish(ok("a\n"))
      assert.is_true(host.rendered[bufnr].fresh)
      view.read(gin, host, bufnr, "gin:///repo#log")
      host.finish(ok("a\n"))
      assert.is_false(host.rendered[bufnr].fresh)
      view.forget(host, bufnr)
      view.read(gin, host, bufnr, "gin:///repo#log")
      host.finish(ok("a\n"))
      assert.is_true(host.rendered[bufnr].fresh)
    end
  )

  it("maps the actions once, and again after the buffer was unloaded", function()
    local host, gin = setup()
    local bufnr = host.load(FOLDING)
    reread(host, gin, bufnr, "a\n")
    host.defined = {}
    reread(host, gin, bufnr, "a\n")
    assert.is_nil(host.defined[bufnr])
    view.forget(host, bufnr)
    reread(host, gin, bufnr, "a\n")
    assert.truthy(host.defined[bufnr])
  end)

  it(
    "maps the default keys and motions of the view, split the way the user splits diffs",
    function()
      local host, gin = setup()
      host.vertical_split = true
      local bufnr = host.load(FOLDING)
      reread(host, gin, bufnr, "a\n")
      assert.same({
        view = "folding",
        keys = action.keys(view.get("folding"), true),
        motions = require("gin.view.block").keys(view.get("folding")),
      }, host.keys[bufnr])
    end
  )
end)

describe("gin.view.name", function()
  it("records the view in the name, but not for the raw view", function()
    local host, gin = setup()
    assert.equal("gin:///repo;view=probe#-n 5", view.name(gin, host, "probe", { "-n", "5" }, {}))
    assert.equal("gin:///repo#log", view.name(gin, host, "buffer", { "log" }, {}))
  end)

  it("rejects a view it does not know", function()
    local host, gin = setup()
    assert.has_error(function()
      view.name(gin, host, "nope", {}, {})
    end, "gin: unknown view: nope")
  end)
end)

describe("the title of a vim-gin buffer", function()
  local function title(name)
    local host, gin = setup()
    local bufnr = host.load(name)
    view.read(gin, host, bufnr, name)
    host.finish(ok(""))
    return host.rendered[bufnr].title
  end

  it("names the git command shown, without the worktree", function()
    assert.equal("git log -n 5", title(NAME))
    assert.equal("git log --no-graph", title("gin:///repo#log --no-graph"))
  end)

  it("cuts full object IDs and quotes words with spaces", function()
    local id = ("30c5cb31"):rep(5)
    assert.equal("git show 30c5cb3130c5", title("gin:///repo#show " .. id))
    assert.equal("git show 30c5cb31", title("gin:///repo#show 30c5cb31"))
    assert.equal([[git show 'HEAD:my file.txt']], title([[gin:///repo#show HEAD:my\ file.txt]]))
  end)
end)

describe("gin.view.cursor_moved", function()
  local function read(host, gin, name, stdout)
    local bufnr = host.load(name)
    view.read(gin, host, bufnr, name)
    host.finish(ok(stdout))
    return bufnr
  end

  it("highlights every line of the entry under the cursor, the graph below it aside", function()
    local host, gin = setup()
    local bufnr = read(host, gin, NAME, "aaa\tx\n=\t| a\n=\t|/\nbbb\ty\n")
    host.cursors[bufnr] = 2
    view.cursor_moved(host, bufnr)
    assert.same({ 1, 2 }, host.highlighted[bufnr])
    host.cursors[bufnr] = 3
    view.cursor_moved(host, bufnr)
    assert.equal(false, host.highlighted[bufnr])
  end)

  it("highlights every line the commit under the cursor wrote, where they lie apart", function()
    local host, gin = setup()
    local name = "gin:///repo;view=lines#a.lua"
    local bufnr = read(host, gin, name, "aaa 1) x\nbbb 2) y\naaa 3) z\n")
    host.cursors[bufnr] = 3
    view.cursor_moved(host, bufnr)
    assert.same({ 1, 3 }, host.commit_highlighted[bufnr])
  end)
end)
