# Run either the Lua or the denops implementation, never both

Status: Superseded by `20261226-replace-the-denops-implementation-at-once.md`

## Context

The implementation in Lua is written in the tree that holds the one on
denops, which stays until it is replaced. Both define `:Gin`, both read
buffers named `gin://`, whose names they write differently, both react to
`User GinCommandPost`, and both take over Git's editor. An editor finds the
Vim script of both under the same runtime path.

## Decision

One of the two runs in an editor, never both. The denops implementation runs
unless the user sets `g:gin_lua`, and then nothing of it is loaded, not even
the commands the Lua implementation does not have yet.

## Alternatives considered

- Let the Lua implementation take over command by command. A view of one would
  open buffers the other reads, and every pair of commands would have to be
  made to work together only to be thrown away.
- Move one of the two into a directory of its own to be added to the runtime
  path. Every file of the denops implementation would move, and so would every
  fix made to it meanwhile, or the Lua one would move once it is done.
- Name the Lua commands differently until they replace the others. What is
  tried out would not be what is used later.

## Consequences

- An existing setup keeps working without a change.
- Trying the Lua implementation means doing without what it does not have.
- Every entry point of the denops implementation checks the setting.
