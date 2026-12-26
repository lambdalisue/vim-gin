local h = dofile("test/host/helper.lua")

local BASE = "https://github.com/me/it/"

local function rev(dir, name)
  return (h.git(dir, "rev-parse", name):gsub("\n", ""))
end

---A repository on main, whose origin on GitHub has it, with the file
---sub/a.lua open.
local function repository()
  local dir = h.repository()
  vim.fn.mkdir(dir .. "/sub")
  h.write(dir .. "/sub/a.lua", { "one", "two", "three" })
  h.commit(dir, "one (#7)")
  h.git(dir, "branch", "-M", "main")
  h.git(dir, "remote", "add", "origin", "git@github.com:me/it.git")
  h.git(dir, "update-ref", "refs/remotes/origin/main", "HEAD")
  h.ex("silent! only")
  h.ex("edit " .. vim.fn.fnameescape(dir .. "/sub/a.lua"))
  return dir
end

---What `:GinBrowse {args} -n` tells.
local function told(args, range)
  h.ex((range or "") .. "GinBrowse " .. args .. " -n")
  return h.messages():match("([^\n]*)$")
end

return {
  {
    ":GinBrowse finds the page of the file, at the lines of a range",
    function()
      local dir = repository()
      h.eq(BASE .. "blob/main/sub/a.lua", told(""))
      h.eq(BASE .. "blob/main/sub/a.lua?plain=1#L2", told("", "2"))
      h.eq(BASE .. "blob/main/sub/a.lua?plain=1#L1-L3", told("", "%"))
      h.eq(BASE .. "blob/" .. rev(dir, "HEAD") .. "/sub/a.lua", told("--permalink"))
      h.eq(BASE .. "tree/main/sub", told("HEAD sub"))
      h.eq(BASE .. "tree/main", told("++repository"))
      h.eq(BASE:sub(1, -2), told("--home"))
      h.eq(BASE .. "commit/" .. rev(dir, "HEAD"), told("--commit"))
      h.eq(BASE .. "pull/7", told("--pr"))
    end,
  },
  {
    "a detached HEAD is named by its commit, and a remote branch by its name there",
    function()
      local dir = repository()
      h.git(dir, "switch", "--quiet", "--detach")
      h.eq(BASE .. "blob/" .. rev(dir, "HEAD") .. "/sub/a.lua", told(""))
      h.eq(BASE .. "blob/main/sub/a.lua", told("origin/main"))
    end,
  },
  {
    "the pull request of a commit is that of the merge that brought it",
    function()
      local dir = repository()
      h.git(dir, "switch", "--quiet", "--create", "topic")
      h.commit(dir, "topic")
      h.git(dir, "switch", "--quiet", "main")
      h.git(
        dir,
        "merge",
        "--quiet",
        "--no-ff",
        "-m",
        "Merge pull request #12 from me/topic",
        "topic"
      )
      h.git(dir, "update-ref", "refs/remotes/origin/main", "HEAD")
      h.eq(BASE .. "pull/12", told("--pr topic"))
    end,
  },
  {
    "++yank yanks the address, and the browser of the system opens it",
    function()
      local dir = repository()
      local bin = h.tempdir()
      local name = vim.fn.has("mac") == 1 and "open" or "xdg-open"
      h.write(bin .. "/" .. name, { "#!/bin/sh", 'printf "%s\\n" "$1" >> ' .. bin .. "/opened" })
      vim.fn.setfperm(bin .. "/" .. name, "rwxr-xr-x")
      local path = vim.fn.eval("$PATH")
      vim.fn.setenv("PATH", bin .. ":" .. path)
      h.ex("GinBrowse ++yank=a --home")
      h.eq(BASE:sub(1, -2), vim.fn.getreg("a"))
      h.ex("GinLog")
      h.view("log")
      h.press("^commit", "0")
      require("gin.action").run(require("gin"), require("gin.host"), vim.fn.bufnr(), "browse", 1, 1)
      h.eventually(function()
        local file = io.open(bin .. "/opened")
        local opened = file and file:read("*a")
        if file then
          file:close()
        end
        local home, commit = BASE:sub(1, -2) .. "\n", BASE .. "commit/" .. rev(dir, "HEAD") .. "\n"
        return opened == home .. commit or opened == commit .. home
      end, h.messages)
      vim.fn.setenv("PATH", path)
    end,
  },
  {
    "a host that runs a known service is told by g:gin_browse_aliases",
    function()
      local dir = repository()
      h.git(dir, "remote", "set-url", "origin", "ssh://git@git.example.com/me/it")
      h.truthy(told("--home"):find("g:gin_browse_aliases", 1, true))
      h.ex("let g:gin_browse_aliases = {'git.example.com': 'github.com'}")
      h.eq("https://git.example.com/me/it", told("--home"))
      h.ex("unlet g:gin_browse_aliases")
    end,
  },
  {
    "a directory is found from the current one",
    function()
      local dir = repository()
      vim.fn.mkdir(dir .. "/sub/inner")
      h.write(dir .. "/sub/inner/f", { "f" })
      h.commit(dir, "inner")
      h.git(dir, "update-ref", "refs/remotes/origin/main", "HEAD")
      h.ex("cd sub")
      h.eq(BASE .. "tree/main/sub/inner", told("inner"))
      h.eq(BASE .. "tree/main/sub/inner", told("inner/"))
      h.eq(BASE .. "tree/main/sub", told("."))
      h.eq(BASE .. "tree/main", told(".."))
      h.ex("cd " .. vim.fn.fnameescape(dir))
    end,
  },
}
