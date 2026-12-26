# :GinLog, :GinShow and :GinReflog

`:GinLog [++option...] [{args}]` opens a buffer showing what `git log {args}`
prints, `:GinShow` what `git show {args}` prints, and `:GinReflog` what
`git reflog show {args}` prints. How the buffer is read, named and refreshed is
told in `gin-buffer.md`.

## The format

The text is what git prints, in the format the arguments or `format.pretty`
name, with the colors git gives it, and with the graph when `--graph` is among
the arguments. A format of the user's own leads to its commits as well as one
git has built in.

Where neither names a format, or with `--graph --oneline`, vim-gin draws the
graph itself, so that each commit takes one line, and what `--oneline` prints
follows:

```
○─╮ 24cce09 (main) Merge branch 'topic'
│ ● 5422e25 fix the parser
● │ 3a9f187 update the help
●─╯ 366ff6f add the parser
```

- A commit whose first parent another line to its left leads to already joins
  that line rather than drawing one of its own.
- A merge is drawn hollow. Lines that meet do so on the line of the commit they
  lead to; one crossing others is drawn behind them.
- A parent that is not shown, as the arguments leave it out, gets no line.
- A commit nothing follows has no other drawn right below it.
- With `--left-right`, `--cherry-mark` or `--boundary` the mark of git stands in
  place of the commit.
- `--no-graph` leaves the graph out, and so does what git draws none with, such
  as `--reverse`.
- With `--source`, `--notes`, `--show-signature`, `--no-abbrev-commit`, `-z` or
  `--line-prefix`, which change what git prints, the graph is the one git draws.
- With the glyphs of the `ascii` preset, or with an empty `graph_commit` or
  `graph_merge`, the graph is the one git draws.

`--pretty=medium` is the format of `git log`. Lines do not wrap.

Two things differ with a format of the user's own. It shows no signature but by
`%G?` and its kin, as git prints one where nothing tells whose it is. And with
`--graph`, one that measures columns or wraps (`%<`, `%>`, `%w`) and ends with a
body prints no empty line for a commit without one.

## What a line stands for

Every line of a commit stands for it, those of its diff included. The lines of
the commit under the cursor are highlighted, `]]` and `[[` move from commit to
commit, and in `:GinShow` from file to file too. The statusline tells the
subject and the abbreviated ID of the commit; the detail panel tells its
message, its author and date, its branches and tags, and its files.

## What can be done

| Key | Action |
| --- | --- |
| `<CR>` | show the commit; in `:GinShow`, open the file as the commit has it, at that line |
| `<S-CR>` | show the diff of the commit; in `:GinReflog`, the log up to it |
| `gd` | show the diff of the commit, or from the one selected last to it |
| `gp`, `gc` | in `:GinShow`, show the parent or the child, at the same line of the file |
| `gf` | in `:GinShow`, open the file of the worktree |
| `x`, `X` | select the commit or leave it out; clear the selection |
| `cc` | commit what is staged |
| `i` | switch to the branch at the commit, or to the commit itself without one |
| `o` | make a branch there and switch to it |
| `gB` | move a branch there |
| `p` | make the selected commits, or else the one here, again on HEAD |
| `J`, `cw`, `dd`, `gS` | join, reword, drop or split the commit (`gin-rewrite.md`) |
| `yy` | yank the ID |

The other actions are chosen by name with `a`: `revert`, `reset`,
`reset:soft`, `reset:hard`, `tag:new`, `switch:detach` and more. `?` lists them.

The selection belongs to the worktree: a commit selected in one view is
selected in all of them, and can be the other side of an action in any.

A merge is compared with its first parent by `gd` and by the panel.

`reset:hard` asks first, as git cannot give back what was not committed. The
others ask nothing: `:GinReflog` leads back.
