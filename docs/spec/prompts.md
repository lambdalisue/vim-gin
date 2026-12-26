# What git asks

A git command run by `:Gin` or `gin.command()` asks the running editor
whenever it needs text from the user. git itself decides when that is, so
hooks, templates and settings work as in a terminal.

This needs a system with named pipes. On Windows, a command that needs an
editor fails instead.

## A file to edit

When git wants a file edited, such as the message of a commit or the list of
an interactive rebase, the file opens in a split at the bottom, with the
filetype it has as a file.

- Writing the buffer, as with `:w` or `:wq`, accepts it: git goes on with what
  was written, and the buffer goes away.
- Closing the buffer without writing it gives it up, as with `:q`, and with
  `:x` or `ZZ` too when nothing was changed, as they write nothing then: git is
  told that the editor failed. What git makes of that is up to git; it commits
  nothing, for one.
- Exiting the editor gives up as well, and so does the editor being killed.
  git is never left waiting. A command whose file was accepted just before is
  given a few seconds to finish.

A command that asks for several files, as a rebase does, opens one after the
other. A buffer git no longer waits for cannot be written.

## The message of a commit that failed

When a commit fails after its message was written, as when a hook refuses it,
the message is not lost: the next commit in that worktree starts from it, as
long as the editor runs. It never takes the place of a message git offers for
another reason, such as that of a commit being amended.

## A user name or a password

When git needs credentials that no credential helper has, vim-gin asks for them
at the command line, without showing what is typed for a password. Entering
nothing gives up. vim-gin keeps neither.

## Out of reach

- A git run in the editor's `:terminal`, or by another plugin, uses the
  editor and the prompt it is configured with.
- A caller of the Lua API that sets `GIT_EDITOR`, `GIT_SEQUENCE_EDITOR` or
  `GIT_ASKPASS` in `opts.env` gets its own.
