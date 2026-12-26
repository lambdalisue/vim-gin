# Concept

This document describes what vim-gin is for and the ideas every design
decision of its Lua implementation rests on. It is rewritten in place as the
concept evolves; decisions built on it are recorded as ADRs.

## What it is

vim-gin is a plugin, written in Lua, for working with a
[Git](https://git-scm.com/) repository without leaving the editor. It runs on
Neovim and on Vim built with `+lua`.

It is the Git counterpart of
[vim-jin](https://github.com/lambdalisue/vim-jin), which does the same for
Jujutsu. The two share the way a buffer looks and answers to keys, and differ
where Git and Jujutsu do. vim-gin does not put a new model on top of Git. It
runs Git, shows what Git prints in buffers, and lets the user act on those
buffers and reload them.

It replaces an implementation written in TypeScript on
[denops](https://github.com/vim-denops/denops.vim), which it does not stay
compatible with.

## Who it is for

- People who already drive Git from the command line and want the same
  commands inside their editor, not a second UI to learn.
- People who use vim-jin in their Jujutsu repositories and expect the same
  hands to work in their Git ones.

## Principles

### Git's output is the interface

- `:Gin {args}` passes `{args}` to Git unchanged and echoes the result.
  `:GinBuffer {args}` does the same but shows the result in a buffer.
- Dedicated commands accept Git's own flags and forward them to Git. vim-gin
  keeps no list of the flags it supports.
- Colors come from Git itself, converted to highlights. vim-gin does not
  re-highlight Git's output with its own syntax.
- vim-gin reads back only what an action needs, such as a commit or a path,
  in a way that still works with the user's own formats. It never forces a
  fixed format on what the user sees.

### The index is the center

- What goes into the next commit is what the index holds, so choosing it is
  the everyday work in Git. vim-gin treats the index as the result pane of a
  diff editor that is always open: each file tells how much of its change is
  in, and a part of it is moved in or out as hunks are in Vim's diff mode.
- Git does not hide that an operation stopped halfway. A rebase or a merge
  waiting for the user is shown as such, together with the ways out of it.

### A buffer is a pure function of its name

- Every vim-gin buffer is named `gin://{worktree};{options}#{args}`, and its
  content can be rebuilt from that name alone. `:edit` reloads it, and sessions
  and `:split` work without plugin-side state.
- The one exception is a buffer Git waits on, such as a commit message: it
  stands for a question, and is gone once the question is answered.
- The root of the worktree is recorded in the name. A command run from a
  vim-gin buffer therefore targets the same worktree, wherever the current
  directory is.

### Do it the Vim way

- Buffers are disposable by default. A buffer is writable only when writing
  it means something.
- When an operation edits text, the user does it by editing a buffer and
  writing it. `:w` accepts, and leaving in any other way does not.
- Where Git asks for an editor or a password, the running editor is what
  answers.

### Actions first, mappings second

- Every operation on a vim-gin buffer is an action,
  `<Plug>(gin-action-{name})`. `a` picks one with completion, `.` repeats the
  last one picked, and `?` lists what the current buffer offers.
- An action is written once and reused across buffers.
- Default mappings are few and can be disabled. The action name, not the key,
  is the stable interface.

### Stay current without being asked

- `:Gin` runs asynchronously; `++wait` makes it synchronous for sequencing.
- After a command, a debounced `User GinCommandPost` fires, and open vim-gin
  buffers reload themselves.
- Background queries stay out of the user's way. They take no lock another Git
  could be waiting for, and never ask anything.

### Both editors, one core

- The core does not call editor APIs directly. It talks to the editor through
  a thin host layer, with one implementation for Neovim and one for Vim.
- The core is written for Lua 5.1 so that it runs on LuaJIT, and it stays
  within what newer Lua versions also accept, because Vim is usually built
  against them.
- The core is tested on plain Lua without an editor. Each host layer is
  tested inside its own editor.

## What it does not do

- It does not undo. Git has no operation that takes back whatever was done
  last, so vim-gin offers none, and asks first where something would be lost
  for good.
- It does not lend the running editor to a Git started in a terminal. A
  plugin such as [vim-guise](https://github.com/lambdalisue/vim-guise) does.
- It does not support Vim without `+lua`, and does not support Windows, whose
  Git cannot be answered the way vim-gin answers it.
