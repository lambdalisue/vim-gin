local refs = require("gin.refs")

local A, B = ("a"):rep(40), ("b"):rep(40)

local function record(...)
  return table.concat({ ... }, "\031") .. "\n"
end

local BRANCHES = record("commit", A, "(HEAD detached at aaaaaaa)", "(HEAD detached at aaaaaaa)", "")
  .. record("commit", A, "refs/heads/main", "main", "")
  .. record("commit", B, "refs/heads/main-2", "main-2", "")
  .. record("commit", A, "refs/remotes/origin/HEAD", "origin", "refs/remotes/origin/main")
  .. record("commit", B, "refs/remotes/origin/main", "origin/main", "")

describe("gin.refs", function()
  it("tells the branch of each line, with whatever follows its name", function()
    local entries = assert(refs.pair({
      "* (HEAD detached at aaaaaaa) aaaaaaa one",
      "  main                       aaaaaaa [origin/main] one",
      "+ main-2                     bbbbbbb (/work) two",
      "  remotes/origin/HEAD        -> origin/main",
      "  remotes/origin/main        bbbbbbb two",
    }, refs.parse(BRANCHES)))
    assert.same({ A, "HEAD", "HEAD" }, entries[1])
    assert.same({ A, "refs/heads/main", "main" }, entries[2])
    assert.same({ B, "refs/heads/main-2", "main-2" }, entries[3])
    assert.equal("refs/remotes/origin/main", entries[4][4])
    assert.equal("refs/remotes/origin/main", entries[5][2])
  end)

  it("gives the lines of a message to the tag above them", function()
    local listed = refs.parse(
      record("commit", A, "refs/tags/v1", "v1", "") .. record("blob", B, "refs/tags/v2", "v2", "")
    )
    local entries = assert(
      refs.pair({ "v1              First", "    v2 comes next", "v2              x" }, listed)
    )
    assert.equal(entries[1], entries[2])
    assert.equal("refs/tags/v2", entries[3][2])
    assert.is_false(entries[3][1])
  end)

  it("pairs nothing when the two readings differ", function()
    local listed = refs.parse(BRANCHES)
    assert.is_nil(refs.pair({ "* main" }, listed))
    assert.is_nil(refs.pair({ "  other" }, { listed[2] }))
  end)

  it("goes by the order alone in a format of the user's own", function()
    local listed = refs.parse(BRANCHES)
    local entries = assert(refs.pair({ "1", "2", "3", "4", "5" }, listed, true))
    assert.equal("refs/heads/main", entries[2][2])
    assert.is_nil(refs.pair({ "1" }, listed, true))
  end)

  it("tells the worktrees and what state each is in", function()
    assert.same(
      {
        { path = "/r", bare = true },
        { path = "/a b", id = A, branch = "refs/heads/main", locked = "on a\tstick" },
        { path = "/c", id = B, locked = "", prunable = "gone" },
      },
      refs.worktrees(table.concat({
        "worktree /r",
        "bare",
        "",
        "worktree /a b",
        "HEAD " .. A,
        "branch refs/heads/main",
        'locked "on a\\tstick"',
        "",
        "worktree /c",
        "HEAD " .. B,
        "detached",
        "locked",
        "prunable gone",
        "",
      }, "\n") .. "\n")
    )
  end)
end)
