local bufname = require("gin.bufname")

describe("gin.bufname.format", function()
  it("writes the scheme, the worktree and the arguments", function()
    assert.equal(
      "gin:///repo#log -n 5",
      bufname.format({ scheme = "gin", root = "/repo", argv = { "log", "-n", "5" } })
    )
  end)

  it("writes parameters sorted, a flag without a value", function()
    assert.equal(
      "gin:///repo;filetype=x;monochrome#log",
      bufname.format({
        scheme = "gin",
        root = "/repo",
        params = { monochrome = true, filetype = "x" },
        argv = { "log" },
      })
    )
  end)

  it("quotes arguments the way :Gin reads them", function()
    assert.equal(
      [[gin:///repo#commit -m feat:\ add\ \"x\"]],
      bufname.format({
        scheme = "gin",
        root = "/repo",
        argv = { "commit", "-m", 'feat: add "x"' },
      })
    )
  end)

  it("escapes the characters that separate the parts", function()
    assert.equal(
      "gin:///a%3Bb%23c%25d;k%3D=v%3B#log",
      bufname.format({
        scheme = "gin",
        root = "/a;b#c%d",
        params = { ["k="] = "v;" },
        argv = { "log" },
      })
    )
  end)
end)

describe("gin.bufname.parse", function()
  local cases = {
    { scheme = "gin", root = "/repo", params = {}, argv = {} },
    { scheme = "gin", root = "/repo", params = {}, argv = { "log", "--format=%h|%s" } },
    { scheme = "gin", root = "/repo", params = {}, argv = { "log", "--grep", "", "HEAD" } },
    {
      scheme = "gin",
      root = "/a;b#c%d e",
      params = { monochrome = true, filetype = "gin-buffer", ["k=;#"] = "v=;#%" },
      argv = { "commit", "-m", [[it's "x" \ #y]] },
    },
  }

  for i, case in ipairs(cases) do
    it(("gives back what format took, case %d"):format(i), function()
      assert.same(case, bufname.parse(bufname.format(case)))
    end)
  end

  it("returns nil for a name that is not a vim-gin buffer", function()
    assert.is_nil(bufname.parse("/repo/file.lua"))
    assert.is_nil(bufname.parse("term://~//123:/bin/sh"))
  end)
end)
