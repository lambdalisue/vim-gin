local blame = require("gin.blame")

local A, B, ZERO = ("a"):rep(40), ("b"):rep(40), ("0"):rep(40)

local PORCELAIN = table.concat({
  A .. " 1 1 1",
  "author Alice",
  "author-time 1000",
  "boundary",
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
      author = "Alice",
      time = 1000,
      summary = "previous " .. B .. " x",
      boundary = true,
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

  it("takes the byte order mark off the first line of the file alone", function()
    local BOM = "\239\187\191"
    local function shown(number)
      local parsed = { { content = BOM .. "one", original = 1, number = number, path = "a" } }
      return (blame.split({ "aaaaaaaa 1) " .. BOM .. "one" }, {}, parsed))
    end
    assert.same({ "one" }, shown(1))
    -- The first line shown, as with -L, need not be that of the file.
    assert.same({ BOM .. "one" }, shown(2))
  end)

  it("tells the age of a line in one unit, as git rounds it", function()
    local MINUTE, HOUR, DAY = 60, 3600, 86400
    for _, case in ipairs({
      { -5, "in the future" },
      { 1, "1 second ago" },
      { 89, "89 seconds ago" },
      { 90, "2 minutes ago" },
      { 89 * MINUTE, "89 minutes ago" },
      { 2 * HOUR, "2 hours ago" },
      { 35 * HOUR, "35 hours ago" },
      { 2 * DAY, "2 days ago" },
      { 14 * DAY, "2 weeks ago" },
      { 80 * DAY, "3 months ago" },
      { 366 * DAY, "1 year ago" },
      { 3650 * DAY, "10 years ago" },
    }) do
      assert.equal(case[2], blame.age(case[1]))
    end
  end)

  describe("tells who wrote the lines", function()
    local host = {
      width = function(text)
        return #text
      end,
    }
    local glyphs = {
      ellipsis = "~",
      border_top = "-",
      border_top_left = "/",
      border_left = "|",
      border_bottom_left = "\\",
    }

    local function line(id, number, summary, author)
      return { id = id, number = number, summary = summary, author = author or "Me", time = 940 }
    end

    local function told(lines)
      local out = {}
      for i, chunks in ipairs(blame.tell(host, lines, 1000, glyphs)) do
        out[i] = ""
        for _, chunk in ipairs(chunks) do
          out[i] = out[i] .. chunk.text
        end
      end
      return out
    end

    it("once for each run of lines", function()
      assert.same(
        {
          "60 seconds ago  Me  first    8 /",
          "                             9 |",
          "                            10 \\",
          "60 seconds ago  Me  second  11 -",
          "60 seconds ago  Me  first   12 -",
        },
        told({
          line(A, 8, "first"),
          line(A, 9, "first"),
          line(A, 10, "first"),
          line(B, 11, "second"),
          line(A, 12, "first"),
        })
      )
    end)

    it("without a time or a name for one not committed", function()
      assert.same({ "Not committed yet  1 -" }, told({ line(nil, 1, "Version of a from a") }))
    end)

    it("cutting what is long", function()
      local found = told({ line(A, 1, ("s"):rep(50), ("n"):rep(50)) })
      assert.same({ "60 seconds ago  nnnnnnnnnnn~  " .. ("s"):rep(27) .. "~  1 -" }, found)
    end)

    it("on one line, whatever the summary holds", function()
      assert.same({ "60 seconds ago  Me  a b  1 -" }, told({ line(A, 1, "a\tb") }))
    end)

    it("again where lines are left out in between", function()
      assert.same({
        "60 seconds ago  Me  first  1 -",
        "60 seconds ago  Me  first  5 -",
      }, told({ line(A, 1, "first"), line(A, 5, "first") }))
    end)

    it("marking those git looked no further back for, but for the first commit", function()
      local first, second = line(A, 1, "a"), line(B, 2, "b")
      first.boundary, second.boundary = true, true
      assert.same({ A, B }, blame.boundaries({ first, first, second }))
      -- A message may look like a head.
      local cut = "tree x\nparent " .. B .. "\nauthor a\n\nm\n"
      local root = "tree x\nauthor a\n\nparent x\n" .. A .. " commit 5\n"
      blame.look_past_roots(
        { first, second },
        ("%s commit %d\n%s\n%s commit %d\n%s\n"):format(A, #cut, cut, B, #root, root)
      )
      assert.same(
        { "^60 seconds ago  Me  a  1 -", "60 seconds ago   Me  b  2 -" },
        told({ first, second })
      )
    end)
  end)

  it("leaves the form to git where an option chooses it", function()
    for _, options in ipairs({
      { "-s" },
      { "-ws" },
      { "--date=short" },
      { "--date", "short" },
      { "-we" },
      { "--abbrev=4" },
      { "--show-name" },
      { "-M5n" },
      { "--color-lines" },
    }) do
      assert.equal(true, blame.formed(options), options[1])
    end
    for _, options in ipairs({
      {},
      { "-w" },
      { "-M" },
      { "-C5" },
      { "-L", "1,2" },
      { "-Lsub,+3" },
      { "-S", "-s" },
      { "--ignore-rev=ab" },
      { "--first-parent" },
    }) do
      assert.equal(false, blame.formed(options), options[1] or "none")
    end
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
