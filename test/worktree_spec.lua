local worktree = require("gin.worktree")

---A filesystem holding a repository in each of the `.git` directories, and
---`files` by path.
local function dirs(...)
  local set, files = {}, {}
  for _, d in ipairs({ ... }) do
    if type(d) == "table" then
      files = d
    else
      set[d] = true
      files[d .. "/HEAD"] = "ref: refs/heads/main\n"
    end
  end
  return {
    is_dir = function(path)
      return set[path] == true
    end,
    is_file = function(path)
      return files[path] ~= nil
    end,
    read_file = function(path)
      return files[path]
    end,
  }
end

describe("gin.worktree.find_root", function()
  it("returns the directory itself when it holds .git", function()
    assert.equal("/repo", worktree.find_root("/repo", dirs("/repo/.git")))
  end)

  it("walks up to the nearest directory holding .git", function()
    local is_dir = dirs("/repo/.git", "/repo/sub/nested/.git")
    assert.equal("/repo", worktree.find_root("/repo/a/b", is_dir))
    assert.equal("/repo/sub/nested", worktree.find_root("/repo/sub/nested/c", is_dir))
  end)

  it("finds a worktree at the filesystem root", function()
    assert.equal("/", worktree.find_root("/a/b", dirs("/.git")))
  end)

  it("ignores a trailing slash", function()
    assert.equal("/repo", worktree.find_root("/repo/a/", dirs("/repo/.git")))
  end)

  it("takes a .git file naming a repository, as in a linked worktree and a submodule", function()
    local fs = dirs({
      ["/repo/linked/.git"] = "gitdir: /repo/.git/worktrees/linked\n",
      ["/repo/lib/.git"] = "gitdir: ../.git/modules/lib\n",
    }, "/repo/.git")
    assert.equal("/repo/linked", worktree.find_root("/repo/linked/src", fs))
    assert.equal("/repo/lib", worktree.find_root("/repo/lib", fs))
  end)

  it("looks on above a .git that is no repository, as git does", function()
    local fs = dirs({ ["/repo/a/.git"] = "notes\n" }, "/repo/.git")
    local is_dir = fs.is_dir
    fs.is_dir = function(path)
      return path == "/repo/b/.git" or is_dir(path)
    end
    assert.equal("/repo", worktree.find_root("/repo/a", fs))
    assert.equal("/repo", worktree.find_root("/repo/b", fs))
  end)

  it("returns nil outside any worktree", function()
    assert.is_nil(worktree.find_root("/tmp/x", dirs("/repo/.git")))
  end)
end)

describe("gin.worktree.find", function()
  it("takes the first candidate that is inside a worktree", function()
    local is_dir = dirs("/a/.git", "/b/.git")
    assert.equal("/b", worktree.find({ "/elsewhere", "/b/x", "/a" }, is_dir))
  end)

  it("skips empty candidates", function()
    assert.equal("/a", worktree.find({ "", "/a/x" }, dirs("/a/.git")))
  end)

  it("returns nil when no candidate is inside a worktree", function()
    assert.is_nil(worktree.find({ "/x", "/y" }, dirs("/a/.git")))
  end)
end)

describe("gin.worktree.absolute", function()
  it("leaves an absolute path as it is, apart from . and ..", function()
    assert.equal("/a/b", worktree.absolute("/a/b", "/base"))
    assert.equal("/a/c", worktree.absolute("/a/./b/../c", "/base"))
  end)

  it("resolves a relative path against the base directory", function()
    assert.equal("/repo/sub", worktree.absolute(".", "/repo/sub"))
    assert.equal("/repo", worktree.absolute("..", "/repo/sub"))
    assert.equal("/repo/sub/x/y", worktree.absolute("x/y/", "/repo/sub"))
  end)

  it("stops .. at the root", function()
    assert.equal("/", worktree.absolute("../../..", "/a"))
  end)

  it("takes .. after a symlink to the parent of where the link points", function()
    local function resolve(path)
      return path == "/outside/link" and "/repo/sub" or path
    end
    assert.equal("/repo", worktree.absolute("/outside/link/..", "/", resolve))
    assert.equal("/repo/x", worktree.absolute("link/../x", "/outside", resolve))
  end)
end)

describe("gin.worktree.dirname", function()
  it("returns the parent directory of a path", function()
    assert.equal("/a/b", worktree.dirname("/a/b/c.txt"))
  end)

  it("returns / for a path directly under the root", function()
    assert.equal("/", worktree.dirname("/c.txt"))
  end)

  it("returns an empty string for an empty path", function()
    assert.equal("", worktree.dirname(""))
  end)
end)
