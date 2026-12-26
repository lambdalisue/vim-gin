local fake_host = require("support.fake_host")
local api = require("gin.api")
local marker = require("gin.marker")

local A, B = ("a"):rep(40), ("b"):rep(40)

---What `argv` is run as with the configuration `config` (null-ended pairs).
local function prepared(argv, config)
  return marker.prepare(argv, config or {})
end

describe("marker.prepare", function()
  it("puts the marks around the user's own format, whose spelling is kept", function()
    for given, expected in pairs({
      ["--format=%h %s"] = "--pretty=tformat:",
      ["--pretty=%h %s"] = "--pretty=tformat:",
      ["--pretty=format:%h %s"] = "--pretty=format:",
      ["--format=tformat:%h %s"] = "--pretty=tformat:",
    }) do
      local argv, kind = prepared({ "-n1", given, "main", "--", "a" })
      assert.same({ "-n1", expected .. "%x1b[7777m%x1e%H%x1f%h %s", "main", "--", "a" }, argv)
      assert.equal("marked", kind)
    end
  end)

  it("puts the ID last where the format measures columns or wraps", function()
    local argv = prepared({ "--format=%<(8)%h" })
    assert.same({ "--pretty=tformat:%x1b[7777m%<(8)%h%w()%x1e%H%x1f" }, argv)
  end)

  it("leaves out a signature, which git prints outside the marks", function()
    local argv = prepared({ "--show-signature", "--format=%h", "--", "--show-signature" })
    assert.same({ "--pretty=tformat:%x1b[7777m%x1e%H%x1f%h", "--", "--show-signature" }, argv)
    argv = prepared({ "--show-signature", "--oneline" })
    assert.same({ "--show-signature", "--oneline" }, argv)
  end)

  it("takes the last format given", function()
    local argv, kind = prepared({ "--format=%h", "--oneline" })
    assert.same({ "--format=%h", "--oneline" }, argv)
    assert.equal("oneline", kind)
    argv, kind = prepared({ "--oneline", "--format=%h" })
    assert.same({ "--oneline", "--pretty=tformat:%x1b[7777m%x1e%H%x1f%h" }, argv)
    assert.equal("marked", kind)
  end)

  it("takes no word after -- for a format", function()
    local _, kind = prepared({ "--", "--format=%h" })
    assert.equal("commit", kind)
  end)

  it("takes the format the user configured when none is given", function()
    local argv, kind = prepared({ "main" }, { ["format.pretty"] = "%h" })
    assert.same({ "--pretty=tformat:%x1b[7777m%x1e%H%x1f%h", "main" }, argv)
    assert.equal("marked", kind)
  end)

  it("follows the names the user gave to formats", function()
    local config =
      { ["format.pretty"] = "mine", ["pretty.mine"] = "yours", ["pretty.yours"] = "format:%h" }
    local argv = prepared({}, config)
    assert.same({ "--pretty=format:%x1b[7777m%x1e%H%x1f%h" }, argv)
    argv = prepared({ "--pretty=yours", "main" }, config)
    assert.same({ "--pretty=format:%x1b[7777m%x1e%H%x1f%h", "main" }, argv)
    -- A name that leads to itself is git's to complain of.
    local _, kind = prepared({ "--pretty=a" }, { ["pretty.a"] = "a" })
    assert.equal("commit", kind)
  end)

  it("tells the built-in formats apart by how they head a commit", function()
    for given, expected in pairs({
      ["--pretty"] = "commit",
      ["--pretty=medium"] = "commit",
      ["--format=fuller"] = "commit",
      ["--pretty=raw"] = "commit",
      ["--pretty=oneline"] = "oneline",
      ["--pretty=reference"] = "oneline",
      ["--oneline"] = "oneline",
      ["--pretty=email"] = "email",
      ["--pretty=ref"] = "oneline",
      ["--pretty=on"] = "oneline",
    }) do
      local argv, kind = prepared({ given })
      assert.same({ given }, argv)
      assert.equal(expected, kind, given)
    end
  end)
end)

