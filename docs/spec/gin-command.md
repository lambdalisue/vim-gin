# :Gin

`:Gin [++option...] [{args}]` runs git with `{args}` and shows what git
printed.

## What reaches git

`{args}` reach git as given. vim-gin adds nothing to them except settings that
keep the output plain (no color, no pager), and a flag in `{args}` such as
`--color=always` overrides those.

Arguments are split the way a POSIX shell splits them, so a command copied
from a terminal means the same in `:Gin`:

- White space separates arguments.
- Inside single quotes everything is taken literally.
- Inside double quotes everything is taken literally, except that a
  backslash escapes `"` and `\`.
- Outside quotes a backslash escapes the next character.

A bare `%`, written without quotes or a backslash, stands for the file of
the current buffer, relative to its worktree root. The same holds for the
arguments of `:GinBuffer`.

An unterminated quote is reported as an error and git does not run. `|` is
not a command separator for `:Gin`, so a format such as `%h|%s` reaches git
intact. Unlike a shell, `:Gin` expands no variables, globs or `~`.

The options that start with `++` and come before `{args}` belong to vim-gin.
An unknown option is reported as an error and git does not run. A `++`
argument after the first git argument is passed to git like any other.

`++wait`
: Return only after git has finished, so that commands can be sequenced. A
  git that asks for an editor cannot finish before the user has answered, so
  `:Gin` returns once the first file to edit is open.

`++worktree={dir}`
: Run git in the worktree that holds `{dir}`.

`:Gin` completes these options, and no arguments of git.

## Where it runs

git runs in the worktree of the current buffer, falling back to the
worktree of the current directory. A `:GinBuffer` buffer counts as being in
the worktree it shows. Outside any worktree it runs in the current
directory, so commands that need no repository, such as `git init`, work too.

## What it asks

A git that needs text from the user in the middle, such as the message of a
commit, asks for it in the running editor; see `prompts.md`.

## What it shows

Everything git printed is echoed and kept in the message history, in the
error highlight when git fails.

## When it finishes

`:Gin` returns at once and git runs in the background, unless `++wait` is
given.

After git finishes, successfully or not, the `User GinCommandPost` autocmd
fires.
