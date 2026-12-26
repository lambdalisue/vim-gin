# :GinBuffer

`:GinBuffer[!] [++option...] [{args}]` opens a buffer showing what
`git {args}` prints.

## What it shows

The buffer holds git's output in git's own colors, shown as highlights; the
escape codes themselves never reach the text. When git fails, what it
reported on stderr is shown in the buffer as well.

git runs in the background: the buffer opens at once and fills when git
finishes, and the editor stays usable meanwhile. When a buffer is read again
before an earlier read finished, only the latest read is shown. A buffer
that was left and is read again on coming back to it, as with `CTRL-O`, puts
the cursor back where it was.

The buffer is read-only and not tied to a file, from the moment it opens,
so that plugins working on files, such as language clients, leave it alone.
Its filetype is `gin-buffer` unless `++filetype` says otherwise.

`b:gin_title` holds a short title for a statusline or a tabline of the user's
own, as the buffer name holds the worktree and is long: the git command shown,
such as `git log -p`, with full commit IDs cut short.

git is run as for reading: it takes no lock that would get in the way of a
git command the user runs at the same time.

## What reaches git

`{args}` are split and handed to git exactly as `:Gin` does
(see `gin-command.md`), and git runs in the same worktree `:Gin` would use.
Completion offers the `++` options of `:GinBuffer`.

`++opener={opener}`
: Open the buffer with `{opener}` (`split`, `vsplit`, `tabedit`, ...)
  instead of `:edit`. Modifiers such as `:botright` or `:tab` given to
  `:GinBuffer` apply as well.

`++monochrome`
: Ask git for plain output, without colors.

`++filetype={filetype}`
: Set the buffer's filetype.

`++enc={encoding}`, `++encoding={encoding}`
: Read each line that is not in UTF-8 as `{encoding}`, such as `sjis`. An
  encoding that is no superset of ASCII, such as `iso-2022-jp` or `utf-16`, is
  refused.

`++ff={fileformat}`, `++fileformat={fileformat}`
: End lines where `{fileformat}` (`unix`, `dos` or `mac`) ends them.

`++worktree={dir}`
: Show the worktree that holds `{dir}`.

`++processor={command}`
: Show what `{command}` prints when it is given git's output, such as
  `++processor=delta`. The command is split into arguments the way `:Gin`
  splits its own, and no shell runs it.

## Staying current

The buffer's name records the worktree, the options and `{args}`, so the
buffer can always be rebuilt from its name: `:edit` reads git again, and a
session or another window showing the buffer finds the same content.

Every loaded `:GinBuffer` buffer reads git again when `User GinCommandPost`
fires, that is after any `:Gin` or `gin.command()`. Windows showing it keep
their cursor.

Opening a buffer that is already open switches to it as it is; with `!` it
reads git again first.
