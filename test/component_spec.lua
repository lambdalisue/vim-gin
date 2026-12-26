local fake_host = require("support.fake_host")
local api = require("gin.api")
local component = require("gin.component")

local function setup(opts)
  local host = fake_host.new(opts or { cwd = "/repo", dirs = { "/repo", "/repo/.git" } })
  local gin = api.new(function()
    return host
  end)
  return host, gin
end

local function ok(stdout)
  return { code = 0, stdout = stdout, stderr = "" }
end

---Answer a whole refresh: the branch, then its upstream and how far they are
---apart.
local function answer(host, branch, upstream)
  host.finish(ok(branch .. "\n"))
  host.finish(ok(upstream .. "\n"))
end

describe("gin.component", function()
  it("runs git only after the read, and tells what it found then", function()
    local host, gin = setup()
    assert.equal("", gin.component("branch"))
    assert.equal(0, #host.runs)
    host.fire_timers()
    answer(host, "main", "origin/main\031ahead 2, behind 1")
    assert.equal("main", gin.component("branch"))
    assert.equal("origin/main", gin.component("upstream"))
    assert.equal("↑2↓1", gin.component("traffic"))
    assert.equal("", gin.component("state"))
    assert.equal("repo", gin.component("worktree"))
    assert.equal("/repo", gin.component("root"))
    assert.same({ "GinComponentPost" }, host.events)
  end)

  it("names the commit when no branch is checked out", function()
    local host, gin = setup()
    gin.component("branch")
    host.fire_timers()
    host.finish({ code = 1, stdout = "", stderr = "" })
    host.finish(ok("abc1234\n"))
    assert.equal("(abc1234)", gin.component("branch"))
    assert.equal("", gin.component("upstream"))
    assert.equal("", gin.component("traffic"))
  end)

  it("names the branch being rebased and how far it got", function()
    local host, gin = setup()
    host.fs["/repo/.git/rebase-merge/head-name"] = "refs/heads/topic\n"
    host.fs["/repo/.git/rebase-merge/msgnum"] = "1\n"
    host.fs["/repo/.git/rebase-merge/end"] = "2\n"
    gin.component("state")
    host.fire_timers()
    host.finish({ code = 1, stdout = "", stderr = "" })
    host.finish(ok("abc1234\n"))
    assert.equal("REBASE 1/2", gin.component("state"))
    assert.equal("topic", gin.component("branch"))
  end)

  it("fires the event only when something changed", function()
    local host, gin = setup()
    gin.component("branch")
    host.fire_timers()
    answer(host, "main", "\031")
    component.touch(gin, host, true)
    answer(host, "main", "\031")
    assert.equal(1, #host.events)
    component.touch(gin, host, true)
    answer(host, "topic", "\031")
    assert.equal(2, #host.events)
  end)

  it("refreshes once more when asked while a refresh is running", function()
    local host, gin = setup()
    gin.component("branch")
    host.fire_timers()
    component.touch(gin, host, true)
    component.touch(gin, host, true)
    answer(host, "main", "\031")
    answer(host, "topic", "\031")
    assert.equal(4, #host.runs)
    assert.equal("topic", gin.component("branch"))
  end)

  it("leaves a worktree alone whose components nobody reads", function()
    local host, gin = setup()
    component.touch(gin, host, true)
    assert.equal(0, #host.runs)
  end)

  it("refreshes what was found long ago as it is read", function()
    local host, gin = setup()
    gin.component("branch")
    host.fire_timers()
    answer(host, "main", "\031")
    gin.component("branch")
    assert.equal(0, #host.timers)
    host.clock = 60000
    assert.equal("main", gin.component("branch"))
    host.fire_timers()
    assert.equal(3, #host.runs)
  end)

  it("is empty outside any worktree, and for a name it does not know", function()
    local host, gin = setup({ cwd = "/tmp" })
    assert.equal("", gin.component("branch"))
    assert.equal("", gin.component("nothing"))
    assert.equal(0, #host.timers)
  end)
end)
