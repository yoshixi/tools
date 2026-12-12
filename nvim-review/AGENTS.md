# Agents: enhancing review.nvim

For agents that change **review.nvim** (the package under `nvim-review/`).

## Layout

| Path | Role |
| --- | --- |
| `lua/review/store.lua` | Comments, reviewed marks, JSON export. Pure: no I/O. |
| `lua/review/git.lua` | git adapter (`parse_name_status` is pure). |
| `lua/review/persist.lua` | Saves the session under `.git/review-nvim/` (atomic write, lists sessions). |
| `lua/review/cli.lua` | `review-nvim` commands. Parsing and checks are pure; `run` does the I/O. |
| `lua/review/cli_main.lua`, `bin/review-nvim` | Entry for `nvim --headless -l`. |
| `lua/review/view.lua` | The review tab, comments, input float, keymaps. |
| `lua/review/pick.lua` | Comment list in the snacks.nvim picker (optional; falls back to the panel in view.lua). |
| `lua/review/jump.lua` | LSP definition/references, walk tab, jump stack. |
| `plugin/review.lua` | User commands. |
| `test/run.lua` | Headless tests: `test/run.sh`. |

## Rules

- The plugin and the CLI both write one session file. Writes are atomic
  (`persist.save`), the plugin watches the folder and reloads (`view.sync`), and
  every plugin change goes through `update()` in `view.lua`, which re-reads the
  file first. Do not save `s.store` directly.
- The CLI help (`cli.lua` `HELP`) is how agents find the commands. Update it and
  the README when you add a command or flag.

- Keep business rules in `store.lua`; put I/O in the adapters.
- The new side must stay the real working-tree file. LSP needs it.
- Every keymap set on a buffer is recorded in `state.current.maps` and removed
  in `stop()`. New maps must go through `set_map` (or jump.lua's `map`).
- The JSON export is a public format (README "Comment JSON"). Change the
  README and `test/run.lua` together with it.
- Tests drive a real temp git repo and an in-process fake LSP server. No mocks
  of our own modules. `test/lib.lua` has the shared helpers.
- A bug fix needs a test that fails without it. Put no-UI cases (store, git,
  session file, CLI script) in `test/edge1.lua` and plugin cases in
  `test/edge2.lua`. Reset state in each case so one failure cannot hide the next.
- Any new write to the session file must go through `persist.with_lock`
  (CLI: `run`, plugin: `update()`). Any new CLI option must be added to
  `COMMANDS` in `cli.lua`, or it is rejected as unknown.
- LuaJIT has no `table.pack`. Neovim 0.10 JSON escapes `/`: use `store.json`.
