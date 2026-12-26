# Build every feature on the public Lua API

Status: Accepted

## Context

Every feature of vim-gin runs Git, and so do plugins written by others that
work with Git repositories. Each needs the same things: find the worktree, run
Git without a pager, and let everything showing the repository know when it
changed. The denops implementation offered only its Ex commands, so other
plugins had to build a command line and parse what it echoed.

## Decision

vim-gin's own features run Git only through the public Lua API,
`require("gin")`, the same API offered to other plugins. It tells apart
reading, which has no side effects, from commanding, which refreshes whatever
shows the repository.

## Alternatives considered

- Let features call the internal modules and expose a separate API for
  others. The two would drift apart, and the public one would be the less
  exercised.
- Expose only the Ex commands. Everything else would have to quote its
  arguments and parse messages.

## Consequences

- What other plugins rely on is what vim-gin itself relies on.
- Changing the public API is a breaking change for vim-gin's own features
  first, which keeps it small and deliberate.
