local M = {}

---The public API, as `require("gin")` offers it.
---@class gin.Api
---Run git with `argv` and return what it printed, without echoing anything or
---firing events: for reading git's output. git runs in the worktree of
---`opts.cwd`, or else of the current buffer or directory. With `on_exit` it
---returns at once and calls `on_exit` with the result; without, it blocks
---until git finishes and returns the result.
---@field git (fun(argv: string[], opts?: gin.GitOptions): gin.RunResult)|fun(argv: string[], opts: gin.GitOptions?, on_exit: fun(result: gin.RunResult))
---The Lua counterpart of `:Gin`: run git with `argv`, echo what it printed,
---then fire `User GinCommandPost`. Use it for commands that change the
---repository, so that everything showing it refreshes.
---@field command fun(argv: string[], opts?: gin.CommandOptions, on_exit?: fun(result: gin.RunResult, aborted: boolean))
---Return the root of the git worktree that holds `path`, or of the current
---buffer or directory when `path` is nil; nil outside any worktree.
---@field root fun(path?: string): string?
---The Lua counterpart of `:GinBuffer`: open a buffer showing what git prints
---for `argv`, refreshed whenever `User GinCommandPost` fires, and return its
---number.
---@field buffer fun(argv: string[], opts?: gin.BufferOptions): integer
---Open the view `name` for the git arguments `argv`, and return its buffer
---number.
---@field view fun(name: string, argv: string[], opts?: gin.ViewOptions): integer
---A statusline component of the current buffer's worktree ("branch",
---"upstream", "traffic", "state", "worktree", "root"): what the last
---background refresh found, "" until then. It never runs git itself.
---@field component fun(name: string): string

---Build the public API on the host `get_host` returns. The host is asked for
---on each call, so building the API needs no editor.
---@param get_host fun(): gin.Host
---@return gin.Api
function M.new(get_host)
  local api = {}

  function api.git(argv, opts, on_exit)
    return require("gin.git").run(get_host(), argv, opts or {}, on_exit)
  end

  function api.command(argv, opts, on_exit)
    require("gin.command.bare").run(get_host(), argv, opts or {}, on_exit)
  end

  function api.root(path)
    return require("gin.git").root(get_host(), path)
  end

  function api.buffer(argv, opts)
    return require("gin.command.buffer").open(api, get_host(), argv, opts or {})
  end

  function api.view(name, argv, opts)
    return require("gin.view").open(api, get_host(), name, argv, opts or {})
  end

  function api.component(name)
    return require("gin.component").get(api, get_host(), name)
  end

  return api --[[@as gin.Api]]
end

return M
