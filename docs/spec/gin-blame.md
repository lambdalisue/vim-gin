# :GinBlame

`:GinBlame [++option...] [{args}] [{commit}] [[--] {path}]` opens a buffer
showing the file `{path}`, by default the one of the current buffer, as it is
in `{commit}`, or in the worktree without one. `{args}` are options of
`git blame`.

The buffer holds the file itself, but for a byte order mark, highlighted as the
file is. Who wrote a line shows before it as virtual text, so searching and
yanking find the file alone. Asked for from the file, it opens at the line of
the cursor.

How long ago, by whom and what for a line was written is told once for each run
of lines of one commit, on the first of them, and a border beside the lines
shows how far the run goes. A `^` marks a line of a commit git looked no
further back than, as with `v1..` or in a shallow clone: it may be older.

An option of `git blame` that chooses what it prints before a line, such as
`--date` or `-s`, or a setting that does, such as `blame.date`, shows on every
line what git prints there instead.

`]]` and `[[` move between runs of lines of one commit. A line not committed yet
stands for no commit.

| Key | Action |
| --- | --- |
| `<CR>` | show the commit that wrote the line |
| `<S-CR>`, `gp` | blame the whole file as it was before that commit, at the line the line came from |
| `gf` | open the file of the worktree |

The other keys are those of `:GinLog` (`gin-log.md`). `log:file`, chosen by name
with `a`, shows the log of the commits that changed the file.
