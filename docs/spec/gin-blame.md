# :GinBlame

`:GinBlame [++option...] [{args}] [{commit}] [[--] {path}]` opens a buffer
showing the file `{path}`, by default the one of the current buffer, as it is
in `{commit}`, or in the worktree without one. `{args}` are options of
`git blame`.

The buffer holds the file itself, highlighted as the file is. What `git blame`
prints before each line, in the form the options choose, shows before it as
virtual text, so searching and yanking find the file alone. Asked for from the
file, it opens at the line of the cursor.

The lines the commit under the cursor wrote are highlighted, wherever they are;
`]]` and `[[` move between runs of lines of one commit. A line not committed yet
stands for no commit.

| Key | Action |
| --- | --- |
| `<CR>` | show the commit that wrote the line |
| `<S-CR>`, `gp` | blame the whole file as it was before that commit, at the line the line came from |
| `gf` | open the file of the worktree |

The other keys are those of `:GinLog` (`gin-log.md`). `log:file`, chosen by name
with `a`, shows the log of the commits that changed the file.
