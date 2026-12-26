-- The pages of a hosting service for what a repository holds.

local M = {}

---What a page is asked for.
---@class gin.PageOptions
---@field rev? string a commit, a branch or a tag, HEAD by default
---@field path? string relative to the root of the worktree, "" for the root itself
---@field first? integer the first line to point at
---@field last? integer the last line to point at
---@field remote? string the remote whose page is meant
---@field home? boolean the page of the repository
---@field commit? boolean the page of the commit
---@field pr? boolean the page of the pull request the commit came with
---@field permalink? boolean name the commit rather than the branch or the tag

---@class gin.HostingService
---@field nested? boolean a repository may lie deeper than under its owner
---@field commit string the path of a commit's page, before its ID
---@field tree string the path of a directory's page
---@field blob string the path of a file's page
---@field lines fun(first: integer, last?: integer): string
---@field pr? string the path of a pull request's page
---@field numbers? string[] the patterns of its number in the message of the commit merging it

---@type table<string, gin.HostingService>
local SERVICES = {
  ["github.com"] = {
    commit = "commit/",
    tree = "tree/",
    blob = "blob/",
    lines = function(first, last)
      return "?plain=1#L" .. first .. (last and "-L" .. last or "")
    end,
    pr = "pull/",
    numbers = { "Merge pull request #(%d+)", "^[^\n]* %(#(%d+)%)%f[\n%z]" },
  },
  ["gitlab.com"] = {
    nested = true,
    commit = "-/commit/",
    tree = "-/tree/",
    blob = "-/blob/",
    lines = function(first, last)
      return "?plain=1#L" .. first .. (last and "-" .. last or "")
    end,
    pr = "-/merge_requests/",
    numbers = { "See merge request [^\n]*!(%d+)" },
  },
  ["bitbucket.org"] = {
    commit = "commits/",
    tree = "src/",
    blob = "src/",
    lines = function(first, last)
      return "#lines-" .. first .. (last and ":" .. last or "")
    end,
  },
}

---The host and the path a remote's URL names, however it is written.
---@param url string
---@return string? host
---@return string? path
function M.parse(url)
  local host, path = url:match("^%a[%w+.-]*://([^/]+)/+(.+)$")
  if not host then
    host, path = url:match("^([^/:]+):/*(.+)$")
  end
  if not host then
    return nil
  end
  return host:gsub("^.*@", ""):gsub(":%d+$", ""), (path:gsub("/+$", ""):gsub("%.git$", ""))
end

---@param text string
---@return string
local function encode(text)
  return (
    text:gsub("[^%w/@:._~!$&'()*+,;=-]", function(char)
      return ("%%%02X"):format(char:byte())
    end)
  )
end

---The service at the remote `url`, and the address of the repository there.
---@param url string
---@param aliases table<string, string> the services by the hosts running one of their own
---@return gin.HostingService
---@return string
function M.service(url, aliases)
  local host, path = M.parse(url)
  if not host or not path then
    error(("gin: %s is on no hosting service"):format(url), 0)
  end
  local service = SERVICES[(aliases[host] or host):lower():gsub("_", ".")]
  if not service then
    error(
      ("gin: %s is no hosting service known; tell which it runs in g:gin_browse_aliases"):format(
        host
      ),
      0
    )
  end
  if not service.nested then
    path = path:match("^[^/]+/[^/]+") or path
  end
  return service, "https://" .. host .. "/" .. encode(path)
end

---The number of the pull request the message of a commit merging it names.
---@param service gin.HostingService
---@param message string
---@return string?
function M.pr_number(service, message)
  for _, pattern in ipairs(service.numbers or {}) do
    local number = message:match(pattern)
    if number then
      return number
    end
  end
  return nil
end

---The address of the page of a file or a directory.
---@param service gin.HostingService
---@param base string
---@param kind "tree"|"blob"
---@param rev string
---@param opts gin.PageOptions
---@return string
function M.object(service, base, kind, rev, opts)
  local path = opts.path or ""
  local url = base
    .. "/"
    .. service[kind]
    .. encode(rev)
    .. (path ~= "" and "/" .. encode(path) or "")
  if kind == "tree" or not opts.first then
    return url
  end
  if service == SERVICES["bitbucket.org"] and path:find("%.md$") then
    -- Its page of a Markdown file is the file rendered, without line numbers.
    url = base .. "/annotate/" .. encode(rev) .. "/" .. encode(path)
  end
  return url .. service.lines(opts.first, opts.last ~= opts.first and opts.last or nil)
end

---The address of the page `opts` asks for, of the repository at `root`.
---@param gin gin.Api
---@param root string
---@param opts gin.PageOptions
---@param aliases table<string, string>
---@return string
function M.url(gin, root, opts, aliases)
  local function query(...)
    return gin.git({ ... }, { cwd = root })
  end
  local function ask(...)
    local result = query(...)
    return result.code == 0 and result.stdout:gsub("\n+$", "") or nil
  end

  local rev = opts.rev or "HEAD"
  local id = ask("rev-parse", "--verify", "--quiet", rev .. "^{commit}")
  if not id then
    error("gin: no commit is named " .. rev, 0)
  end

  local remote = opts.remote
  if not remote then
    local names = {}
    for name in (ask("remote") or ""):gmatch("[^\n]+") do
      names[#names + 1] = name
    end
    local containing =
      ask("for-each-ref", "--contains=" .. id, "--format=%(refname)", "refs/remotes")
    for _, name in ipairs(names) do
      if ("\n" .. (containing or "")):find("\nrefs/remotes/" .. name .. "/", 1, true) then
        remote = (not remote or name == "origin") and name or remote
      end
    end
    remote = remote or "origin"
  end
  local fetched = ask("remote", "get-url", remote)
  if not fetched then
    error("gin: no remote is named " .. remote, 0)
  end
  local service, base = M.service(fetched:match("[^\n]*"), aliases)

  if opts.home then
    return base
  elseif opts.commit then
    return base .. "/" .. service.commit .. id
  elseif opts.pr then
    if not service.pr then
      error("gin: the pull requests there cannot be told from the commits", 0)
    end
    local number = M.pr_number(service, ask("log", "-1", "--format=%B", id) or "")
    if not number then
      local head = ask("rev-parse", "--abbrev-ref", remote .. "/HEAD")
      local merges = ask(
        "log",
        "--merges",
        "--reverse",
        "--ancestry-path",
        "--format=%B",
        id .. ".." .. (head or remote .. "/main")
      )
      number = M.pr_number(service, merges or "")
    end
    if not number then
      error("gin: no pull request is known to have brought " .. rev, 0)
    end
    return base .. "/" .. service.pr .. number
  end

  local name = id
  if not opts.permalink then
    local full = ask("rev-parse", "--symbolic-full-name", rev) or ""
    name = full:match("^refs/heads/(.+)$")
      or full:match("^refs/tags/(.+)$")
      or full:sub(1, 14 + #remote) == "refs/remotes/" .. remote .. "/" and full:sub(15 + #remote)
      or id
  end
  local path = opts.path or ""
  local kind = path == "" and "tree" or ask("cat-file", "-t", id .. ":" .. path)
  if not kind then
    error(("gin: %s is not in %s"):format(path, rev), 0)
  end
  return M.object(service, base, kind == "blob" and "blob" or "tree", name, opts)
end

return M
