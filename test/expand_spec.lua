local fake_host = require("support.fake_host")
local expand = require("gin.expand")

describe("gin.expand.path", function()
  it("names the file of the buffer relative to its worktree root", function()
    local host = fake_host.new({ bufname = "/repo/src/a.lua", dirs = { "/repo/.git" } })
    assert.equal("src/a.lua", expand.path(host))
  end)

  it("follows a symlinked buffer into its worktree", function()
    local host = fake_host.new({
      bufname = "/home/a.lua",
      links = { ["/home/a.lua"] = "/repo/a.lua" },
      dirs = { "/repo/.git" },
    })
    assert.equal("a.lua", expand.path(host))
  end)

  it("keeps the path as it is outside any worktree", function()
    local host = fake_host.new({ bufname = "/tmp/a.txt" })
    assert.equal("/tmp/a.txt", expand.path(host))
  end)

  it("refuses in a vim-gin buffer, which is no file", function()
    local host = fake_host.new({ bufname = "gin:///repo#log" })
    assert.has_error(function()
      expand.path(host)
    end, "gin: % stands for no file in this buffer")
  end)

  it("refuses in a buffer without a name", function()
    local host = fake_host.new()
    assert.has_error(function()
      expand.path(host)
    end, "gin: % stands for no file, as the buffer has no name")
  end)
end)
