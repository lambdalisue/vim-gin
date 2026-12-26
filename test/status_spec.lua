local status = require("gin.status")

local function parse(...)
  return status.parse({ ... })
end

describe("gin.status", function()
  it("tells how much of a file goes into the next commit", function()
    local taken = {}
    for i, line in ipairs({ "M  a", " M a", "MM a", "A  a", "AM a", " D a", "D  a", "?? a", " A a" }) do
      taken[i] = parse(line)[1].taken
    end
    assert.are.same({ "all", "none", "part", "all", "part", "none", "all", "none", "none" }, taken)
  end)

  it("tells a conflict, of which nothing is taken yet", function()
    for _, xy in ipairs({ "UU", "AA", "DD", "AU", "UA", "DU", "UD" }) do
      local found = parse(xy .. " a")[1]
      assert.is_true(found.conflict)
      assert.are.equal("none", found.taken)
    end
    assert.is_nil(parse("AD a")[1].conflict)
  end)

  it("reads both paths of a rename", function()
    local found = parse('RM old -> "new name"')[1]
    assert.are.same({ "new name", "old" }, { found.path, found.old })
  end)

  it("reads a path git quoted", function()
    assert.are.equal('a "b"\t\\日本', parse([[ M "a \"b\"\t\\\346\227\245本"]])[1].path)
  end)

  it("keeps an arrow in the name of a file that was not renamed", function()
    assert.are.equal("a -> b", parse('?? "a -> b"')[1].path)
  end)

  it("tells untracked and ignored paths", function()
    local found = parse("?? dir/", "!! out/")
    assert.is_true(found[1].untracked)
    assert.is_true(found[2].ignored)
  end)

  it("finds no path on a line of the branch or of another format", function()
    assert.are.same({}, parse("## main...origin/main [ahead 1]", "", "1 M. N... 100644 a"))
  end)

  it("keeps the line of each path", function()
    assert.are.equal("b", parse("## main", " M a", " M b")[3].path)
  end)
end)
