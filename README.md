# vim-gin

[![CI](https://github.com/lambdalisue/vim-gin/actions/workflows/ci.yml/badge.svg)](https://github.com/lambdalisue/vim-gin/actions/workflows/ci.yml)
[![vim help](https://img.shields.io/badge/vim-%3Ah%20gin-orange.svg)](doc/gin.txt)
[![MIT License](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

Work with Git repositories from Neovim and Vim.

vim-gin runs git, shows what git prints in buffers, and lets you act on the
lines of those buffers. It is written in Lua and needs nothing but Git.

```vim
:Gin commit
:GinStatus
:GinLog --all
```

**Coming from the version on denops?** Deno and denops.vim are not needed any
more, and some keys mean something else now, `dd` and `<CR>` in the status
among them. Read [`:help gin-migration`](doc/gin.txt) before you update.

## Install

Install it with any plugin manager, such as
[vim-plug](https://github.com/junegunn/vim-plug):

```vim
Plug 'lambdalisue/vim-gin'
```

It needs Git, and either Neovim 0.10 or later, or Vim 9.0.0067 or later built
with `+lua`. Windows is not supported.

The views draw with [Nerd Font](https://www.nerdfonts.com/) icons by default.
Without such a font, choose plain symbols:

```vim
let g:gin_glyph_preset = 'unicode'  " or 'ascii'
```

## Usage

`:Gin {args}` runs `git {args}` in the worktree of the current buffer and
echoes what git printed. When git wants a message, a list of commits to rebase
or a password, the running editor asks for it: `:w` accepts, `:q` gives up.
`:GinBuffer {args}` shows what git prints in a buffer instead.

The other commands open views, whose lines lead somewhere:

| Command | Shows |
| --- | --- |
| `:GinStatus` | the status, each file with a box telling how much of it is staged |
| `:GinDiff` | a diff |
| `:GinLog`, `:GinShow`, `:GinReflog` | the history, the log as a graph of one line for each commit or in your own format |
| `:GinBlame` | a file with who wrote each line |
| `:GinBranch`, `:GinTag`, `:GinStash`, `:GinWorktree` | the branches, tags, stashes and worktrees |
| `:GinEdit` | a file as it is staged, to edit, or as it is in a commit |
| `:GinPatch` | a file in three panes, to stage it by hunk or by line |
| `:GinChaperon` | a file in conflict in three panes, to resolve it |

`:GinBrowse` opens the page of the hosting service for a file or a commit, and
`:GinCd`, `:GinLcd` and `:GinTcd` go to the root of the worktree.

All of them hand their arguments to git as they are. Views read git again after
every command, and when another terminal or an agent changed the repository.

### Keys

A key keeps the meaning it has in Vim, or it is a key that edits text, which a
view has no use for, given what git has closest to it:

| Key | Does |
| --- | --- |
| `<CR>` | what a line is there for: show the diff, the commit, the log |
| `<S-CR>` | what it is there for next most often |
| `gf` / `gd` / `gp` / `gc` | go to the file / the diff / the parent / the child |
| `x` | stage a file or take it back; select a commit |
| `gS` | stage a file in part, resolve its conflicts; split a commit |
| `cc` / `cw` | commit / reword a commit, rename a branch |
| `J` | amend the last commit; join a commit to the selected one or its parent |
| `dd` | discard the changes of a file, drop a commit, delete a branch, ... |
| `i` / `o` | switch to a branch / make one |
| `p` | cherry-pick, apply a stash |
| `yy` | yank the path, the commit ID, the name |
| `K` | show or hide the detail panel |
| `]]` / `[[` | go to the next / previous commit or file |
| `a`, `.`, `?` | choose an action by name (merge, rebase, push and every other), repeat it, list them all |

vim-gin asks before it loses what git cannot give back, and before it rewrites
what is on a remote already. Your own mappings of `<Plug>(gin-action-{name})`
win over these.

### Statusline

```vim
set statusline+=%{gin#component#get('branch')}\ %{gin#component#get('traffic')}
autocmd User GinComponentPost redrawstatus
```

### Lua

```lua
local gin = require("gin")

-- What :Gin does: run, ask, echo, then fire User GinCommandPost.
gin.command({ "commit", "--amend" })

-- Read git's output without side effects.
local result = gin.git({ "rev-parse", "HEAD" })
print(result.stdout)

-- What :GinLog does.
gin.view("log", { "--all" }, { opener = "vsplit" })
```

`:help gin` tells all of it.

## Related projects

- [vim-jin](https://github.com/lambdalisue/vim-jin): the same for Jujutsu
- [vim-guise](https://github.com/lambdalisue/vim-guise): opens the editor a
  command in `:terminal` asks for in the running one
- [vim-fugitive](https://github.com/tpope/vim-fugitive): the plugin that led to
  all of these

## Development

Enter the development shell with `nix develop` (or copy `.envrc.sample` to
`.envrc` and `direnv allow`), then:

```sh
just fmt   # format every source
just ci    # everything CI runs: format check, lint, type check, tests
```

The design lives in [docs/concept.md](docs/concept.md), the decisions behind it
in [docs/adr/](docs/adr/), and the behaviour it promises in
[docs/spec/](docs/spec/).

## License

MIT. See [LICENSE](LICENSE).
