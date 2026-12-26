# vim-gin

Work with Git repositories from Neovim and Vim.

Two implementations live in this tree: the one on denops, which users run today,
and the one in Lua that is to replace it. An editor runs one of them, chosen
with `g:gin_lua`
(`docs/adr/20261226-run-either-the-lua-or-the-denops-implementation-never-both.md`).
Everything below is about the Lua one.

## How it is built

- **Test first.** Red → green → refactor. Write the failing test before the code
  that makes it pass.
- **Each layer holds one thing.** Put a fact in the one layer that owns it, and
  nowhere else.

  | Layer             | Holds                                                              |
  | ----------------- | ------------------------------------------------------------------ |
  | `docs/concept.md` | what this is and for whom                                          |
  | `docs/adr/`       | one decision and why it was made                                   |
  | `docs/spec/`      | the behaviour users and other components can rely on               |
  | Tests             | the details that pin the behaviour down: rules, boundaries, tables |
  | Code              | how it is done                                                     |
  | Commits           | why a change was made                                              |
  | Comments          | why it is not done another way                                     |

  Before writing, fixing or reviewing a record, read `docs/adr/README.md`;
  before writing, fixing or reviewing a spec, read `docs/spec/README.md`. Follow
  their writing order.
- **The core talks to no editor.** Code under `lua/gin/`, outside
  `lua/gin/host/`, runs on plain Lua: no `vim` global, nothing that only LuaJIT
  provides. It is written for Lua 5.1 and must also run on newer PUC Lua. It
  reaches the editor through the host layer it is given
  (`docs/adr/20261226-reach-the-editor-only-through-a-host-layer.md`).
- **Features run git through the public API.** A feature calls
  `require("gin").git()` or `.command()`, the API other plugins use, never the
  internal modules behind it
  (`docs/adr/20261226-build-every-feature-on-the-public-lua-api.md`).
- **Dependencies are current.** Before adding or bumping one, look up its latest
  release in the registry. Do not copy a version from memory or from another
  repository.

## Quality gate

Run `just ci` inside the development shell before reporting a change as done. CI
runs the same recipe.

Nix only sees files Git knows of, and jj tells Git of a new file only once its
change has a child. In a checkout with new files, run `jj new` before entering
the shell.

The denops implementation keeps its own gate, which also formats the Markdown,
YAML and JSON files outside `docs/`: `deno lint`, `deno fmt --check` and
`deno task check`.

## Layout

| Path                     | What lives there                                                                               |
| ------------------------ | ---------------------------------------------------------------------------------------------- |
| `lua/gin/`               | the core, editor-independent Lua                                                               |
| `lua/gin/init.lua`       | the public Lua API; binds the core to the running editor's host                                |
| `lua/gin/host/`          | the host layer: one implementation per editor                                                  |
| `plugin/gin_lua.vim`     | the Ex commands, shared by both editors; the other files there are the denops implementation's |
| `ftplugin/`, `autoload/` | Vim script helpers of both implementations                                                     |
| `denops/`                | the denops implementation                                                                      |
| `test/`                  | busted tests for the core, run on LuaJIT and PUC Lua                                           |
| `test/host/`             | host tests, run inside Neovim and Vim by `test/host/run.lua`                                   |
| `docs/`                  | concept, ADRs, specs of the Lua implementation                                                 |
| `doc/`                   | the Vim help of the denops implementation                                                      |

## Language

- README, docs and commit messages: English
- Code comments, log and error messages: English

## Commits

Scoped Commits:

```
<scope>: <description>

<why this change is needed>
```

- The scope names where the change is, from the table below. Several scopes are
  joined with `,`; a change across the whole tree uses `treewide`.
- The description starts in lower case, has no trailing period, and stays within
  72 characters.
- The body explains why. The code shows how; the tests show what.
- A release commit is `release: vX.Y.Z`.
- A breaking change says so in the body and carries a `BREAKING CHANGE:`
  trailer.

| Scope     | Covers                                                                |
| --------- | --------------------------------------------------------------------- |
| `core`    | `lua/gin/` and its tests in `test/`, except the host layer            |
| `host`    | `lua/gin/host/`, `plugin/`, `ftplugin/`, `autoload/` and `test/host/` |
| `docs`    | `docs/concept.md`, `doc/`, `README.md`, `AGENTS.md`                   |
| `adr`     | `docs/adr/`                                                           |
| `spec`    | `docs/spec/`                                                          |
| `tooling` | `justfile`, formatter, linter, type checker and test runner configs   |
| `denops`  | `denops/` and the Vim script only it uses                             |
| `ci`      | `.github/`                                                            |
| `nix`     | `flake.nix`, `flake.lock`                                             |
| `deps`    | dependency updates                                                    |

Add a row when a new area appears.
