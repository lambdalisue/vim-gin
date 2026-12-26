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

  it("tells how many commits are selected, and the worktree when asked", function()
    local host, gin = setup()
    local bufnr = host.load(NAME)
    view.read(gin, host, bufnr, NAME)
    host.finish({ code = 0, stdout = "kkk\tx\n", stderr = "" })
    selection.toggle(host, "/home/me/repo", { "kkk", "zzz" })
    local parts = assert(statusline.parts(host, bufnr, true))
    assert.equal(2, parts.selected)
    assert.same({ root = "repo" }, parts.here)
  end)

  it("is nothing for a buffer that is no view, or one not read yet", function()
    local host = setup()
    assert.is_nil(statusline.parts(host, host.load("/home/me/repo/a.lua")))
    assert.is_nil(statusline.parts(host, host.load(NAME)))
  end)
end)
