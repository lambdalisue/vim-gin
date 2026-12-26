# Making commits anew

The views of commits, `:GinLog` first of all, change the commits of the current
branch:

| Key | Action |
| --- | --- |
| `J` | `fixup`: join the commit to the selected one, or to its parent without one; the message of the other is kept |
| `cw` | `reword`: edit the message |
| `dd` | `drop`: take the commit out |
| `gS` | `split`: take the commit apart, to commit it in several |

Chosen by name with `a`: `squash`, which is `fixup` with both messages to edit,
and `fixup:staged`, which puts what is staged into the commit.

`J` and `d` act on every line selected in visual mode; without a selected
commit, `J` joins them all to the one made first.

## What is safe

- Only commits in the history of HEAD can be changed; any other is refused
  before anything happens.
- What is not committed yet stays as it is. Where it conflicts with the
  rewritten commits it is left in the stash, and vim-gin says so.
- Nothing is asked unless a commit to be changed is in a remote-tracking branch
  already. `:GinReflog` leads back from the rest.
- Giving up a message git asks for on the way takes everything back.
- Merges after the commit are made again. A merge itself can be reworded, and
  nothing else.

A rewrite that meets a conflict stops as any rebase does, and the status tells
how to go on (`gin-status.md`).

## Splitting

`gS` stops at the commit with its changes back in the worktree and opens the
status. Stage and commit them in as many parts as wanted; the message of the
commit being split stands in a comment of each message to write. `continue` in
the status then makes the commits after it again, and `abort` takes the split
back.

## Bringing branches together

In the views of commits, branches and tags, `merge`, `merge:no-ff`,
`merge:ff-only` and `merge:squash` bring what the line names into the current
branch; `rebase` puts the commits of the current branch on top of it, and
`rebase:interactive` opens the list of steps to edit first.
