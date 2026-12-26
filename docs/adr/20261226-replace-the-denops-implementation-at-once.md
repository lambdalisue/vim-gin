# Replace the denops implementation at once

Status: Accepted

Supersedes `20261226-run-either-the-lua-or-the-denops-implementation-never-both.md`.

## Context

The Lua implementation does what the one on denops did, and more. The two
differ in their keys and their buffer names, and in where they run: the Lua one
does not run on Windows, nor answer a git started in a terminal.

## Decision

The denops implementation is taken out, and with it the setting that chose
between the two. Its last version stays available under a tag.

## Alternatives considered

- Keep both, with the Lua one as the default. Every report would first have to
  tell which one it is about, and a fix would be due in both.
- Publish the Lua implementation as another plugin. The commands would clash
  in an editor with both, and users of this one would have to hear of it to
  get what replaces it.

## Consequences

- An update changes keys under the user's fingers, so the help tells what
  changed before anything else.
- Users on Windows, and those who want the old behaviour, stay on the tag.
- Deno and denops.vim are not needed any more.
