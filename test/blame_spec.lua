local blame = require("gin.blame")

local A, B, ZERO = ("a"):rep(40), ("b"):rep(40), ("0"):rep(40)

local PORCELAIN = table.concat({
  A .. " 1 1 1",
  "author Alice",
  "summary previous " .. B .. " x",
  "previous " .. B .. ' "\\346\\227\\245.txt"',
  "filename a.txt",
  "\tone",
  ZERO .. " 2 2 1",
  "author Not Committed Yet",
  "filename a.txt",
  "\t",
  A .. " 7 3",
  "\t\ttab",
  "",
}, "\n")

describe("gin.blame", function()
  it("tells the commit of each line, also of one told of before", function()
    local lines = blame.parse(PORCELAIN)
    assert.same({
      id = A,
      original = 1,
      number = 1,
      path = "a.txt",
      previous = B,
      previous_path = "日.txt",
      content = "one",
    }, lines[1])
    assert.is_nil(lines[2].id)
    assert.equal("", lines[2].content)
    assert.equal(A, lines[3].id)
    assert.equal(7, lines[3].original)
    assert.equal("\ttab", lines[3].content)
  end)

  it("splits what git shows into the file and what is told of its lines", function()
    local texts, told = blame.split({
      "aaaaaaaa (Alice 1) one",
      "00000000 (Not   2) ",
      "aaaaaaaa (Alice 3) \ttab",
    }, {}, blame.parse(PORCELAIN))
    assert.same({ "one", "", "\ttab" }, texts)
    assert.same({
      { text = "aaaaaaaa", style = { fg = 3 } },
      { text = " (Alice 1)", style = { fg = 8 } },
    }, assert(told)[1])
  end)

  it("keeps the colors git gives", function()
    local _, told = blame.split({ "aaaaaaaa 1) one" }, {
      { line = 1, col = 1, end_col = 9, style = { fg = 6 } },
    }, { { content = "one", original = 1, number = 1, path = "a" } })
    assert.same({ { text = "aaaaaaaa", style = { fg = 6 } }, { text = " 1)" } }, assert(told)[1])
  end)

  it("tells what stands before a line though it starts with no ID", function()
    local _, told = blame.split(
      { "         (Me 1) one" },
      {},
      { { content = "one", original = 1, number = 1, path = "a" } }
    )
    assert.same(
      { { text = "", style = { fg = 3 } }, { text = "         (Me 1)", style = { fg = 8 } } },
      assert(told)[1]
    )
  end)

  it("splits a file that has colors of its own", function()
    local texts = blame.split(
      { "aaaaaaaa 1) red" },
      {},
      { { content = "\27[31mred\27[m", original = 1, number = 1, path = "a" } }
    )
    assert.same({ "\27[31mred\27[m" }, texts)
  end)

  it("finds the row of a line of the file where a part of it is shown", function()
    local part = { { number = 13 }, { number = 14 }, { number = 20 } }
    assert.same({ 1, 2, 3, 3 }, {
      blame.row(part, 2),
      blame.row(part, 14),
      blame.row(part, 15),
      blame.row(part, 30),
    })
    assert.same({ "-w", "-s" }, blame.whole({ "-L", "1,2", "-w", "-L3,4", "-s" }))
  end)

  it("splits nothing when the two do not tell of the same lines", function()
    assert.is_nil(blame.split({ "x" }, {}, {}))
    assert.is_nil(
      blame.split(
        { "aaaa 1) two" },
        {},
        { { content = "one", original = 1, number = 1, path = "a" } }
      )
    )
  end)

  it("follows a line back over a diff", function()
    -- Two lines put before line 1, line 3 made two, lines 5 and 6 taken out.
    local changed = "@@ -0,0 +1,2 @@\n+a\n+b\n@@ -3 +5,2 @@\n-c\n+d\n+e\n@@ -5,2 +7,0 @@\n-f\n-g\n"
    local expected = { [1] = 1, [2] = 1, [3] = 1, [4] = 2, [5] = 3, [6] = 3, [7] = 4, [8] = 7 }
    for number, origin in pairs(expected) do
      assert.equal(origin, blame.origin(changed, number), "line " .. number)
    end
  end)
end)
