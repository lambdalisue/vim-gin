# :GinPatch

`:GinPatch [++option...] [{commit}] [{path}]` opens a file in three panes in a tab page of
their own: as it is in `{commit}`, the last one by default, as it is staged,
and the file itself. The arguments, and `++worktree`, `++enc` and `++ff`,
are read as `:GinEdit` reads them. Nothing opens where
the encoding does not fit one of the three.

The pane in the middle, INDEX, is edited to hold what is to be staged:

| Key | Action |
| --- | --- |
| `dol` | take the hunk from the commit, on the left |
| `dor` | take the hunk from the worktree, on the right |
| `do`, `doa`, `doA` | take both, the left or the right first |

`dp` in a pane on a side puts its hunk into the middle. A single line is
staged by editing the middle, as any text.

`:w` in the middle stages it, as told in `gin-edit.md`, closes the panes and
goes back to the status they were opened from. The panes stay when the file on
the right has edits not written. `:q` leaves what is staged as it was.
