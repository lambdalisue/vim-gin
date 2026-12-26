# Treat the index as a diff editor that is always open

Status: Accepted

## Context

A diff editor shows a change, lets the user choose how much of it to take,
and hands back the result. vim-jin opens one when Jujutsu asks what part of a
change to keep, and closes it once it is answered.

Git keeps that result all the time, in the index. What the next commit takes
is chosen there, file by file and hunk by hunk, while the work goes on.
Status output tells it in two letters a file, which say that something is
staged but not whether all of it is.

## Decision

vim-gin treats the index as the result of a diff editor that never closes.
The status view is the list of its files, each with a box telling whether
all, a part or none of its change goes into the next commit, and marking the
box moves the whole file. A part is chosen in panes with the index as the one
to edit, and writing it writes the index.

## Alternatives considered

- Separate commands to stage and to unstage, each with its own key, as in the
  denops implementation. The user has to know which of the two a file needs
  before asking for it, and a partly staged file needs both.
- Staging hunks from a diff buffer by applying patches. It cannot stage what
  is in neither side, such as half of a line's change, and a patch that no
  longer applies has to be explained to the user.
- Leaving staging to a commit command that takes everything, as Jujutsu does.
  It takes away what Git users have the index for.

## Consequences

- The keys and the marks learned in vim-jin's diff editor work in the status
  view, and the other way around.
- Nothing has to be opened or answered to stage a file.
- The status view has to know how much of each file is staged, not only that
  some of it is.
