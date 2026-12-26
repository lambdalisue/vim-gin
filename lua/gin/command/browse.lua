-- :GinBrowse and the actions that open a page of the hosting service.

local args = require("gin.args")
local browse = require("gin.browse")

local M = {}

M.OPTIONS = { repository = "flag", worktree = "value", yank = "value" }

local FLAGS = {
  ["--commit"] = "commit",
  ["--home"] = "home",
  ["--permalink"] = "permalink",
  ["--pr"] = "pr",
  ["--no-browser"] = "quiet",
  ["-n"] = "quiet",
}

---@param gin gin.Api
---@param host gin.Host
---@param root string
---@param opts gin.PageOptions
---@return string
function M.url(gin, host, root, opts)
  return browse.url(gin, root, opts, host.setting_dict("browse_aliases") or {})
end

---Open `url` in the browser of the system.
---@param host gin.Host
---@param url string
function M.visit(host, url)
  local command = host.browser()
  if not command then
    error("gin: no command opens a browser here; the page is " .. url, 0)
  end
  command[#command + 1] = url
  host.run(command, { cwd = host.cwd() }, function(result)
    if result.code ~= 0 then
      host.echo(("gin: %s\n%s"):format(url, (result.stderr:gsub("\n+$", ""))), "ErrorMsg")
    end
  end)
end

---Run :GinBrowse with `words`, on the lines `first`..`last` when a range was
---given.
---@param gin gin.Api
---@param host gin.Host
---@param words string[]
---@param first? integer
---@param last? integer
function M.run(gin, host, words, first, last)
  local options, rest = args.parse(words)
  local yank = options.yank
  args.validate(options, M.OPTIONS)
  local opts, names, quiet = {}, {}, false
  for _, word in ipairs(rest) do
    local remote = word:match("^%-%-remote=(.+)$")
    if remote then
      opts.remote = remote
    elseif FLAGS[word] == "quiet" then
      quiet = true
    elseif FLAGS[word] then
      opts[FLAGS[word]] = true
    elseif word:sub(1, 1) == "-" and word ~= "--" then
      error("gin: unknown flag: " .. word, 0)
    else
      names[#names + 1] = word
    end
  end
  local place = require("gin.command.path")
  local dir = options.worktree
  local root, path, rev = place.arguments(gin, host, names, type(dir) == "string" and dir or nil)
  opts.rev = rev
  if options.repository then
    path = ""
  else
    path = path or place.current(host, root)
    opts.first, opts.last = first, last
  end
  opts.path = path
  local url = M.url(gin, host, root, opts)
  if yank then
    host.yank(url, type(yank) == "string" and yank or nil)
  end
  if quiet then
    host.echo(url)
  else
    M.visit(host, url)
  end
end

---Add the actions that open the page of what `of` finds for the line, and
---the one that yanks its address.
---@param actions table<string, gin.Action>
---@param of fun(ctx: gin.ActionContext): gin.PageOptions
function M.add(actions, of)
  ---@param ctx gin.ActionContext
  ---@param pr? boolean
  local function url(ctx, pr)
    local opts = of(ctx)
    if pr then
      opts.commit, opts.pr = nil, true
    end
    return M.url(ctx.gin, ctx.host, ctx.meta.parsed.root, opts)
  end
  actions.browse = {
    desc = "open its page of the hosting service in a browser",
    fn = function(ctx)
      M.visit(ctx.host, url(ctx))
    end,
  }
  actions["browse:pr"] = {
    desc = "open the pull request it came with in a browser",
    fn = function(ctx)
      M.visit(ctx.host, url(ctx, true))
    end,
  }
  actions["yank:url"] = {
    desc = "yank the address of its page of the hosting service",
    fn = function(ctx)
      ctx.host.yank(url(ctx))
    end,
  }
end

return M
