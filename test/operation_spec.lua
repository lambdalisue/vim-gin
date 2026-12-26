local fake_host = require("support.fake_host")
local operation = require("gin.operation")

---What `files`, by path in the repository, tell of the operation going on.
local function read(files, root_files)
  local host = fake_host.new({ dirs = { "/repo/.git" } })
  for path, content in pairs(files) do
    host.fs["/repo/.git/" .. path] = content
  end
  for path, content in pairs(root_files or {}) do
    host.fs[path] = content
  end
  return operation.read(host, "/repo")
end

describe("operation.read", function()
  it("tells of none while git has nothing to go on with", function()
    assert.is_nil(read({}))
  end)

  it("tells how far a rebase got, and of which branch", function()
    local found = assert(read({
      ["rebase-merge/msgnum"] = "3\n",
      ["rebase-merge/end"] = "7\n",
      ["rebase-merge/head-name"] = "refs/heads/feature/lua\n",
      ["rebase-merge/onto"] = "abc\n",
      ["CHERRY_PICK_HEAD"] = "def\n",
    }))
    assert.same(
      { kind = "rebase", step = 3, total = 7, branch = "feature/lua", onto = "abc" },
      found
    )
    assert.equal("REBASE 3/7", operation.label(found))
  end)

  it("tells a rebase by patches from the applying of patches", function()
    local files = { ["rebase-apply/next"] = "1\n", ["rebase-apply/last"] = "2\n" }
    assert.equal("REBASE 1/2", operation.label(assert(read(files))))
    files["rebase-apply/applying"] = ""
    assert.equal("AM 1/2", operation.label(assert(read(files))))
  end)

  it("tells the others by the commit each is at", function()
    for file, label in pairs({
      MERGE_HEAD = "MERGE",
      CHERRY_PICK_HEAD = "CHERRY-PICK",
      REVERT_HEAD = "REVERT",
      BISECT_LOG = "BISECT",
    }) do
      assert.equal(label, operation.label(assert(read({ [file] = "abc\n" }))))
    end
  end)

  it("tells of several commits picked once the one in conflict was committed", function()
    assert.equal(
      "CHERRY-PICK",
      operation.label(assert(read({ ["sequencer/todo"] = "pick abc x\n" })))
    )
    assert.equal("REVERT", operation.label(assert(read({ ["sequencer/todo"] = "revert abc x\n" }))))
  end)

  it("looks in the repository of a linked worktree", function()
    for _, link in ipairs({ "/main/.git/worktrees/x", "../main/.git/worktrees/x" }) do
      local host = fake_host.new({ dirs = {} })
      host.fs["/repo/.git"] = "gitdir: " .. link .. "\n"
      host.fs["/main/.git/worktrees/x/MERGE_HEAD"] = "abc\n"
      assert.equal("merge", assert(operation.read(host, "/repo")).kind)
    end
  end)
end)
