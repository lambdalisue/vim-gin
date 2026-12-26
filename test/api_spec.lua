local fake_host = require("support.fake_host")
local api = require("gin.api")

local function ok(stdout)
  return { code = 0, stdout = stdout or "", stderr = "" }
end

describe("gin.api.new", function()
  it("runs git on the host it is given", function()
    local host = fake_host.new()
    host.results = { ok("out\n") }
    local gin = api.new(function()
      return host
    end)
    assert.same(ok("out\n"), gin.git({ "log" }))
    assert.same("log", host.runs[1].argv[#host.runs[1].argv])
  end)

  it("runs commands that echo and fire GinCommandPost on that host", function()
    local host = fake_host.new()
    host.results = { ok("done\n") }
    local gin = api.new(function()
      return host
    end)
    gin.command({ "commit" }, { wait = true })
    host.fire_timers()
    assert.same({ { text = "done" } }, host.messages)
    assert.same({ "GinCommandPost" }, host.events)
  end)

  it("finds worktree roots on that host", function()
    local host = fake_host.new({ cwd = "/repo/sub", dirs = { "/repo/.git" } })
    local gin = api.new(function()
      return host
    end)
    assert.equal("/repo", gin.root())
  end)

  it("asks for the host only when a function is called", function()
    api.new(function()
      error("asked too early")
    end)
  end)
end)
