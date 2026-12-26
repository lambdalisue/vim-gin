# :GinBranch, :GinTag, :GinStash and :GinWorktree

Each opens a buffer showing what a git command prints: `:GinBranch [{args}]`
what `git branch --list {args}` prints, `:GinTag` what `git tag --list {args}`
prints, `:GinStash` what `git stash list {args}` prints, and `:GinWorktree`
what `git worktree list {args}` prints. All take `++option`s first; how the
buffer is read, named and refreshed is told in `gin-buffer.md`.

Like `:GinStatus`, `:GinLog` and `:GinReflog`, they are lists: a line that is
too long does not wrap, and the buffer stays out of the buffer list.

`--list` makes a name among the arguments a pattern: opening a view, or
reading it again, never makes, moves or deletes anything.

## What a line stands for

A line stands for the branch, the tag, the stash or the worktree git tells of
there, in whatever format the arguments or the configuration give, as long as
a format of the user's own prints one line for each. The statusline and the
detail panel tell of its commit; the panel tells as well how a branch stands
against its upstream, what the message of a tag says, and how many files of a
worktree are not committed.

A stash is known by its commit, not by its number: an action finds the stash
of the line even when others were made or dropped since.

## What can be done

| Key | `:GinBranch` | `:GinTag` | `:GinStash` | `:GinWorktree` |
| --- | --- | --- | --- | --- |
| `<CR>` | log | show | show what it holds, new files as well | `:tcd` to it |
| `<S-CR>` | show | log | compare it with the files now | log |
| `i` | switch to it | | | |
| `o` | make a branch there | make a branch there | make a branch of it | add one |
| `cw` | rename | | | |
| `p`, `P` | | | bring it back; and drop it | |
| `dd` | delete | delete | drop | remove |
| `yy` | yank the name | yank the name | yank the name | yank the path |

`<CR>` never changes the repository.

Switching to a remote branch switches to the local one of its name, made to
follow it when there is none.

More actions are chosen by name with `a`, such as `push`, `push:force`,
`pull`, `fetch` and `upstream` for branches, `push` for tags, `apply:index`
for stashes, and `status`, `move`, `lock` and `prune` for worktrees; `?` lists
them.

## What asks first

- deleting a branch that is not merged into its upstream, or into HEAD when it
  has none
- anything that deletes or replaces a branch on a remote, naming the branch git
  would replace, which `push.default` may choose
- dropping a stash
- removing a worktree with files not committed, or with commits on no branch or
  tag; ignored files go unasked, as with `git worktree remove`

Deleting a merged branch or a tag asks nothing, and tells the ID it had.
