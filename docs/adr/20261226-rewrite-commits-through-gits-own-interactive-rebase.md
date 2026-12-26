# Rewrite commits through git's own interactive rebase

Status: Accepted

## Context

Joining, rewording, dropping or splitting a commit makes every commit after it
anew. Users want each of these as one action on a line of the log, while a
rewrite can stop at a conflict anywhere on the way.

## Decision

Each action that rewrites commits is one interactive rebase of git, whose list
of steps vim-gin writes in place of the user. vim-gin makes no commit of the
rewritten history itself.

## Alternatives considered

- Make the commits with git's plumbing and move the branch at the end. A
  conflict would leave a state only vim-gin knows how to go on from, and
  hooks, signing and the reflog would have to be done again by hand.
- Open the list of steps for the user every time. It is what the user came to
  avoid, for a change of one line.

## Consequences

- A rewrite that stops is an ordinary rebase, which any git client can go on
  with or give up.
- Two changes to the history are two rebases, one after the other.
