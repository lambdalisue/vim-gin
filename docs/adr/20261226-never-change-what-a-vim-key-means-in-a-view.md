# Never change what a Vim key means in a view

Status: Accepted

## Context

A view is a buffer, and the user's fingers treat it as one. A key the user
knows that stops meaning what it means in a view works everywhere but there.
The denops implementation took keys such as `<<`, `>>` and `==` for staging,
which had to be learned for it alone.

vim-jin gives its views keys by one rule, and people use both plugins.

## Decision

A key a view maps keeps what it means in Vim, as `yy` yanks what the line
stands for, or it is a key that edits text, which a read-only buffer has no
use for. Each key that edits text is given the Git operation closest to what
it does to text. An operation no such key comes close to has no key and is
reached by name.

`a`, `.` and `?` are deliberate exceptions: they choose an action by name,
repeat it and list the actions, as they always have in vim-gin.

## Alternatives considered

- Keep the keys of the denops implementation. They follow no rule, so each
  view has to be learned, and they differ from vim-jin's.
- A prefix such as `<LocalLeader>` for every operation. It is a second set of
  keys beside the Vim ones that already come close.

## Consequences

- The same key does the same kind of thing in vim-gin and vim-jin.
- Users of the denops implementation have to relearn some keys.
- `u` is left alone, as Git has nothing it could stand for.
- `?` does not search backward in a view, and `.` repeats an action rather
  than a change.