describe("marker.take", function()
  it("takes the marks away, telling the commit of each line", function()
    local text, ids = marker.take(
      ("\27[7777m* one\n  body\30\27[33m%s\27[m\31\n\n--- a diff\n\27[7777mtwo\30%s\31\n"):format(
        A,
        B
      ),
      "marked"
    )
    assert.equal("* one\n  body\n\n--- a diff\ntwo\n", text)
    assert.same({ A, A, A, A, B }, ids)
  end)

  it("reads the ID after the start as well as the one at the end", function()
    local text, ids = marker.take(
      ("\27[7777m\030%s\031one\nbody\n+x\n\27[7777m\030%s\031two\n"):format(A, B),
      "marked"
    )
    assert.equal("one\nbody\n+x\ntwo\n", text)
    assert.same({ A, A, A, B }, ids)
  end)

  it("leaves control characters of a message and of a diff alone", function()
    local text = ("\27[7777m\030%s\031a\030b\n+\030%s\031\n"):format(A, B)
    local shown, ids = marker.take(text, "marked")
    assert.equal(("a\030b\n+\030%s\031\n"):format(B), shown)
    assert.same({ A, A }, ids)
    shown, ids = marker.take(("\27[7777ma\030b\030%s\031\n"):format(A), "marked")
    assert.equal("a\030b\n", shown)
    assert.same({ A }, ids)
  end)

  it("takes no line of a diff for a commit, giving git's own signs back", function()
    local shown, ids = marker.take(
      ("aaaaaaa one\n\27[32m\2\27[m%s x\n\1ccccccc y\n\3- ccccccc\n"):format(B),
      "oneline"
    )
    assert.equal(("aaaaaaa one\n\27[32m+\27[m%s x\n ccccccc y\n-- ccccccc\n"):format(B), shown)
    assert.same({ "aaaaaaa", "aaaaaaa", "aaaaaaa", "aaaaaaa" }, ids)
    shown, ids = marker.take("* aaaaaaa one\n| \1* ccccccc y\n| \3 ccccccc\n", "oneline", true)
    assert.equal("* aaaaaaa one\n|  * ccccccc y\n| - ccccccc\n", shown)
    assert.same({ "aaaaaaa", "aaaaaaa", "aaaaaaa" }, ids)
  end)

  it("tells of no line before the first commit", function()
    local _, ids = marker.take(("warning\n\27[7777mtwo\30%s\31\n"):format(B), "marked")
    assert.same({ false, B }, ids)
  end)

  it("finds the heads of a built-in format, colored or not", function()
    local text = ("\27[33mcommit %s\27[m\27[33m (\27[mHEAD)\27[m\nAuthor: x\n\n    commit %s\n\ncommit > %s\n"):format(
      A,
      B,
      B
    )
    local shown, ids = marker.take(text, "commit", false, true)
    assert.equal(text, shown)
    assert.same({ A, A, A, A, A, B }, ids)
  end)

  it("finds the heads after the graph, not in a message", function()
    local text = ("* commit %s\n|\\  Merge: 1 2\n| | \n| |     * commit %s\n| | \n| * commit %s\n"):format(
      A,
      "ffffffffffff",
      B
    )
    local _, ids = marker.take(text, "commit", true)
    assert.same({ A, A, A, A, A, B }, ids)
  end)

  it("finds abbreviated IDs, which it leaves as they are", function()
    local _, ids =
      marker.take("aaaaaaa (main) one\n> bbbbbbb two\n * a.txt\n", "oneline", false, true)
    assert.same({ "aaaaaaa", "bbbbbbb", "bbbbbbb" }, ids)
    _, ids = marker.take("*   aaaaaaa one\n|\\  \n| * bbbbbbb two\n", "oneline", true)
    assert.same({ "aaaaaaa", "aaaaaaa", "bbbbbbb" }, ids)
    _, ids = marker.take(("From %s Mon Sep 17 00:00:00 2001\nFrom: x\n"):format(A), "email")
    assert.same({ A, A }, ids)
  end)
end)

describe("marker.reader", function()
  local function setup(argv)
    local host = fake_host.new({ cwd = "/repo" })
    local gin = api.new(function()
      return host
    end)
    local got = {}
    marker.reader({ "log" })(
      gin,
      { scheme = "gin", root = "/repo", params = {}, argv = argv },
      { cwd = "/repo" },
      function(result, data)
        got.result, got.data = result, data
      end
    )
    return host, got
  end

  local function ran(run)
    return table.concat(run.argv, " ")
  end

  it("reads with the user's format at once when it needs nothing more", function()
    local host, got = setup({ "--format=%s" })
    assert.truthy(ran(host.runs[1]):find("log --pretty=tformat:%x1b[7777m%x1e%H%x1f%s", 1, true))
    host.finish({ code = 0, stdout = ("\27[7777mone\30%s\31\n"):format(A), stderr = "" })
    assert.equal("one\n", got.result.stdout)
    assert.same({ { A } }, got.data.entries)
  end)

  it("looks the format up when none is given", function()
    local host, got = setup({})
    assert.truthy(ran(host.runs[1]):find("config --get-regexp", 1, true))
    host.finish({ code = 0, stdout = "pretty.x a\nformat.pretty %s\n", stderr = "" })
    assert.truthy(ran(host.runs[2]):find("log --pretty=tformat:%x1b[7777m%x1e%H%x1f%s", 1, true))
    host.finish({ code = 0, stdout = ("\27[7777mone\30%s\31\n"):format(A), stderr = "" })
    assert.equal("one\n", got.result.stdout)
  end)

  it("asks for the full IDs of abbreviated ones, one table for the lines of each", function()
    local host, got = setup({ "--oneline" })
    host.finish({ code = 0, stdout = "aaaaaaa one\nbbbbbbb two\nccccccc three\n", stderr = "" })
    assert.equal("aaaaaaa\nbbbbbbb\nccccccc\n", host.runs[2].stdin)
    host.finish({
      code = 0,
      stdout = ("%s commit 5\n%s commit 5\nccccccc missing\n"):format(A, B),
      stderr = "",
    })
    assert.same({ { A }, { B }, { B } }, got.data.entries)
    assert.equal(got.data.entries[2], got.data.entries[3])
  end)

  it("keeps apart the entries of a commit named twice in a row", function()
    local host, got = setup({ "--format=%s" })
    local line = ("\27[7777mone\30%s\31\n"):format(A)
    host.finish({ code = 0, stdout = line .. line, stderr = "" })
    assert.same({ { A }, { A } }, got.data.entries)
    assert.are_not.equal(got.data.entries[1], got.data.entries[2])
  end)

  it("hands on what git says went wrong", function()
    local host, got = setup({ "--oneline", "nowhere" })
    host.finish({ code = 128, stdout = "", stderr = "fatal: nowhere\n" })
    assert.equal(128, got.result.code)
    assert.is_nil(got.data)
  end)
end)
