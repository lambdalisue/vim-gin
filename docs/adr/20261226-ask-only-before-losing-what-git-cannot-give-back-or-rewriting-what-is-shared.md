# Ask only before losing what Git cannot give back or rewriting what is shared

Status: Accepted

## Context

Jujutsu keeps every operation, so vim-jin asks nothing and lets `u` take back
a mistake. Git has no such record. Its reflog brings back where HEAD and the
branches were, but not a change that was only in the working tree or the
index. Commits that others already have can be rewritten as easily as those
nobody has seen.

A question asked every time is answered without being read, and then protects
nothing.

## Decision

vim-gin asks before an operation in two cases only: when it loses something
Git cannot give back, and when it rewrites commits a remote-tracking branch
already holds. Anything else runs at once. No key claims to undo.

## Alternatives considered

- Ask before everything that changes the repository. The question becomes a
  part of the key, and the one that matters is answered like the rest.
- Never ask, as vim-jin does. A discarded change would be gone with a key that
  sits next to harmless ones.
- Offer `u` on top of the reflog. It would take back some operations and
  silently not others, unlike the `u` the user knows.

## Consequences

- Staging, committing, and rewriting commits not shared yet take one key.
- Every action that changes the repository has to know whether what it takes
  away can be found again.
- Whether a commit is shared is judged by what was last fetched, so a push
  made elsewhere is not known about.
