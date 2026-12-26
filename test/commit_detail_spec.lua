local detail = require("gin.view.commit_detail")

describe("commit_detail.parse", function()
  it("reads the commit and each file it changed", function()
    local found = assert(detail.parse(table.concat({
      "abc",
      "Alice",
      "a@x",
      "Sat",
      "2 days ago",
      "HEAD -> main",
      "Subject",
      "Body\nmore\n",
      "\n\n:100644 100644 f719efd 6178079 M\ttwo.txt\n"
        .. ":100644 100644 5626abf 5626abf R100\tone.txt\t日 x.txt\n"
        .. ':000000 100644 0000000 5626abf A\t"a\\tb"\n'
        .. '1\t2\ttwo.txt\n0\t0\tone.txt => 日 x.txt\n-\t-\t"a\\tb"\n',
    }, "\031")))
    assert.equal("Subject", found.subject)
    assert.equal("Body\nmore\n", found.body)
    assert.equal("HEAD -> main", found.refs)
    assert.same({
      { status = "M", path = "two.txt", added = 1, removed = 2 },
      { status = "R", path = "日 x.txt", added = 0, removed = 0 },
      { status = "A", path = "a\tb", added = 0, removed = 0 },
    }, found.files)
  end)

  it("reads nothing from what git did not print so", function()
    assert.is_nil(detail.parse("fatal: no\n"))
  end)
end)
