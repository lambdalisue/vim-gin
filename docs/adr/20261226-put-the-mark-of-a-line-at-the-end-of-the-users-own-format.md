# Put the mark of a line at the end of the user's own format

Status: Accepted

## Context

To act on a line of a log, vim-gin has to know which commit the line shows,
whatever format the user chose. vim-jin puts an invisible mark at the start of
each entry of the user's template and takes it out before showing the text.

Git's formats lay out text by the column it is in: `%<|(20)` pads up to a
column and `%w(20)` wraps at a width. A mark at the start is counted as text
there, and both came out broken.

## Decision

vim-gin adds the mark of an entry at the end of the user's own format, where
nothing is laid out after it, and takes it out before showing the text. Where
an entry starts is marked at its start, by an escape sequence that has the form
of a color, which Git leaves out when it measures text. A format the user cannot add to, one of those built into Git, gets no mark, and
its entries are told by the line Git heads each with.

## Alternatives considered

- The mark at the start, as in vim-jin. It breaks the layout of any format
  that aligns or wraps.
- Running Git twice, once as the user wants it and once for the commits, and
  pairing the two by line. A format may take any number of lines an entry, so
  there is nothing to pair by.
- A format of vim-gin's own. The user would lose theirs, which is what the
  view is there to show.

## Consequences

- Columns, truncation and wrapping come out as they do in a terminal.
- An entry is known only once its end has been read, so the lines from its
  start to the mark belong to it. So do those after the mark up to the start of
  the next, which hold its diff.
- The built-in formats need a way of their own to be read.
