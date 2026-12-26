# :GinBrowse

`:[range]GinBrowse [++option...] [{flags}] [{commit}] [{path}]` opens the page
of the hosting service for a file, a directory, a commit or the repository in
the browser of the system.

Without a path, it is about the file of the current buffer, or the current
directory when the buffer shows none. Without a commit, it is about HEAD. A
range points at those lines.

GitHub, GitLab and Bitbucket are known. `g:gin_browse_aliases` tells which of
them runs at another host, as `{'git.example.com': 'github.com'}`.

## Options and flags

`++repository`
: The top directory rather than a file.

`++worktree={dir}`
: The repository of `{dir}` rather than that of the current buffer.

`++yank[={register}]`
: Yank the address as well.

`--home`
: The page of the repository.

`--commit`
: The page of the commit.

`--pr`
: The page of the pull request that brought the commit, as told by the
  message of the commit that merged it.

`--permalink`
: Name the commit, so that the page goes on showing the same.

`--remote={name}`
: The remote to go to. By default one that has the commit, `origin` before
  any other.

`-n`, `--no-browser`
: Tell the address without opening it.

## Without --permalink

The page names the branch or the tag. A commit that neither names, a detached
HEAD among them, is named by its ID.

## From a view

The views of commits, branches and tags have the actions `browse`,
`browse:pr` and `yank:url`.
