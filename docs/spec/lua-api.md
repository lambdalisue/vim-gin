# Lua API

`require("gin")` is how vim-gin's own features and other plugins work with
git. It runs in Neovim and in Vim built with `+lua`, and loads nothing from
the editor until one of its functions is called.

## Where git runs

Every function runs git in a worktree found the way `:Gin` finds it: from
`opts.cwd` when given, or else from the current buffer and then the current
directory. Outside any worktree git runs in that directory itself. A
relative `opts.cwd` or `path` is taken from the current directory.

## `gin.git(argv, opts?, on_exit?)`

Runs `git` with `argv` and returns what it printed, as
`{ code, stdout, stderr }`. It is for reading: nothing is echoed, no event
fires, git takes no lock it can do without, and it asks the user nothing.
Output is plain text without a pager; `opts.color = true` asks git for ANSI
colors instead.

With `on_exit`, it returns at once and calls `on_exit` with the result on
the main loop. Without, it blocks until git finishes and returns the result.

`opts.env` adds environment variables for git. `opts.stdin` is written to
git's standard input; without it git reads no input. `opts.on_stderr` is
called with each line of git's standard error as soon as git prints it, while
the result still holds all of it.

## `gin.command(argv, opts?, on_exit?)`

Does what `:Gin` does with `argv`: runs git, asks the user what git asks (see
`prompts.md`), echoes what git printed, and then fires
`User GinCommandPost`. Use it for commands that change the repository, so that
everything showing the repository refreshes.

It returns at once unless `opts.wait` is true, which stands for `++wait`.
`opts.env`, `opts.stdin` and `opts.on_stderr` are as for `gin.git()`.
`opts.quiet` echoes nothing unless git fails, for a command whose result shows
elsewhere. `opts.silent` echoes nothing at all, failures included, for a caller
that tells them itself. `opts.edit` is given the path and the text of each
file git wants edited, and returns the text it is to hold, or nil to have the
user edit it. `on_exit`, if given, receives the result after the echo, and
whether the user gave up what git asked for. `argv` is handed to git as is: `++` options exist only on the `:Gin`
command line, and `opts` takes their place here.

## `gin.buffer(argv, opts?)`

Does what `:GinBuffer` does with `argv`, and returns the buffer number. The
`++` options of `:GinBuffer` are fields of `opts` here: `opener`,
`monochrome`, `filetype` and `processor`. `opts.mods` takes modifiers such as
`botright`, `opts.reload = true` stands for the `!`, and `opts.cwd` picks
the worktree as for the other functions.

## `gin.view(name, argv, opts?)`

Opens the view `name`, such as `log`, for the arguments `argv` of its git
command, and returns the buffer number. `opts` is as for `gin.buffer()`.

## `gin.component(name)`

Returns a statusline component, as `components.md` tells.

## `gin.root(path?)`

Returns the root of the worktree holding `path`, or of the current buffer
or directory when `path` is nil. Returns nil outside any worktree.
