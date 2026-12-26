# Draw the graph of the default log in vim-gin

Status: Accepted

## Context

A log opened without a format has to tell the history at a glance: its commits,
and how its branches part and meet. Git draws a graph, in ASCII, and puts lines
of the graph alone between the commits wherever the branches change, so a
history with many merges shows about half as many commits as there are lines.

## Decision

vim-gin draws the graph of the log itself where the user names no format of
their own, from the parents Git tells, with each commit on one line.

## Alternatives considered

- The graph of Git, with its characters replaced by better ones. The lines
  between the commits stay.
- Drawing the graph of every format. One of the user's own may be laid out by
  the columns of Git's graph, and may take any number of lines a commit.

## Consequences

- The default log is not the text of `git log --graph --oneline`, though it
  tells the same.
- What Git changes in the drawing of its graph does not show here.
