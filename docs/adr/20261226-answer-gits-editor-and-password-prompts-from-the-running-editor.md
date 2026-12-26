# Answer Git's editor and password prompts from the running editor

Status: Accepted

## Context

Git asks for text in the middle of a command: a commit message, the list of a
rebase, a password. It runs the editor or the prompt it is configured with and
waits. A Git started by vim-gin has no terminal to run them in, and the user
is already in an editor.

Git makes the draft of a message itself, from the hooks, the template and the
settings of the user, and reads the message back after the editor is done.

## Decision

For the Git commands it runs itself, vim-gin gives Git an editor and a
password prompt of its own: helpers that tell the running editor what is
asked by a line on Git's standard error, and wait for the answer on a named
pipe. Writing the buffer accepts it. Leaving it in any other way, or the editor
exiting, makes Git give up.

## Alternatives considered

- Making the message in vim-gin and handing it over with `git commit -F`. The
  draft, the hooks and the settings that shape it would have to be done again,
  and a rebase asks for more than a message.
- A server in the plugin that the helpers connect to, as in the denops
  implementation. It opens a port for what is only ever asked by a child
  process.
- Remote calls into the editor, such as `$NVIM` or Vim's client-server.
  Neovim and Vim offer different ones, and Vim's needs a build with it.
- Setting the helpers for the whole editor, so that a Git in its terminal
  finds them too. Its standard error is the terminal, which nobody reads for
  vim-gin, and other plugins do this for any program, not Git alone.

## Consequences

- Hooks, templates and every command that edits something work as they do in
  a terminal.
- The host has to deliver Git's standard error while Git runs.
- A command waiting for an answer blocks nothing but itself, so a caller that
  waits for the command must not wait for the answer.
- The helpers need a POSIX shell and named pipes, which leaves Windows out.
