local h = dofile("test/host/helper.lua")

---A repository on main of the commits one and two, with topic at one.
local function repository()
  local dir = h.repository()
  h.write(dir .. "/a", { "one" })
  h.commit(dir, "one")
  h.git(dir, "branch", "-M", "main")
  h.git(dir, "branch", "topic")
  h.write(dir .. "/a", { "one", "two" })
  h.commit(dir, "two")
  h.ex("silent! only")
  return dir
end

---Give `dir` a remote named origin holding its branches.
local function publish(dir)
  local remote = h.tempdir()
  h.git(remote, "init", "--quiet", "--bare")
  h.git(dir, "remote", "add", "origin", remote)
  h.git(dir, "push", "--quiet", "--set-upstream", "origin", "main", "topic")
  return remote
end

local function open(command, view)
  h.ex(command)
  return h.view(view)
end

---Answer the prompts of vim-gin with `answers`, and return the texts they
---offered.
local function type_in(...)
  local host, answers, offered = require("gin.host"), { ... }, {}
  local input = host.input
  ---@diagnostic disable-next-line: duplicate-set-field
  host.input = function(_, _, text)
    offered[#offered + 1] = text or ""
    if #answers <= 1 then
      host.input = input
    end
    return table.remove(answers, 1)
  end
  return offered
end

local function act(name)
  require("gin.action").run(
    require("gin"),
    require("gin.host"),
    vim.fn.bufnr(),
    name,
    vim.fn.line("."),
    vim.fn.line(".")
  )
end

local function eventually_git(dir, expected, ...)
  local argv = { ... }
  h.eventually(function()
    return require("gin").git(argv, { cwd = dir }).stdout == expected
  end, function()
    return ("%s printed %q\n%s"):format(
      table.concat(argv, " "),
      require("gin").git(argv, { cwd = dir }).stdout,
      h.messages()
    )
  end)
end

local NAMES = { "for-each-ref", "--format=%(refname:lstrip=1)" }

local function eventually_refs(dir, expected)
  eventually_git(dir, table.concat(expected, "\n") .. "\n", NAMES[1], NAMES[2])
end

return {
  {
    "a list keeps one line for each entry, unfolded and out of the buffer list",
    function()
      local dir = repository()
      h.write(dir .. "/a", { "stashed" })
      h.git(dir, "stash")
      h.git(dir, "tag", "v1")
      h.ex("filetype plugin on")
      h.ex("set wrap foldenable")
      for _, view in ipairs({ "status", "log", "reflog", "branch", "tag", "stash", "worktree" }) do
        for _ = 1, 2 do
          open("Gin" .. view:sub(1, 1):upper() .. view:sub(2), view)
          h.eventually(function()
            return vim.fn.getbufvar("%", "&buflisted") == 0
          end, view)
          h.eq(
            { view, 0, 0 },
            { view, vim.fn.getwinvar(0, "&wrap"), vim.fn.getwinvar(0, "&foldenable") }
          )
          h.ex("enew")
        end
      end
      open("GinLog", "log")
      h.ex("new")
      open("GinLog", "log")
      h.eq(0, vim.fn.getbufvar("%", "&buflisted"))
      h.ex("silent! only | enew")

      h.ex("set hidden")
      h.ex("GinTag")
      local bufnr = vim.fn.bufnr()
      h.ex("enew")
      h.eventually(function()
        return vim.fn.getbufvar(bufnr, "&filetype") == "gin-tag"
      end, h.messages)
      h.ex("buffer " .. bufnr)
      h.eq({ 0, 0 }, { vim.fn.getwinvar(0, "&wrap"), vim.fn.getwinvar(0, "&foldenable") })
      h.ex("enew | set hidden&")

      h.ex("GinLog ++opener=tabedit -2")
      bufnr = vim.fn.bufnr()
      h.ex("tabprevious")
      h.eventually(function()
        return vim.fn.getbufvar(bufnr, "&filetype") == "gin-log"
      end, h.messages)
      h.ex("tabnext")
      h.eq(0, vim.fn.getwinvar(0, "&wrap"))
      h.ex("tabclose | silent! only")

      vim.fn.bufload(vim.fn.bufadd(dir .. "/a"))
      require("gin.host").open(dir .. "/a", {})
      h.eq(1, vim.fn.getbufvar("%", "&buflisted"))
      h.eq({ 1, 1 }, { vim.fn.getwinvar(0, "&wrap"), vim.fn.getwinvar(0, "&foldenable") })
      h.ex("filetype plugin off")
    end,
  },
  {
    "<CR> leads from a branch to its log, and <S-CR> to its commit",
    function()
      local dir = repository()
      publish(dir)
      open("GinBranch --all -vv", "branch")
      h.press("^  topic", "<CR>")
      h.view("log")
      h.eq(1, #h.lines())
      open("GinBranch --all -vv", "branch")
      h.press("remotes/origin/main", "<S-CR>")
      h.view("show")
      h.truthy(tostring(vim.fn.bufname("%")):find("#origin/main", 1, true))
    end,
  },
  {
    "a branch is found in a format of the user's own as well",
    function()
      repository()
      open("GinBranch --format=%(objectname:short)", "branch")
      vim.fn.cursor(2, 1)
      h.press("\\%2l", "yy")
      h.eq("topic", vim.fn.getreg('"'))
    end,
  },
  {
    "showing branches never makes one",
    function()
      local dir = repository()
      open("GinBranch topi*", "branch")
      h.eq({ "  topic" }, h.lines())
      open("GinBranch new", "branch")
      h.eq({ "" }, h.lines())
      eventually_refs(dir, { "heads/main", "heads/topic" })
    end,
  },
  {
    "branches are switched to, made and renamed",
    function()
      local dir = repository()
      open("GinBranch", "branch")
      h.press("topic", "i")
      eventually_git(dir, "topic\n", "branch", "--show-current")
      h.eventually_lines({ "  main", "* topic" })
      type_in("fix")
      h.press("main", "o")
      eventually_git(dir, "fix\n", "branch", "--show-current")
      h.eventually_lines({ "* fix", "  main", "  topic" })
      local offered = type_in("subject")
      h.press("topic", "cw")
      eventually_refs(dir, { "heads/fix", "heads/main", "heads/subject" })
      h.eq({ "topic" }, offered)
    end,
  },
  {
    "switching to a remote branch makes a local one that follows it",
    function()
      local dir = repository()
      publish(dir)
      h.git(dir, "branch", "--quiet", "-D", "topic")
      open("GinBranch -r", "branch")
      h.press("origin/topic", "i")
      eventually_git(dir, "topic\n", "branch", "--show-current")
      eventually_git(dir, "origin/topic\n", "rev-parse", "--abbrev-ref", "@{upstream}")
      open("GinBranch! -r", "branch")
      h.press("origin/main", "i")
      eventually_git(dir, "main\n", "branch", "--show-current")
    end,
  },
  {
    "deleting asks only for a branch not merged",
    function()
      local dir = repository()
      h.git(dir, "switch", "--quiet", "--create", "loose", "topic")
      h.commit(dir, "loose")
      h.git(dir, "switch", "--quiet", "main")
      open("GinBranch", "branch")
      local asked = h.answers(false, true)
      h.press("topic", "dd")
      eventually_refs(dir, { "heads/loose", "heads/main" })
      h.eventually_lines({ "  loose", "* main" })
      h.press("loose", "dd")
      h.press("loose", "dd")
      eventually_refs(dir, { "heads/main" })
      local question = "gin: loose is not merged; delete it?"
      h.eq({ question, question }, asked())
      h.eventually(function()
        return h.messages():find("Deleted branch loose (was ", 1, true) ~= nil
      end, h.messages)
    end,
  },
  {
    "deleting a remote branch asks, and deletes it there",
    function()
      local dir = repository()
      local remote = publish(dir)
      open("GinBranch -r", "branch")
      local asked = h.answers(true)
      h.press("origin/topic", "dd")
      eventually_refs(remote, { "heads/main" })
      h.eq({ "gin: delete topic on origin, for everyone?" }, asked())
    end,
  },
  {
    "a branch is pushed, and brought up to its upstream while on another",
    function()
      local dir = repository()
      local remote = publish(dir)
      h.git(dir, "branch", "new")
      open("GinBranch", "branch")
      h.press("new", "0")
      act("push")
      eventually_refs(remote, { "heads/main", "heads/new", "heads/topic" })
      eventually_git(dir, "origin/new\n", "rev-parse", "--abbrev-ref", "new@{upstream}")
      h.git(remote, "update-ref", "refs/heads/topic", h.git(dir, "rev-parse", "main"):sub(1, 40))
      h.press("topic", "0")
      act("pull")
      eventually_git(dir, "two\n", "log", "-1", "--format=%s", "topic")
    end,
  },
  {
    "tags are shown, their messages with them, and deleted",
    function()
      local dir = repository()
      h.git(dir, "tag", "v1", "topic")
      h.git(dir, "tag", "-a", "-m", "Second\n\nv1 is old\nmore", "v2")
      open("GinTag -n5", "tag")
      h.press("more", "<S-CR>")
      h.view("log")
      h.truthy(tostring(vim.fn.bufname("%")):find("#v2", 1, true))
      open("GinTag -n5", "tag")
      h.press("^v1", "<CR>")
      h.view("show")
      h.truthy(tostring(vim.fn.bufname("%")):find("#v1", 1, true))
      open("GinTag -n5", "tag")
      h.press("^v2", "dd")
      eventually_refs(dir, { "heads/main", "heads/topic", "tags/v1" })
    end,
  },
  {
    "a stash is shown with the new files it holds, brought back and dropped",
    function()
      local dir = repository()
      h.write(dir .. "/a", { "one", "two", "three" })
      h.write(dir .. "/new", { "new" })
      open("GinStatus", "status")
      act("stash:all")
      eventually_git(dir, "", "status", "--porcelain")
      open("GinStash", "stash")
      h.truthy(h.lines()[1]:find("^stash@{0}: WIP on main: "), h.lines()[1])
      h.press("stash", "<CR>")
      h.view("show")
      h.truthy(vim.fn.search("^+three", "cw") > 0 and vim.fn.search("^+new", "cw") > 0)
      open("GinStash", "stash")
      h.press("stash", "p")
      eventually_git(dir, " M a\n?? new\n", "status", "--porcelain")
      local asked = h.answers(false, true)
      h.press("stash", "dd")
      h.truthy(h.git(dir, "stash", "list") ~= "")
      h.press("stash", "dd")
      eventually_git(dir, "", "stash", "list")
      h.eq(2, #asked())
    end,
  },
  {
    "the stash of the line is popped, though another was made since",
    function()
      local dir = repository()
      h.write(dir .. "/a", { "first" })
      h.git(dir, "stash", "push", "-m", "first")
      open("GinStash", "stash")
      h.write(dir .. "/a", { "second" })
      h.git(dir, "stash", "push", "-m", "second")
      h.press("first", "P")
      eventually_git(dir, "stash@{0}: On main: second\n", "stash", "list")
      h.eq("+first\n", h.git(dir, "diff"):match("%+first\n"))
    end,
  },
  {
    "a worktree is added, moved into and removed",
    function()
      local dir = repository()
      open("GinWorktree", "worktree")
      h.eq(1, #h.lines())
      local offered = type_in("feature/x", dir .. "/.worktrees/x")
      h.press("main", "o")
      h.eventually(function()
        -- Read again on the way, it has a line of no branch yet.
        return #h.lines() == 2 and table.concat(h.lines(), "\n"):find("feature/x", 1, true)
      end, h.messages)
      h.eq(dir .. "/.worktrees/feature-x", offered[2])
      h.press("feature/x", "<CR>")
      h.eq(dir .. "/.worktrees/x", tostring(vim.fn.getcwd()))
      h.ex("cd " .. vim.fn.fnameescape(dir))
      h.write(dir .. "/.worktrees/x/new", { "new" })
      local asked = h.answers(false, true)
      h.press("feature/x", "dd")
      h.eq(2, #h.lines())
      h.press("feature/x", "dd")
      h.eventually(function()
        return #h.lines() == 1
      end, h.messages)
      h.eq(2, #asked())
      h.eq(0, vim.fn.isdirectory(dir .. "/.worktrees/x"))
    end,
  },
  {
    "the panel tells of the branch, the tag and the worktree",
    function()
      local dir = repository()
      publish(dir)
      h.git(dir, "tag", "-a", "-m", "Message of the tag", "v2")
      h.commit(dir, "three")
      local host = require("gin.host")
      local function told(command, view)
        local bufnr = open(command, view)
        local meta = assert(require("gin.view").meta(host, bufnr))
        local detail = assert(require("gin.view").get(view).detail, view)
        local details
        detail.fetch(require("gin"), meta, 1, assert(detail.key(meta, 1)), function(found)
          details = found
        end)
        h.eventually(function()
          return details
        end)
        local out = {}
        for _, line in ipairs(detail.lines(host, details, 60, require("gin.glyph").PRESETS.ascii)) do
          for _, chunk in ipairs(line) do
            out[#out + 1] = chunk.text
          end
          out[#out + 1] = "\n"
        end
        return table.concat(out)
      end
      local branch = told("GinBranch", "branch")
      h.truthy(branch:find("^main\n"), branch)
      h.truthy(branch:find("Upstream  origin/main  1 ahead", 1, true), branch)
      h.truthy(branch:find("\nthree\n", 1, true), branch)
      local tag = told("GinTag", "tag")
      h.truthy(tag:find("\nMessage of the tag\n", 1, true), tag)
      h.write(dir .. "/new", { "x" })
      local tree = told("GinWorktree", "worktree")
      h.truthy(tree:find("Changes  1 file\n", 1, true), tree)
    end,
  },
  {
    ":GinCd and its kin go to the root of the worktree",
    function()
      local dir = repository()
      vim.fn.mkdir(dir .. "/sub")
      for _, command in ipairs({ "GinCd", "GinLcd", "GinTcd" }) do
        h.ex("cd " .. vim.fn.fnameescape(dir .. "/sub"))
        h.ex("enew")
        h.ex(command)
        h.eq(dir, tostring(vim.fn.getcwd()))
      end
    end,
  },
  {
    "a branch named like a directory is taken for the branch",
    function()
      local dir = repository()
      vim.fn.mkdir(dir .. "/docs")
      h.write(dir .. "/docs/f", { "f" })
      h.git(dir, "branch", "docs")
      open("GinBranch", "branch")
      h.press("docs", "<CR>")
      h.view("log")
      h.truthy(vim.fn.search("two", "cw") > 0, "no commit in the log")
      open("GinBranch", "branch")
      h.press("docs", "<S-CR>")
      h.view("show")
      h.truthy(vim.fn.search("^+two", "cw") > 0, "no commit shown")
    end,
  },
  {
    "forcing a push asks about the branch it replaces",
    function()
      local dir = repository()
      local remote = publish(dir)
      local main = h.git(remote, "rev-parse", "main")
      h.git(dir, "branch", "--quiet", "mine", "topic")
      h.git(dir, "branch", "--quiet", "--set-upstream-to=origin/main", "mine")
      h.git(dir, "tag", "mine", "main")
      open("GinBranch", "branch")
      h.git(dir, "config", "push.default", "upstream")
      h.press("mine", "0")
      local asked = h.answers(false)
      act("push:force")
      h.eq({ "gin: replace main on origin with mine, for everyone?" }, asked())
      h.eq(main, h.git(remote, "rev-parse", "main"))
      h.git(dir, "config", "push.default", "simple")
      asked = h.answers(true)
      act("push:force")
      h.eq({ "gin: replace mine on origin, for everyone?" }, asked())
      eventually_git(remote, h.git(dir, "rev-parse", "topic"), "rev-parse", "--verify", "mine")
      h.eq(main, h.git(remote, "rev-parse", "main"))
    end,
  },
  {
    "a branch that follows a local one is pushed to the remote",
    function()
      local dir = repository()
      local remote = publish(dir)
      h.git(dir, "branch", "--quiet", "--track", "mine", "main")
      open("GinBranch", "branch")
      h.press("mine", "0")
      act("push")
      eventually_refs(remote, { "heads/main", "heads/mine", "heads/topic" })
    end,
  },
  {
    "removing a worktree asks about untracked files git is set to hide, and about commits",
    function()
      local dir = repository()
      h.git(dir, "worktree", "add", "--quiet", "--detach", dir .. "/.worktrees/x")
      h.git(dir, "config", "status.showUntrackedFiles", "no")
      h.write(dir .. "/.worktrees/x/notes", { "notes" })
      open("GinWorktree", "worktree")
      local asked = h.answers(false)
      h.press("worktrees/x", "dd")
      h.eq(1, #asked())
      h.commit(dir .. "/.worktrees/x", "notes")
      open("GinWorktree!", "worktree")
      h.eventually(function()
        return vim.fn.search(h.git(dir .. "/.worktrees/x", "rev-parse", "HEAD"):sub(1, 7), "cw") > 0
      end)
      asked = h.answers(false)
      h.press("worktrees/x", "dd")
      h.eq({
        "gin: remove " .. dir .. "/.worktrees/x, losing the commits no branch or tag has there?",
      }, asked())
      h.eq(1, vim.fn.isdirectory(dir .. "/.worktrees/x"))
    end,
  },
  {
    "stashes and worktrees made elsewhere show once the view is come back to",
    function()
      local dir = repository()
      h.git(dir, "worktree", "add", "--quiet", "--detach", dir .. "/.worktrees/x")
      open("GinWorktree", "worktree")
      h.eq(2, #h.lines())
      h.git(dir, "worktree", "remove", dir .. "/.worktrees/x")
      h.ex("doautocmd <nomodeline> FocusGained")
      h.eventually(function()
        return #h.lines() == 1
      end)
    end,
  },
  {
    "a push to the default remote goes where its push refspec says",
    function()
      local dir = repository()
      local remote = publish(dir)
      h.git(dir, "config", "--add", "remote.origin.push", "refs/heads/*:refs/heads/for/*")
      h.git(dir, "branch", "--quiet", "--no-track", "mine", "main")
      open("GinBranch", "branch")
      h.press("mine", "0")
      act("push")
      eventually_refs(remote, { "heads/for/mine", "heads/main", "heads/topic" })
      local other = h.tempdir()
      h.git(other, "init", "--quiet", "--bare")
      h.git(dir, "remote", "add", "two", other)
      h.git(dir, "branch", "--quiet", "--no-track", "a=b", "main")
      open("GinBranch!", "branch")
      h.eventually(function()
        return vim.fn.search("a=b", "n") > 0
      end)
      h.press("a=b", "0")
      local host = require("gin.host")
      local input = host.input
      ---@diagnostic disable-next-line: duplicate-set-field
      host.input = function()
        return "two"
      end
      act("push")
      host.input = input
      eventually_refs(other, { "heads/a=b" })
    end,
  },
}
