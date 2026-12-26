# :GinDiff

`:GinDiff [++option...] [{args}]` opens a buffer showing what
`git diff {args}` prints, as `gin-buffer.md` tells of any git command.

`<CR>` opens the file a line shows, at that line: what a removed line was in
the old side of the diff, any other in the new one. `jump:old` and `jump:new`
ask for one of them by name. The files of the worktree open themselves, those
of the index open to be edited there (`gin-edit.md`), and those of a commit
open as the commit has them. `gf` opens the file of the worktree whatever the
diff compares.

`++enc={encoding}` reads the lines that are not in UTF-8, and the files opened
from the diff that are not. `:GinLog`, `:GinShow` and `:GinBlame` take it too.

Each file is a fold, left open, and `]]` and `[[` move between files.

This holds however git is set to print the paths of a diff, and git's
`diff.external` is not run. `--word-diff` leaves only the files, not their
lines, to go to, and nothing is promised of what a `++processor` prints.

A diff is read again when it is come back to, as the status is.
