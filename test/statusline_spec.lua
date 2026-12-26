require("support.probe")
local fake_host = require("support.fake_host")
local api = require("gin.api")
local view = require("gin.view")
local selection = require("gin.selection")
local statusline = require("gin.statusline")

local NAME = "gin:///home/me/repo;view=probe#"

local function setup()
  local host = fake_host.new({ cwd = "/home/me/repo", dirs = { "/home/me/repo/.git" } })
  local gin = api.new(function()
    return host
  end)
  return host, gin
end

describe("the statusline of a view", function()
  it("names the view, leaving the git command out", function()
    local host, gin = setup()
    local bufnr = host.load(NAME)
    view.read(gin, host, bufnr, NAME)
    host.finish({ code = 0, stdout = "kkk\tx\n", stderr = "" })
    assert.same({ view = "probe", editable = false, selected = 0 }, statusline.parts(host, bufnr))
  end)

  it("tells the commit under the cursor once git told of those around it", function()
    local host, gin = setup()
    local bufnr = host.load(NAME)
    view.read(gin, host, bufnr, NAME)
    host.finish({ code = 0, stdout = "kkk\tx\n=\ty\nzzz\tz\n-\t|\n", stderr = "" })
    assert.is_nil(assert(statusline.parts(host, bufnr, gin, 2)).commit)
    assert.is_nil(assert(statusline.parts(host, bufnr, gin, 3)).commit)
    host.fire_timers()
    local asked = 0
    for _, run in ipairs(host.runs) do
      if run.stdin then
        asked = asked + 1
        assert.equal("kkk\nzzz\n", run.stdin)
        run.on_exit({
          code = 0,
          stdout = "kkk\031k\031A\031a@x\031one\nzzz\031z\031B\031b@x\031two\n",
          stderr = "",
        })
      end
    end
    assert.equal(1, asked)
    assert.equal(1, host.redraws)
    assert.same(
      { short = "z", author = "B", email = "b@x", subject = "two" },
      assert(statusline.parts(host, bufnr, nil, 3)).commit
    )
    assert.is_nil(assert(statusline.parts(host, bufnr, gin, 4)).commit)
  end)

  it("asks no more about a commit git does not tell of", function()
    local host, gin = setup()
    local bufnr = host.load(NAME)
    view.read(gin, host, bufnr, NAME)
    host.finish({ code = 0, stdout = "qqq\tx\n", stderr = "" })
    for _ = 1, 3 do
      statusline.parts(host, bufnr, gin, 1)
      host.fire_timers()
      for _, run in ipairs(host.runs) do
        if run.stdin and not run.told then
          run.told = true
          run.on_exit({ code = 128, stdout = "", stderr = "fatal: bad object\n" })
        end
      end
    end
    local asked = 0
    for _, run in ipairs(host.runs) do
      asked = asked + (run.stdin and 1 or 0)
    end
    assert.equal(1, asked)
    assert.equal(0, host.redraws)
  end)

  it("tells how many commits are selected, and the worktree when asked", function()
    local host, gin = setup()
    local bufnr = host.load(NAME)
    view.read(gin, host, bufnr, NAME)
    host.finish({ code = 0, stdout = "kkk\tx\n", stderr = "" })
    selection.toggle(host, "/home/me/repo", { "kkk", "zzz" })
    local parts = assert(statusline.parts(host, bufnr, gin))
    assert.equal(2, parts.selected)
    assert.same({ root = "repo", branch = "", traffic = "", state = "" }, parts.here)
  end)

  it("is nothing for a buffer that is no view, or one not read yet", function()
    local host = setup()
    assert.is_nil(statusline.parts(host, host.load("/home/me/repo/a.lua")))
    assert.is_nil(statusline.parts(host, host.load(NAME)))
  end)
end)
