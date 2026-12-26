# Reach the editor only through a host layer

Status: Accepted

## Context

vim-gin runs on Neovim and on Vim built with `+lua`. The two expose different
Lua APIs, and Vim returns editor values as userdata rather than Lua tables.
Code that calls either API directly runs on that editor only. vim-jin met the
same problem, and its answer has held for every feature it has.

## Decision

The core never touches the `vim` global. It reaches the editor through a host
layer, which has one implementation per editor and is chosen when vim-gin
loads. Values cross the layer as plain Lua tables and strings.

The layer keeps the shape it has in vim-jin, so that a fix made in one of the
two plugins can be carried to the other.

## Alternatives considered

- Write against the subset both editors share. It has no common way to run a
  process asynchronously and returns different value types on each editor.
- A library both plugins depend on. What they really share is not known
  before the Git side exists, and a library made first would settle it by
  guessing.
- Depend on vim-jin at run time. People who only use Git would have to install
  a plugin for Jujutsu.

## Consequences

- The core runs, and is tested, on plain Lua without an editor.
- Every new editor feature the core needs is first added to the host
  interface and implemented for both editors.
- The same code lives in two repositories, and a fix has to be carried over
  by hand.
