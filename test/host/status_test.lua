local h = dofile("test/host/helper.lua")

---A repository with a and b committed, its status opened.
local function status(prepare, args)
  local dir = h.repository()
  h.write(dir .. "/a", { "one", "two", "three" })
  h.write(dir .. "/b", { "b" })
  h.commit(dir, "first")
  prepare(dir)
  h.ex("silent! only")
  -- A view leads to its own repository.
  h.ex("enew!")
  h.ex("GinStatus " .. (args or ""))
  h.view("status")
  return dir
end

local function short(dir)
  return h.git(dir, "status", "--short")
end

local function eventually_short(dir, expected)
  h.eventually(function()
    return short(dir) == expected
  end, function()
    return "status: " .. short(dir) .. h.messages()
  end)
end

local function run(name)
  local lnum = vim.fn.line(".")
  require("gin.action").run(require("gin"), require("gin.host"), vim.fn.bufnr(), name, lnum, lnum)
end

---The box virtual text shows before each line, by line, without padding.
local function boxes()
  local found = {}
  for lnum = 1, vim.fn.line("$") do
    found[lnum] = ""
  end
  if vim.api then
    for id_name, ns in pairs(vim.api.nvim_get_namespaces()) do
      if id_name:find("^gin") then
        for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(0, ns, 0, -1, { details = true })) do
          for _, chunk in ipairs(mark[4].virt_text or {}) do
            found[mark[2] + 1] = found[mark[2] + 1] .. vim.trim(chunk[1])
          end
        end
      end
    end
  else
    for lnum = 1, vim.fn.line("$") do
      for prop in vim.fn.prop_list(lnum)() do
        if prop.text then
          found[lnum] = found[lnum] .. vim.fn.trim(prop.text)
        end
      end
    end
  end
  return found
end

