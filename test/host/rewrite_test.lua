local h = dofile("test/host/helper.lua")

---A repository of the commits one, two, three and four, each adding a file.
local function repository()
  local dir = h.repository()
  for _, name in ipairs({ "one", "two", "three", "four" }) do
    h.write(dir .. "/" .. name, { name })
    h.commit(dir, name)
  end
  h.ex("silent! only")
  h.ex("GinLog --format=%s")
  h.view("log")
  return dir
end

---The subjects of the history, the first commit first.
local function history(dir)
  return (h.git(dir, "log", "--reverse", "--format=%s"):gsub("\n$", ""):gsub("\n", " "))
end

local function eventually_history(dir, expected)
  h.eventually(function()
    return history(dir) == expected and not require("gin.operation").read(require("gin.host"), dir)
  end, function()
    return "history: " .. history(dir) .. h.messages()
  end)
end

local function files_of(dir, rev)
  return (h.git(dir, "show", "--name-only", "--format=", rev):gsub("\n$", ""):gsub("\n", " "))
end

---Run the action `name` on the lines `first`..`last`.
local function act(name, first, last)
  local bufnr = vim.fn.bufnr()
  require("gin.action").run(require("gin"), require("gin.host"), bufnr, name, first, last or first)
end

return {
  {
    "J joins a commit to its parent, whose message stays, leaving other changes alone",
    function()
      local dir = repository()
      h.write(dir .. "/one", { "changed" })
      h.press("three", "J")
      eventually_history(dir, "one two four")
      h.eq("three two", files_of(dir, "HEAD^"))
      h.eq(" M one\n", h.git(dir, "status", "--short"))
      h.eventually_lines({ "four", "two", "one" })
    end,
  },
  {
    "J joins a commit to the selected one, wherever it is",
    function()
      local dir = repository()
      h.press("one", "x")
      h.press("four", "J")
      eventually_history(dir, "one two three")
      h.eq("four one", files_of(dir, "HEAD~2"))
      h.eventually_lines({ "three", "two", "one" })
      h.eq(0, #require("gin.selection").list(require("gin.host"), dir))
    end,
  },
  {
    "J in visual mode joins the lines to the first commit of them made",
    function()
      local dir = repository()
      h.press("four", "VjjJ")
      eventually_history(dir, "one two")
      h.eq("four three two", files_of(dir, "HEAD"))
    end,
  },
  {
    "squash asks for the message of both",
    function()
      local dir = repository()
      act("squash", 1)
      h.view("editor")
      h.ex("silent! %delete _")
      vim.fn.setline(1, "both")
      h.ex("silent wq")
      eventually_history(dir, "one two both")
    end,
  },
  {
    "cw edits the message of a commit, and giving it up changes nothing",
    function()
      local dir = repository()
      local before = h.git(dir, "rev-parse", "HEAD")
      h.press("two", "cw")
      h.view("editor")
      h.eq("two", h.lines()[1])
      h.ex("silent! bdelete!")
      h.eventually(function()
        return not require("gin.operation").read(require("gin.host"), dir)
      end, h.messages)
      h.eq(before, h.git(dir, "rev-parse", "HEAD"))
      h.eq("## main\n", h.git(dir, "status", "--short", "--branch"))
      h.ex("silent! only")
      h.press("two", "cw")
      h.view("editor")
      vim.fn.setline(1, "second")
      h.ex("silent wq")
      eventually_history(dir, "one second three four")
    end,
  },
  {
    "cw on the last commit leaves out what is staged",
    function()
      local dir = repository()
      h.write(dir .. "/five", { "five" })
      h.git(dir, "add", "five")
      h.press("four", "cw")
      h.view("editor")
      vim.fn.setline(1, "last")
      h.ex("silent wq")
      eventually_history(dir, "one two three last")
      h.eq("four", files_of(dir, "HEAD"))
      h.eq("A  five\n", h.git(dir, "status", "--short"))
    end,
  },
  {
    "dd takes commits out, the first one of all too",
    function()
      local dir = repository()
      h.press("one", "dd")
      eventually_history(dir, "two three four")
      h.eventually_lines({ "four", "three", "two" })
      h.press("three", "Vjd")
      eventually_history(dir, "four")
    end,
  },
  {
    "fixup:staged puts what is staged in a commit",
    function()
      local dir = repository()
      h.write(dir .. "/two", { "better" })
      h.git(dir, "add", "two")
      act("fixup:staged", 3)
      h.eventually(function()
        return h.git(dir, "show", "main~2:two") == "better\n"
      end, h.messages)
      eventually_history(dir, "one two three four")
      h.eq("", h.git(dir, "status", "--short"))
    end,
  },
  {
    "gS takes a commit apart in the status, its message at hand for each part",
    function()
      local dir = repository()
      h.write(dir .. "/extra", { "extra" })
      h.write(dir .. "/three", { "3" })
      h.commit(dir, "wide\n\nwith a body")
      h.write(dir .. "/six", { "six" })
      h.commit(dir, "six")
      h.ex("GinLog! --format=%s")
      h.eventually(function()
        return h.lines()[1] == "six"
      end)
      h.press("wide", "gS")
      h.view("status")
      h.eq({ "## HEAD (no branch)", " A extra", " M three" }, h.lines())
      h.press("extra", "x")
      h.eventually(function()
        return h.lines()[2] == "A  extra"
      end, h.messages)
      h.press("extra", "cc")
      h.view("editor")
      local text = table.concat(h.lines(), "\n")
      h.truthy(text:find("#   wide\n#\n#   with a body\n", 1, true), text)
      vim.fn.setline(1, "extra")
      h.ex("silent wq")
      h.eventually(function()
        return history(dir) == "one two three four extra"
      end, h.messages)
      h.git(dir, "commit", "-qam", "rest")
      h.ex("silent! only")
      h.ex("GinStatus!")
      h.eventually(function()
        return h.lines()[2] == nil
      end)
      act("continue", 1)
      eventually_history(dir, "one two three four extra rest six")
    end,
  },
  {
    "what a published commit is changed by asks first",
    function()
      local dir = repository()
      h.git(dir, "update-ref", "refs/remotes/origin/main", "HEAD^")
      local before = h.git(dir, "rev-parse", "HEAD")
      local asked = h.answers(false)
      h.press("two", "dd")
      h.eq(1, #asked())
      h.eq(before, h.git(dir, "rev-parse", "HEAD"))
      asked = h.answers()
      h.press("four", "dd")
      h.eq(0, #asked())
      eventually_history(dir, "one two three")
    end,
  },
  {
    "a merge between is made again",
    function()
      local dir = repository()
      h.git(dir, "switch", "-qc", "side", "HEAD~2")
      h.write(dir .. "/side", { "side" })
      h.commit(dir, "side")
      h.git(dir, "switch", "-q", "main")
      h.git(dir, "merge", "-q", "--no-edit", "side")
      h.ex("GinLog! --format=%s")
      h.eventually(function()
        return h.lines()[1]:find("^Merge") ~= nil
      end)
      h.press("^two", "dd")
      h.eventually(function()
        return not history(dir):find("two")
          and h.git(dir, "log", "-1", "--format=%s"):find("^Merge")
      end, h.messages)
      h.eq("1\n", h.git(dir, "rev-list", "--merges", "--count", "HEAD"))
    end,
  },
  {
    "merge and rebase bring a branch in",
    function()
      local dir = repository()
      h.git(dir, "switch", "-qc", "topic", "HEAD~2")
      h.write(dir .. "/topic", { "topic" })
      h.commit(dir, "topic")
      h.ex("GinBranch")
      h.view("branch")
      local line = vim.fn.search("main", "n")
      act("rebase", line)
      eventually_history(dir, "one two three four topic")
      h.git(dir, "switch", "-q", "main")
      h.ex("GinBranch!")
      h.eventually(function()
        return vim.fn.search("^\\* main", "n") > 0
      end)
      act("merge:ff-only", vim.fn.search("topic", "n"))
      eventually_history(dir, "one two three four topic")
      h.eq("main\n", h.git(dir, "branch", "--show-current"))
    end,
  },
}
