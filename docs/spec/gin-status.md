# :GinStatus

`:GinStatus [++option...] [{args}]` opens a buffer showing what
`git status --short --branch {args}` prints. How the buffer is read, named and
refreshed is told in `gin-buffer.md`.

## What a line tells

Before each file stands a box telling how much of its change the next commit
takes: all, some or none of it. The box is no part of the text, so searching
and yanking pass it by. The statusline sums the boxes up.

The detail panel tells how many lines of the file under the cursor are staged
and how many are not, and shows both changes.

## What can be done

| Key | Action |
| --- | --- |
| `<CR>` | show the diff of what is not staged, or of what is when all of it is |
| `<S-CR>`, `gf` | open the file |
| `x` | leave a file wholly staged out, or stage all of another |
| `gS` | choose in three panes what of the file to stage (`gin-patch.md`) |
| `cc` | commit what is staged, its message edited here (`prompts.md`) |
| `J` | join what is staged to the last commit, its message kept |
| `dd` | discard every change of the file, staged or not, and delete a new file |
| `yy` | yank the path |

`x`, `d` and `y` act on every line selected in visual mode. More actions, such
as unstaging without a look at the box or stashing, are chosen by name with `a`; `?` lists
them with their keys. `<CR>` never changes the repository.

git keeps nothing of what `dd` discards, so it always asks first. `J` asks
only when the last commit is in a remote-tracking branch already.

## Staying current

The status is read again when it is come back to and when the editor gets the
focus, so what other programs did to the files or the index shows without
asking.
