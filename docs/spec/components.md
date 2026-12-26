# Statusline components

`gin#component#get({name})`, and `component(name)` of the Lua API, return a
short text about the worktree of the current buffer, for `'statusline'`,
`'tabline'` or `'winbar'`.

| Name | What it tells |
| --- | --- |
| `branch` | the branch checked out; the one being rebased; or the abbreviated commit in parentheses |
| `upstream` | the upstream of the branch |
| `traffic` | how far the branch is ahead of (`↑2`) and behind (`↓1`) its upstream |
| `state` | what git is in the middle of: `REBASE 3/7`, `MERGE`, `CHERRY-PICK`, `REVERT`, `AM 1/2` or `BISECT` |
| `worktree` | the name of the worktree's directory |
| `root` | its path |

A component is empty where there is nothing to tell, outside any worktree, for
an unknown name, and until it was found out for the first time. It never fails.

Reading one never runs git. git is asked in the background, without taking a
lock, when a component is read first, on entering a buffer or the editor, after
`:Gin` or an action, and when what is known is older than half a minute.
`User GinComponentPost` fires when any of them changed. A worktree whose
components nobody reads is never asked about.

`gin#component#branch#ascii()`, `gin#component#branch#unicode()`,
`gin#component#traffic#ascii()`, `gin#component#traffic#unicode()`,
`gin#component#worktree#name()` and `gin#component#worktree#full()` are made of
these.
