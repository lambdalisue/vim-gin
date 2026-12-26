local browse = require("gin.browse")

describe("gin.browse", function()
  it("reads the URL of a remote however it is written", function()
    for _, url in ipairs({
      "git@github.com:me/it.git",
      "github.com:me/it",
      "https://github.com/me/it.git",
      "https://token@github.com/me/it/",
      "ssh://git@github.com:22/me/it.git",
      "git://github.com/me/it",
    }) do
      local _, base = browse.service(url, {})
      assert.equal("https://github.com/me/it", base, url)
    end
  end)

  it("finds the service a host of its own runs, and refuses one it does not know", function()
    local _, base =
      browse.service("git@git.example.com:a/b/c.git", { ["git.example.com"] = "gitlab.com" })
    assert.equal("https://git.example.com/a/b/c", base)
    assert.has_error(function()
      browse.service("git@example.com:a/b.git", {})
    end, "gin: example.com is no hosting service known; tell which it runs in g:gin_browse_aliases")
    assert.has_error(function()
      browse.service("/srv/it.git", {})
    end, "gin: /srv/it.git is on no hosting service")
  end)

  it("points at lines the way each service does", function()
    local function url(remote, path, first, last)
      local service, base = browse.service(remote, {})
      return browse.object(
        service,
        base,
        "blob",
        "main",
        { path = path, first = first, last = last }
      )
    end
    local github = "https://github.com/me/it/blob/main/a%20b%23.lua"
    assert.equal(github, url("git@github.com:me/it", "a b#.lua"))
    assert.equal(github .. "?plain=1#L3", url("git@github.com:me/it", "a b#.lua", 3, 3))
    assert.equal(github .. "?plain=1#L3-L5", url("git@github.com:me/it", "a b#.lua", 3, 5))
    assert.equal(
      "https://gitlab.com/me/it/-/blob/main/a?plain=1#L3-5",
      url("git@gitlab.com:me/it", "a", 3, 5)
    )
    assert.equal(
      "https://bitbucket.org/me/it/src/main/a#lines-3:5",
      url("git@bitbucket.org:me/it", "a", 3, 5)
    )
    assert.equal(
      "https://bitbucket.org/me/it/annotate/main/a.md#lines-3",
      url("git@bitbucket.org:me/it", "a.md", 3, 3)
    )
  end)

  it("reads the number of a pull request from the commit that merged it", function()
    local github = browse.service("git@github.com:me/it", {})
    assert.equal("12", browse.pr_number(github, "Merge pull request #12 from a/b\n\nTitle (#3)"))
    assert.equal("34", browse.pr_number(github, "Add it (#34)\n\nSee (#5)"))
    assert.equal("34", browse.pr_number(github, "Add it (#34)"))
    assert.is_nil(browse.pr_number(github, "Add it\n\nSee (#5)"))
    local gitlab = browse.service("git@gitlab.com:me/it", {})
    assert.equal("7", browse.pr_number(gitlab, "Merge\n\nSee merge request me/it!7"))
  end)
end)
