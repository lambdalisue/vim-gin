local diff = require("gin.diff")

local function lines(text)
  local out = {}
  for line in text:gmatch("([^\n]*)\n") do
    out[#out + 1] = line
  end
  return out
end

local SIMPLE = lines([[
diff --git a/x.lua b/x.lua
index 1..2 100644
--- a/x.lua
+++ b/x.lua
@@ -3,3 +3,3 @@ local function f()
 keep
-old
+new
 last
@@ -10 +10,2 @@
 ten
+eleven
\ No newline at end of file
]])

describe("gin.diff.parse", function()
  it("tells the line of each side a line shows", function()
    local parsed = diff.parse(SIMPLE)
    local function at(lnum)
      local l = parsed.lines[lnum]
      return { l.path, l.old, l.new }
    end
    assert.are.same({ "x.lua", 3, 3 }, at(6))
    assert.are.same({ "x.lua", 4 }, at(7))
    assert.are.equal(4, parsed.lines[8].new)
    assert.is_nil(parsed.lines[8].old)
    assert.are.same({ "x.lua", 5, 5 }, at(9))
    assert.are.equal(11, parsed.lines[12].new)
  end)

  it("leads a header to the file and a hunk header to its first line", function()
    local parsed = diff.parse(SIMPLE)
    assert.are.equal("x.lua", parsed.lines[1].path)
    assert.is_nil(parsed.lines[1].new)
    assert.are.same({ 3, 3 }, { parsed.lines[5].old, parsed.lines[5].new })
  end)

  it("takes a removed or added line that looks like a header for a line", function()
    local parsed = diff.parse(lines([[
diff --git a/x b/x
--- a/x
+++ b/x
@@ -1,2 +1,2 @@
--- a/y
-diff --git a/z b/z
+++ b/y
+@@ -1 +1 @@
diff --git a/w b/w
new file mode 100644
--- /dev/null
+++ b/w
@@ -0,0 +1 @@
+w
]]))
    assert.are.equal(2, #parsed.files)
    assert.are.equal("x", parsed.lines[5].path)
    assert.are.same({ 1, 8 }, { parsed.files[1].first, parsed.files[1].last })
    assert.are.same({ "w", "added" }, { parsed.files[2].path, parsed.files[2].status })
  end)

  it("counts the lines added and removed", function()
    local file = diff.parse(SIMPLE).files[1]
    assert.are.same({ 2, 1 }, { file.added, file.removed })
  end)

  it("reads renames, modes and binary files, which have no hunks", function()
    local parsed = diff.parse(lines([[
diff --git a/old name b/new name
similarity index 100%
rename from old name
rename to new name
diff --git a/run b/run
old mode 100644
new mode 100755
diff --git a/gone b/gone
deleted file mode 100644
index 1..0
Binary files a/gone and /dev/null differ
]]))
    local files = parsed.files
    assert.are.same(
      { "new name", "old name", "renamed" },
      { files[1].path, files[1].from, files[1].status }
    )
    assert.are.same({ "run", "modified" }, { files[2].path, files[2].status })
    assert.are.same({ "gone", "removed" }, { files[3].path, files[3].status })
  end)

  it("reads a path with spaces, which git ends with a tab, or quoted", function()
    local parsed = diff.parse(lines(table.concat({
      "diff --git a/a b b/a b",
      "--- a/a b\t",
      "+++ b/a b\t",
      "@@ -1 +1 @@",
      "-x",
      "+y",
      'diff --git "a/t\\tb" "b/t\\tb"',
      '--- "a/t\\tb"',
      '+++ "b/t\\tb"',
      "",
    }, "\n")))
    assert.are.same({ "a b", "t\tb" }, { parsed.files[1].path, parsed.files[2].path })
  end)

  it("reads the diff of a merge, numbering the first parent as the old side", function()
    local parsed = diff.parse(lines([[
diff --cc a
index 1,2..3
--- a/a
+++ b/a
@@@ -1,2 -1,1 +1,3 @@@
  both
 -ours
++new
 +theirs is this
]]))
    assert.are.equal("a", parsed.files[1].path)
    assert.is_true(parsed.files[1].combined)
    assert.are.equal(1, parsed.lines[6].new)
    assert.is_nil(parsed.lines[7].new)
    assert.are.equal(2, parsed.lines[8].new)
    assert.are.equal(3, parsed.lines[9].new)
  end)

  it("ends a file where the next commit starts", function()
    local text = table.concat(SIMPLE, "\n") .. "\n\ncommit abc\n    message\n"
    local parsed = diff.parse(lines(text))
    assert.are.equal(#SIMPLE, parsed.files[1].last)
    assert.is_nil(parsed.lines[#SIMPLE + 2])
  end)

  it("follows no line of a hunk that marks none, as --word-diff prints", function()
    local parsed = diff.parse(
      lines([[
diff --git a/x b/x
--- a/x
+++ b/x
@@ -1,2 +1,2 @@
one [-two-]{+three+}
 last
diff --git a/y b/y
]]),
      true
    )
    assert.are.equal(2, #parsed.files)
    assert.are.equal("x", parsed.lines[5].path)
    assert.is_nil(parsed.lines[6].new)
    assert.is_nil(parsed.lines[5].new)
  end)
end)

describe("gin.diff.sides", function()
  local function sides(...)
    return diff.sides({ ... }, function(word)
      return word:match("^HEAD") ~= nil or word:match("^v%d") ~= nil
    end)
  end
  local index, worktree = { kind = "index" }, { kind = "worktree" }
  local function rev(name)
    return { kind = "rev", rev = name }
  end

  it("compares the index with the files by default", function()
    assert.are.same({ old = index, new = worktree }, sides("--stat", "--", "HEAD"))
    assert.are.same({ old = index, new = worktree }, sides("file"))
  end)

  it("compares a commit with the files or the index", function()
    assert.are.same({ old = rev("HEAD~"), new = worktree }, sides("HEAD~", "file"))
    assert.are.same({ old = rev("HEAD"), new = index }, sides("--cached"))
    assert.are.same({ old = rev("v1"), new = index }, sides("--staged", "v1"))
  end)

  it("compares two commits", function()
    local both = { old = rev("v1"), new = rev("v2") }
    assert.are.same(both, sides("v1", "v2"))
    assert.are.same(both, sides("v1..v2"))
    assert.are.same({ old = rev("HEAD"), new = rev("v2") }, sides("..v2"))
  end)

  it("compares with where the two commits parted", function()
    assert.are.same({
      old = { kind = "base", revs = { "v1", "HEAD" } },
      new = rev("HEAD"),
    }, sides("v1..."))
  end)

  it("swaps the sides as -R does", function()
    assert.are.same({ old = worktree, new = index }, sides("-R"))
  end)

  it("takes the word after -S for what to look for", function()
    assert.are.same({ old = index, new = worktree }, sides("-S", "HEAD"))
  end)
end)
