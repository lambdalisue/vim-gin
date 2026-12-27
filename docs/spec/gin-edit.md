# :GinEdit

`:GinEdit[!] [++option...] [{commit}] [{path}]` opens a file as git has
it: as it is staged, or as it is in `{commit}`. Without `{path}` it is the file
of the current buffer. A word alone names a file when there is one of that
name, and a commit otherwise. `{path}` is relative to the root of the worktree,
or else to the current directory.

A file as it is staged can be edited, and `:w` stages what the buffer holds.
The file of the worktree is never touched. A file git does not know yet starts
empty.

What is staged keeps its mode, its line ends and its byte order mark, which the
buffer does not show, and passes through the filters `.gitattributes` names, as
with `git add`.

`++enc={encoding}` reads a file that is not in UTF-8, and `:w` stages it in that
encoding. `++ff={fileformat}` (`unix`, `dos` or `mac`) says where its lines end,
which is found out otherwise. A file is never staged in another form unseen: one
that would not be written back as it was read is not offered for editing, and
`:w` refuses a character the encoding does not have.

`:w` refuses when the file, or its mode, was staged otherwise since it was read, so that
neither change is lost unseen; `:edit!` reads it again. Files in conflict,
binary files and symbolic links are not offered for editing.

A file of a commit is read-only.
