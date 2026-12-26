local draft = require("gin.draft")

local COMMENTS = "# Please enter the commit message for your changes.\n# On branch main\n"

describe("gin.draft.message", function()
  it("is what git takes of the text: no comments, no blank lines at either end", function()
    assert.equal("one\n\ntwo", draft.message("\none\n# a note\n\ntwo\n\n" .. COMMENTS, "#"))
  end)

  it("ends at the scissors line, below which git puts the diff", function()
    local text = "one\n\n# ------------------------ >8 ------------------------\ndiff --git a b\n"
    assert.equal("one", draft.message(text, "#"))
  end)

  it("tells comments by the string git is set to start them with", function()
    assert.equal("#1 is fixed", draft.message("#1 is fixed\n;; a note\n", ";;"))
  end)

  it("finds the comment character git chose itself, with auto", function()
    assert.equal(
      "#1 is fixed",
      draft.message("#1 is fixed\n\n; Please enter\n; On branch\n", "auto")
    )
  end)
end)

describe("gin.draft.comment_mark", function()
  it("is what git set, or with auto what git chose for the text it offers", function()
    assert.equal("#", draft.comment_mark("fix\n", "#"))
    assert.equal(";", draft.comment_mark("\n; Please enter\n; On branch\n", "auto"))
  end)
end)

describe("gin.draft with a cleanup that keeps comments", function()
  local CUT = "# ------------------------ >8 ------------------------\n# Do not modify.\n"

  it("takes lines like comments for the message, above the scissors", function()
    assert.equal("one\n\n# two", draft.message("one\n\n# two\n\n" .. CUT, "#", "scissors"))
    assert.equal("# two", draft.message("# two\n", "#", "whitespace"))
  end)

  it("puts the draft above the scissors alone", function()
    assert.equal(
      "mine\n# 1\n\n" .. CUT,
      draft.restore("# old\n\n" .. CUT, "mine\n# 1", "#", "scissors")
    )
    assert.equal("mine\n", draft.restore("# old\n", "mine", "#", "verbatim"))
  end)
end)

describe("gin.draft.restore", function()
  it("puts the draft in place of the message git offers, the comments after it", function()
    assert.equal("mine\n\n" .. COMMENTS, draft.restore("\n" .. COMMENTS, "mine", "#"))
    assert.equal("mine\n\n" .. COMMENTS, draft.restore("old\n\n" .. COMMENTS, "mine", "#"))
  end)

  it("is the draft alone where git offers no comments", function()
    assert.equal("mine\n", draft.restore("", "mine", "#"))
  end)
end)
