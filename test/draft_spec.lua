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

describe("gin.draft.restore", function()
  it("puts the draft in place of the message git offers, the comments after it", function()
    assert.equal("mine\n\n" .. COMMENTS, draft.restore("\n" .. COMMENTS, "mine", "#"))
    assert.equal("mine\n\n" .. COMMENTS, draft.restore("old\n\n" .. COMMENTS, "mine", "#"))
  end)

  it("is the draft alone where git offers no comments", function()
    assert.equal("mine\n", draft.restore("", "mine", "#"))
  end)
end)
