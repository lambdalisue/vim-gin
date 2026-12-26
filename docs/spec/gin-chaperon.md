# :GinChaperon

`:GinChaperon [++option...] [{path}]` opens a file in conflict in three panes in a tab page
of their own: what the branch being merged into has, OURS, the file itself, and
what the commit being applied has, THEIRS. Beside the names stands what the
markers call each side: in a rebase, OURS is what is rebased onto. `gS` on a
file in conflict in the status opens it too.

The pane in the middle, OUTPUT, is edited to hold the result:

| Key | Action |
| --- | --- |
| `dol`, `dor` | take the left or the right side |
| `do`, `doa`, `doA` | take both, the left or the right first |
| `dob` | take what both sides started from |

On a conflict each of them replaces all of it, markers included. Elsewhere
they take a hunk, as in `gin-patch.md`, and `dob` does nothing. `dp` in a pane
on a side puts its hunk, or its side of the conflict, into the middle. Where a
side holds a line like a marker, such as the `=======` under a heading, the
sides cannot be told apart, and all of them refuse to take one.

`:w` in the middle writes the file, closes the panes and goes back to the
status they were opened from. It does not mark the conflict resolved: `x` in
the status does. It refuses when the file changed since it was read, or is in
no conflict any more: what was resolved elsewhere is not written over.

`++enc={encoding}` reads and writes the file in that encoding, as told in
`gin-edit.md`, and `++worktree={dir}` names the worktree.

A symbolic link and a binary file are refused, having no text to choose from.

A file one side deleted has an empty pane on that side.
