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
commit, `J` joins them all to the one of them made first.

## What is safe

- Only commits in the history of HEAD can be changed; any other is refused
  before anything happens.
- What is not committed yet stays as it is, and what is staged stays staged.
  Where it conflicts with the rewritten commits it is left in the stash, and
  vim-gin says so. This holds for a rewrite that
  stopped as well, once `continue`, `skip` or `abort` in the status ends it, also
  after the editor was started anew or died. When the rebase is ended elsewhere,
  the next status or rewrite leaves what was staged in the stash, unless the
  worktree has it, and says so.
- `fixup:staged` commits what is staged before it joins it. Where that commit is
  still the last one after the rebase was aborted elsewhere, the status tells
  how to take it back, and changes nothing itself.
- Nothing starts while git is in the middle of something else.
- Nothing is asked unless a commit to be changed is in a remote-tracking branch
  already. `:GinReflog` leads back from the rest.
- Giving up a message git asks for on the way, or leaving it empty, takes
  everything back. When tracked files changed while the message was open, the
  rebase waits instead, so that they are not lost.
- Merges after the commit are made again. Where one held changes made by hand,
  which git does not make again, vim-gin says so. A merge itself can be
  reworded, and nothing else.

A rewrite that meets a conflict stops as any rebase does, and the status tells
how to go on (`gin-status.md`).

## Splitting

`gS` stops at the commit with its changes back in the worktree and opens the
status. Stage and commit them in as many parts as wanted; the message of the
commit being split stands in a comment of each message to write. `continue` in
the status then makes the commits after it again, and `abort` takes the split
back.

## Commits made again or taken back

`cherry-pick` and `cherry-pick:no-commit` take the selected commits, or those
of the lines without any, in the order they were made; `revert` takes those of
the lines the other way round. Several are one operation of git, so that after
a conflict `continue` in the status goes on with the rest. Merges cannot be
reverted together with other commits.

## Bringing branches together

In the views of commits, branches and tags, `merge`, `merge:no-ff`,
`merge:ff-only` and `merge:squash` bring what the line names into the current
branch; `rebase` puts the commits of the current branch on top of it, and
`rebase:interactive` opens the list of steps to edit first.
