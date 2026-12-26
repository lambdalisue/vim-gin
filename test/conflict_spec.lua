local conflict = require("gin.conflict")

local function lines(text)
  local out = {}
  for line in text:gmatch("([^\n]*)\n") do
    out[#out + 1] = line
  end
  return out
end

describe("gin.conflict", function()
  it("reads the sides, the base where git tells it, and what the markers say", function()
    local found = conflict.parse(lines([[
a
<<<<<<< HEAD
ours
=======
theirs
too
>>>>>>> abc (Subject)
b
<<<<<<< HEAD
||||||| parent of abc
base
=======
>>>>>>> abc
]]))
    assert.same({
      first = 2,
      last = 7,
      ours = { "ours" },
      theirs = { "theirs", "too" },
      labels = { ours = "HEAD", theirs = "abc (Subject)" },
    }, found[1])
    assert.same({ {}, { "base" }, {} }, { found[2].ours, found[2].base, found[2].theirs })
    assert.equal(found[1], conflict.at(found, 7))
    assert.is_nil(conflict.at(found, 8))
  end)

  it("takes no heading, and no marker left alone, for a conflict", function()
    assert.same({}, conflict.parse(lines("Title\n=======\ntext\n<<<<<<< x\ntext\n")))
    local found = conflict.parse(
      lines("<<<<<<< lost\na\n<<<<<<< HEAD\nTitle\n========\n=======\nb\n>>>>>>> x\n")
    )
    assert.equal(1, #found)
    assert.same({ "Title", "========" }, found[1].ours)
  end)

  it("finds the base in the wider conflict git tells it with", function()
    local one = { ours = { "x" }, theirs = { "y" } }
    local told = {
      { ours = { "other" }, theirs = {}, base = {} },
      { ours = { "same", "x", "end" }, theirs = { "same", "y", "end" }, base = { "was", "end" } },
    }
    assert.same({ "was" }, conflict.base_of(one, told))
    assert.is_nil(conflict.base_of({ ours = { "z" }, theirs = { "y" } }, told))
  end)
end)
