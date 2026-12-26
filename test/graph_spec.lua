local graph = require("gin.graph")

---The graph of `history`, a line for each commit: its name, and its parents.
local function drawn(history, opts)
  local commits = {}
  for line in history:gmatch("[^\n]+") do
    local id, parents = line:match("^%s*(%w+)%s*(.-)%s*$")
    local commit = { id = id, parents = {} }
    for parent in parents:gmatch("%w+") do
      commit.parents[#commit.parents + 1] = parent
    end
    commits[#commits + 1] = commit
  end
  opts = opts or { commit = "●", merge = "○" }
  local out = {}
  for i, row in ipairs(graph.draw(commits, opts)) do
    out[i] = (row.head .. commits[i].id):gsub("^ +$", "")
  end
  return "\n" .. table.concat(out, "\n") .. "\n", graph.draw(commits, opts)
end

describe("graph.draw", function()
  it("draws a line of commits", function()
    assert.equal(
      [[

● c
● b
● a
]],
      (drawn("c b\nb a\na"))
    )
  end)

  it("draws a merge and where its sides part on the lines of the commits", function()
    assert.equal(
      [[

○─╮ m
│ ● y
● │ b
●─╯ a
]],
      (drawn("m b y\ny a\nb a\na"))
    )
  end)

  it("draws a branch that is not merged beside the other", function()
    assert.equal(
      [[

● c
├─● x
● a
]],
      (drawn("c a\nx a\na"))
    )
  end)

  it("draws lines past those that go on", function()
    assert.equal(
      [[

○─╮ m
● │ b
├─│─● x
● │ a
● │ r
●─╯ s
]],
      (drawn("m b s\nb a\nx a\na r\nr s\ns"))
    )
  end)

  it("draws several parents, and several children, on one line", function()
    assert.equal(
      [[

○─┬─╮ m
│ │ ● z
│ ● │ y
● │ │ x
●─┴─╯ a
]],
      (drawn("m x y z\nz a\ny a\nx a\na"))
    )
  end)

  it("joins a merge to a line that is there already, on either side", function()
    assert.equal(
      [[

● c
│ ○─╮ n
├─○ │ m
● │ │ b
├─│─● d
●─╯ a
]],
      (drawn("c b\nn m d\nm a b\nb a\nd a\na"))
    )
    assert.equal(
      [[

○─╮ m
○─┤ n
├─● y
● a
]],
      (drawn("m n y\nn a y\ny a\na"))
    )
  end)

  it("sets a history with nothing in common off from the one that ended above", function()
    assert.equal(
      [[

● b
● a
  ● y
  ● x
]],
      (drawn("b a\na\ny x\nx"))
    )
  end)

  it("tells the parents of each commit, whatever the history", function()
    -- The arms of what is drawn at a column.
    local UP =
      { ["│"] = 1, ["╯"] = 1, ["┴"] = 1, ["┤"] = 1, ["├"] = 1, ["┼"] = 1, ["●"] = 1 }
    local DOWN = { ["│"] = 1, ["╮"] = 1, ["┬"] = 1, ["┤"] = 1, ["├"] = 1, ["┼"] = 1 }
    local ACROSS =
      { ["╯"] = 1, ["┴"] = 1, ["╮"] = 1, ["┬"] = 1, ["┤"] = 1, ["├"] = 1, ["┼"] = 1 }

    ---The parents of each commit, found by following the lines.
    local function followed(rows)
      local found, above = {}, {}
      for i, row in ipairs(rows) do
        found[i] = {}
        local cells = {}
        for cell in row.head:gmatch("[^\128-\191][\128-\191]*") do
          cells[#cells + 1] = cell
        end
        local node
        for at, cell in ipairs(cells) do
          node = cell == "●" and at or node
        end
        local touching = { [node] = true }
        for _, step in ipairs({ -2, 2 }) do
          local at = node
          while cells[step > 0 and at + 1 or at - 1] == "─" do
            at = at + step
            touching[at] = ACROSS[cells[at]] and true or nil
          end
        end
        local below = {}
        for at, cell in ipairs(cells) do
          local lines = at % 2 == 1 and UP[cell] and above[at] or {}
          below[at] = {}
          for child in pairs(lines) do
            if touching[at] and not DOWN[cell] then
              found[child][i] = true
            elseif DOWN[cell] then
              below[at][child] = true
            end
          end
          if touching[at] and (DOWN[cell] or at == node) then
            below[at][i] = true
          end
        end
        above = below
      end
      return found
    end

    local seed = 1
    local function random(n)
      seed = (seed * 16807) % 2147483647
      return seed % n + 1
    end
    for _ = 1, 300 do
      local commits, expected, size = {}, {}, 5 + random(25)
      for i = 1, size do
        commits[i], expected[i] = { id = "c" .. i, parents = {} }, {}
        for _ = 1, ({ 0, 1, 1, 1, 1, 1, 2, 2, 3 })[random(9)] do
          local parent = i + random(8)
          if parent <= size and not expected[i][parent] then
            expected[i][parent] = true
            table.insert(commits[i].parents, "c" .. parent)
          end
        end
      end
      local rows = graph.draw(commits, { commit = "●", merge = "●" })
      local shown = {}
      for i, row in ipairs(rows) do
        shown[i] = row.head .. i .. ": " .. table.concat(commits[i].parents, " ")
      end
      assert.same(expected, followed(rows), table.concat(shown, "\n"))
    end
  end)

  it("draws no line to a parent that is not shown", function()
    assert.equal(
      [[

○ m
  ● b
]],
      (drawn("m p q\nb r"))
    )
  end)

  it("draws the lines that go on before what follows a commit", function()
    local _, rows = drawn("m b y\ny a\nb a\na")
    assert.equal("│ │ ", rows[1].rest)
    assert.equal("  ", rows[4].rest)
  end)

  it("draws the mark git tells a commit by in its place", function()
    local rows = graph.draw(
      { { id = "a", parents = {}, mark = "<" } },
      { commit = "●", merge = "○" }
    )
    assert.equal("< ", rows[1].head)
  end)

  it("gives each line a color of its own, and none unless asked", function()
    local commits = {
      { id = "m", parents = { "b", "y" } },
      { id = "y", parents = { "z" } },
      { id = "b", parents = { "z" } },
      { id = "z", parents = {} },
    }
    local rows = graph.draw(commits, { commit = "●", merge = "○", color = true })
    local first, second = rows[2].head:match("^\27%[(%d+)m│ \27%[(%d+)m● \27%[m$")
    assert.is_truthy(first and second and first ~= second)
    assert.is_nil(graph.draw(commits, { commit = "●", merge = "○" })[2].head:find("\27"))
    -- The line across has the color of the one it leads to.
    local _, changes = rows[4].head:gsub("\27", "")
    assert.equal(3, changes)
  end)

  it("leaves as much blank as a line takes where the editor draws them wide", function()
    local rows = graph.draw({
      { id = "c", parents = { "a" } },
      { id = "x", parents = { "a" } },
      { id = "a", parents = {} },
    }, { commit = "●", merge = "○", width = 2 })
    assert.equal("├─●  ", rows[2].head)
    assert.equal("●  ", rows[3].head)
    assert.equal("│  ", rows[1].rest)
  end)
end)