return {
  {
    "shows the branch and each file with a box telling how much of it is staged",
    function()
      h.ex("let g:gin_glyph_preset = 'unicode'")
      status(function(root)
        h.write(root .. "/a", { "one" })
        h.write(root .. "/c", { "c" })
        h.git(root, "add", "a", "c")
        h.write(root .. "/a", { "two" })
        h.write(root .. "/日本 語", { "x" })
      end)
      h.eq({ "## main", "MM a", "A  c", '?? "日本 語"' }, h.lines())
      h.eq({ "", "•", "●", "" }, boxes())
      h.ex("unlet g:gin_glyph_preset")
    end,
  },
  {
    "x stages a file and takes it back, reading the status again",
    function()
      local dir = status(function(root)
        h.write(root .. "/a", { "one" })
      end)
      h.press("a$", "x")
      h.eventually_lines({ "## main", "M  a" })
      h.press("a$", "x")
      h.eventually_lines({ "## main", " M a" })
      h.eq(" M a\n", short(dir))
    end,
  },
  {
    "x in visual mode acts on every line, names with odd characters too",
    function()
      local dir = status(function(root)
        h.write(root .. "/a", { "one" })
        h.write(root .. "/[ab]*", { "x" })
        h.write(root .. "/日本 語", { "x" })
      end)
      h.press(" a$", "V2jx")
      eventually_short(dir, 'A  [ab]*\nM  a\nA  "日本 語"\n')
    end,
  },
  {
    "x takes both sides of a rename back and stages them again",
    function()
      local dir = status(function(root)
        h.git(root, "mv", "a", "moved")
      end)
      h.press("moved", "x")
      eventually_short(dir, " D a\n?? moved\n")
      h.eventually_lines({ "## main", " D a", "?? moved" })
      h.press(" a$", "Vjx")
      eventually_short(dir, "R  a -> moved\n")
    end,
  },
  {
    "x stages what was changed in a file already renamed",
    function()
      local dir = status(function(root)
        h.git(root, "mv", "a", "moved")
        h.write(root .. "/moved", { "one", "two", "three", "four" })
      end)
      h.press("moved", "x")
      eventually_short(dir, "R  a -> moved\n")
    end,
  },
  {
    "x works before the first commit",
    function()
      local dir = h.repository()
      h.write(dir .. "/new", { "x" })
      h.ex("GinStatus")
      h.view("status")
      h.press("new", "x")
      eventually_short(dir, "A  new\n")
      h.eventually_lines({ "## No commits yet on main", "A  new" })
      h.press("new", "x")
      eventually_short(dir, "?? new\n")
    end,
  },
  {
    "<CR> shows the diff of what is not staged, or of what is when all is",
    function()
      status(function(root)
        h.write(root .. "/a", { "staged" })
        h.git(root, "add", "a")
        h.write(root .. "/b", { "loose" })
      end)
      h.press("a$", "<CR>")
      h.view("diff")
      h.truthy(vim.fn.search("^+staged$", "cw") > 0)
      h.ex("GinStatus")
      h.view("status")
      h.press("b$", "<CR>")
      h.view("diff")
      h.truthy(vim.fn.search("^+loose$", "cw") > 0)
    end,
  },
  {
    "gf opens the file of the worktree",
    function()
      local dir = status(function(root)
        h.write(root .. "/a", { "one" })
      end)
      h.press("a$", "gf")
      h.eq(dir .. "/a", vim.fn.resolve(vim.fn.expand("%:p")))
    end,
  },
  {
    "dd discards nothing unless confirmed",
    function()
      local dir = status(function(root)
        h.write(root .. "/a", { "one" })
      end)
      local asked = h.answers(false)
      h.press("a$", "dd")
      h.eq(1, #asked())
      h.eq(" M a\n", short(dir))
    end,
  },
  {
    "dd discards staged and loose changes, and deletes a new file",
    function()
      local dir = status(function(root)
        h.write(root .. "/a", { "one" })
        h.git(root, "add", "a")
        h.write(root .. "/a", { "two" })
        h.write(root .. "/new", { "x" })
        h.write(root .. "/kept", { "x" })
      end)
      local asked = h.answers(true)
      h.press("a$", "dd")
      eventually_short(dir, "?? kept\n?? new\n")
      asked()
      h.eq({ "one", "two", "three" }, require("gin.host").list(vim.fn.readfile(dir .. "/a")))
      h.eventually_lines({ "## main", "?? kept", "?? new" })
      asked = h.answers(true)
      h.press("new", "dd")
      eventually_short(dir, "?? kept\n")
      h.truthy(asked()[1]:find("delete new", 1, true))
    end,
  },
  {
    "cc edits the message of a commit of what is staged",
    function()
      local dir = status(function(root)
        h.write(root .. "/a", { "one" })
        h.git(root, "add", "a")
      end)
      h.press("a$", "cc")
      h.view("editor")
      vim.fn.setline(1, "second")
      h.ex("silent w")
      h.eventually(function()
        return h.git(dir, "log", "--format=%s") == "second\nfirst\n"
      end, h.messages)
      h.view("status")
      h.eventually_lines({ "## main" })
    end,
  },
  {
    "J joins what is staged to the last commit, asking only once it is published",
    function()
      local dir = status(function(root)
        h.write(root .. "/a", { "one" })
        h.git(root, "add", "a")
      end)
      local asked = h.answers()
      h.press("a$", "J")
      eventually_short(dir, "")
      h.eq({}, asked())
      h.eq("first\n", h.git(dir, "log", "--format=%s"))
      h.eventually_lines({ "## main" })

      h.git(dir, "update-ref", "refs/remotes/origin/main", "HEAD")
      h.write(dir .. "/a", { "two" })
      h.git(dir, "add", "a")
      h.ex("GinStatus")
      asked = h.answers(false)
      h.eventually_lines({ "## main", "M  a" })
      h.press("a$", "J")
      h.eq(1, #asked())
      h.eq("M  a\n", short(dir))
    end,
  },
  {
    "is read again when come back to after git ran elsewhere",
    function()
      local dir = status(function() end)
      h.ex("new")
      h.write(dir .. "/a", { "one" })
      h.git(dir, "add", "a")
      h.ex("wincmd p")
      h.eventually_lines({ "## main", "M  a" })
    end,
  },
  {
    "passes its arguments to git, with those of the settings",
    function()
      h.ex("let g:gin_status_default_args = ['--untracked-files=no']")
      h.ex("let g:gin_status_persistent_args = ['--ignored']")
      local prepare = function(root)
        h.write(root .. "/new", { "x" })
        h.write(root .. "/.git/info/exclude", { "ignored" })
        h.write(root .. "/ignored", { "x" })
      end
      status(prepare)
      h.eq({ "## main" }, h.lines())
      status(prepare, "--untracked-files=normal")
      h.eq({ "## main", "?? new", "!! ignored" }, h.lines())
      h.ex("unlet g:gin_status_default_args g:gin_status_persistent_args")
    end,
  },
  {
    "tells an error for a line of no path only when an action is chosen by name",
    function()
      status(function() end)
      h.press("main", "x")
      h.eq(false, h.messages():find("no path on this line", 1, true) ~= nil)
    end,
  },
  {
    "a name with a line break never runs as a command",
    function()
      local dir = status(function(root)
        vim.fn.mkdir(root .. "/x\nlet g:gin_ran = 1 |", "p")
        h.write(root .. "/x\nlet g:gin_ran = 1 |/new", { "x" })
        h.git(root, "add", "--all")
      end)
      for _, key in ipairs({ "gf", "<CR>", "gS" }) do
        h.press("new", key)
        h.eq(0, vim.fn.exists("g:gin_ran"))
      end
      h.truthy(h.messages():find("line break in its name", 1, true), h.messages())
      h.ex("cd " .. vim.fn.fnameescape(dir))
    end,
  },
  {
    "discarding refuses to delete what is in the way and git does not know",
    function()
      local function refuses(prepare, line, name, act, file, content)
        local dir = status(prepare)
        local asked = h.answers(true)
        h.press(line, "0")
        local ok, err = pcall(run, act)
        h.eq({}, asked())
        h.eq(false, ok)
        h.truthy(tostring(err):find(name .. " is in the way", 1, true), err)
        h.eq({ content }, require("gin.host").list(vim.fn.readfile(dir .. "/" .. file)))
      end
      refuses(function(root)
        vim.fn.delete(root .. "/a")
        vim.fn.mkdir(root .. "/a")
        h.write(root .. "/a/new", { "new" })
      end, " a$", "a", "discard:worktree", "a/new", "new")
      refuses(function(root)
        vim.fn.mkdir(root .. "/dir")
        h.write(root .. "/dir/f", { "f" })
        h.commit(root, "dir")
        vim.fn.delete(root .. "/dir", "rf")
        h.write(root .. "/dir", { "file" })
      end, "dir/f$", "dir", "discard", "dir", "file")
      refuses(function(root)
        h.git(root, "mv", "a", "moved")
        h.write(root .. "/a", { "again" })
      end, "moved$", "a", "discard", "a", "again")
      refuses(function(root)
        h.git(root, "rm", "--quiet", "--cached", "a")
        h.write(root .. "/a", { "edited" })
      end, "^D  a$", "a", "discard", "a", "edited")
    end,
  },
  {
    "a repository inside is left to itself, and told as changed",
    function()
      local other = h.tempdir()
      h.git(other, "init", "--quiet")
      h.write(other .. "/f", { "f" })
      h.commit(other, "f")
      local function discards(line, message)
        local asked = h.answers(true)
        h.press(line, "0")
        local ok, err = pcall(run, "discard")
        h.eq({}, asked())
        h.eq(false, ok)
        h.truthy(tostring(err):find(message, 1, true), err)
      end
      status(function(root)
        h.git(root, "clone", "--quiet", other, "sub")
      end)
      discards("sub/$", "sub/ is a repository of its own")
      local dir = status(function(root)
        h.git(root, "-c", "protocol.file.allow=always", "submodule", "--quiet", "add", other, "sub")
        h.commit(root, "sub")
        h.write(root .. "/sub/f", { "edited" })
      end)
      h.eq(" m sub\n", short(dir))
      discards("sub$", "sub is a submodule")
      h.eq({ "edited" }, require("gin.host").list(vim.fn.readfile(dir .. "/sub/f")))
    end,
  },
  {
    "the panel reads the changes whatever colors git is set to print",
    function()
      status(function(root)
        h.git(root, "config", "color.diff", "always")
        h.write(root .. "/a", { "one" })
      end)
      local host = require("gin.host")
      local told
      require("gin.view.file_detail").of_status.fetch(
        require("gin"),
        assert(require("gin.view").meta(host, vim.fn.bufnr())),
        2,
        "a",
        function(details)
          told = details
        end
      )
      h.eventually(function()
        return told ~= nil
      end)
      h.truthy(#told.unstaged.hunks > 0)
      h.eq(false, h.git(vim.fn.getcwd(), "diff"):find("\27", 1, true) ~= nil)
    end,
  },
  {
    "a move between a file and a directory of its name is discarded",
    function()
      for _, move in ipairs({ { "a", "a/bar" }, { "dir/f", "dir" } }) do
        local dir = status(function(root)
          vim.fn.mkdir(root .. "/dir")
          h.write(root .. "/dir/f", { "f", "is", "a", "file" })
          h.commit(root, "dir")
          h.git(root, "mv", move[1], "temporary")
          if move[1] == "dir/f" then
            vim.fn.delete(root .. "/dir", "d")
          end
          if move[2] == "a/bar" then
            vim.fn.mkdir(root .. "/a")
          end
          h.git(root, "mv", "temporary", move[2])
        end)
        h.eq(("R  %s -> %s\n"):format(move[1], move[2]), short(dir))
        local asked = h.answers(true)
        h.press("^R", "0")
        run("discard")
        h.eq(1, #asked())
        eventually_short(dir, "")
        h.eq("", h.git(dir, "diff", "HEAD"))
      end
    end,
  },
  {
    "discarding a file refuses while its directory holds other changes",
    function()
      local dir = status(function(root)
        h.git(root, "mv", "a", "moved")
        vim.fn.mkdir(root .. "/a")
        h.git(root, "mv", "moved", "a/bar")
        h.write(root .. "/a/other", { "other" })
        h.git(root, "add", "a/other")
      end)
      local before = short(dir)
      local asked = h.answers(true)
      h.press("^R", "0")
      local ok, err = pcall(run, "discard")
      h.eq({}, asked())
      h.truthy(
        not ok and tostring(err):find("a/other would be discarded too", 1, true),
        tostring(err)
      )
      h.eq(before, short(dir))
    end,
  },
  {
    "discarding a file refuses while the last commit has others in its place",
    function()
      local dir = status(function(root)
        vim.fn.mkdir(root .. "/dir")
        h.write(root .. "/dir/f", { "f", "is", "a", "file" })
        h.write(root .. "/dir/g", { "g" })
        h.commit(root, "dir")
        h.git(root, "rm", "--quiet", "dir/g")
        h.git(root, "mv", "dir/f", "temporary")
        vim.fn.delete(root .. "/dir", "d")
        h.git(root, "mv", "temporary", "dir")
      end)
      local before = short(dir)
      local asked = h.answers(true)
      h.press("^R", "0")
      local ok, err = pcall(run, "discard")
      h.eq({}, asked())
      h.truthy(not ok and tostring(err):find("dir/g", 1, true), tostring(err))
      h.eq(before, short(dir))
    end,
  },
  {
    "a file is discarded alone, whatever its name means to git",
    function()
      local dir = status(function(root)
        h.write(root .. "/:a", { "colon" })
        h.commit(root, "colon")
        h.write(root .. "/:a", { "changed" })
        h.write(root .. "/a", { "changed" })
      end)
      local asked = h.answers(true)
      h.press(":a$", "0")
      run("discard")
      asked()
      eventually_short(dir, " M a\n")
    end,
  },
}
