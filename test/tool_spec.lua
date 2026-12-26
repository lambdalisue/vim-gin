local tool = require("gin.tool")

describe("gin.tool.parse", function()
  it("reads what a helper asks of the editor", function()
    assert.same(
      { kind = "editor", pipe = "/tmp/x.12", text = "/repo/.git/COMMIT_EDITMSG" },
      tool.parse("\30gin-editor\31/tmp/x.12\31/repo/.git/COMMIT_EDITMSG")
    )
    assert.same(
      { kind = "askpass", pipe = "/tmp/x.13", text = "Password for 'https://a@b': " },
      tool.parse("\30gin-askpass\31/tmp/x.13\31Password for 'https://a@b': ")
    )
  end)

  it("reads it after what git left unfinished on the line", function()
    local asked, before = tool.parse("Rebasing (1/2)\r\30gin-editor\31/p\31/f")
    assert.equal("/f", assert(asked).text)
    assert.equal("Rebasing (1/2)\r", before)
  end)

  it("takes any other line for git's own", function()
    assert.is_nil(tool.parse("[main abc] x"))
    assert.is_nil(tool.parse("gin-editor /p /f"))
  end)
end)

describe("gin.tool.strip", function()
  it("takes the lines of the helpers out, leaving what git printed", function()
    assert.equal(
      "one\nRebasing (1/2)\rtwo\n",
      tool.strip("one\n\30gin-editor\31/p\31/f\nRebasing (1/2)\r\30gin-editor\31/p\31/g\ntwo\n")
    )
  end)
end)

describe("gin.tool.strip_abort", function()
  it("takes out what git says of an editor the user made give up, in any language", function()
    assert.equal(
      "kept\n",
      tool.strip_abort(
        "kept\nerror: there was a problem with the editor '"
          .. tool.editor("/tmp/x", 1)
          .. "'\nPlease supply the message using either -m or -F option.\n"
      )
    )
    assert.equal("", tool.strip_abort("Fehler: '" .. tool.editor("/tmp/x", 1) .. "'\n"))
  end)
end)
