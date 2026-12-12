# review.nvim

Local code review inside Neovim. Review your working tree against a base,
comment on lines, copy the comments as JSON for an agent, and walk the code
with your LSP. No dependencies except Neovim (>= 0.10) and git.

## Install

Add this folder to your runtimepath, for example with lazy.nvim:

```lua
{ dir = "~/ghq/github.com/yoshixi/tools/nvim-review", config = function() require("review").setup() end }
```

## Use

```vim
:ReviewStart [base]     " working tree vs base (default HEAD), new tab
```

The tab has three panes: changed files | old (base) | new (working tree).
Both sides are in diff mode, so `]c` / `[c` jump between changes.

| Key (default prefix `<leader>r`) | What it does |
| --- | --- |
| `a` (normal / visual) | Same as `<leader>rc`: comment on the line, or on the selection. Replaces "append", and the `aw` / `ap` text objects, in review buffers. |
| `<leader>rc` (normal / visual) | Add a comment on the line or selection. On a commented line, edit it. |
| `:w`, `:wq`, `<C-CR>`, `<A-CR>` or `<C-s>` in the input | Save the comment (`<Esc>` or `:q` cancels) |
| `<leader>rd` | Delete the comment on this line |
| `<leader>rl` | List comments (see below) |
| `<leader>ry` | Copy all comments as JSON (clipboard and `"` register) |
| `<leader>rv` | Mark the current file reviewed |
| `]f` / `[f` | Next / previous changed file |
| `gd` / `gr` | LSP definition / references. Opens in a separate tab. |
| `<C-t>` | Jump back along the path you walked |
| `<leader>rb` | (in the walk tab) go back to the review tab |
| `<leader>rq` | Close the review |

In the file tree: `<CR>` opens a file, `r` marks it reviewed.

## Comment list

`<leader>rl` (or `:ReviewComments`) lists the comments. If snacks.nvim is
installed (LazyVim's default picker, the one behind `<leader><space>`), it uses
that picker: one row per comment, fuzzy search over file and text, and a
preview with the quoted code and the full comment.

| Key in the picker | Action |
| --- | --- |
| `<CR>` | Open the comment in the same box used to add one, and scroll the diff to its line |
| `<c-d>` (or `dd` in the list) | Delete the comment |

Without snacks, or with `require("review").setup({ list = "panel" })`, it opens
a split under the diff instead: one line per comment, `<CR>` opens the box,
`d` deletes, `y` copies all as JSON, `q` closes.

The box grows as you type (wrapped lines count) and stays centered. It stops
at `box_max_lines` and scrolls inside from there:

```lua
require("review").setup({ box_min_lines = 4, box_max_lines = 20 }) -- defaults
```

In the box, `:w` (or `:wq`, `<C-CR>`, `<A-CR>`, `<C-s>`) saves and `<Esc>` cancels. `<C-CR>`
only works if your terminal sends it as a distinct key (kitty, Ghostty,
WezTerm, iTerm2 with CSI u; in tmux, `set -g extended-keys on`). `<C-s>`
always works.

Commands: `ReviewStart`, `ReviewStop`, `ReviewComment` (takes a range),
`ReviewDeleteComment`, `ReviewComments`, `ReviewCopy`, `ReviewReviewed`.

## Resizing panes

In every review pane (tree, old, new, comments panel):

| Key | Action |
| --- | --- |
| `<C-S-h>` / `<C-S-l>` | Narrower / wider |
| `<C-S-k>` / `<C-S-j>` | Taller / shorter |

Each press moves `resize_step` (default 2) columns or rows:
`require("review").setup({ resize_step = 2 })`. Your own window keys, for
example LazyVim's `<C-Left>` / `<C-Right>` / `<C-Up>` / `<C-Down>`, work in the
review tab too, and so does Neovim's built-in `<C-w>>`, `<C-w><`, `<C-w>+`,
`<C-w>-`. Sizes are kept when you switch files.

`<C-S-h>` and friends need a terminal that reports Ctrl+Shift+letter as its own
key. Plain terminals send `Ctrl+Shift+h` as `Ctrl+h` (Backspace), so Neovim
never sees the Shift. Kitty, Ghostty and WezTerm can report it. If your terminal
or multiplexer cannot, map the key to the CSI u sequence `ESC [ 108 ; 6 u`
(`l`; use 104, 106, 107 for `h`, `j`, `k`), which Neovim reads as `<C-S-l>`.

## Comment JSON

```json
{
  "base": "main",
  "comments": [
    {
      "id": 1,
      "file": "src/api.ts",
      "side": "new",
      "start_line": 40,
      "end_line": 44,
      "code": "the commented lines, as text",
      "comment": "Return 404, not 500.",
      "author": "claude"
    }
  ]
}
```

`id` is what `review-nvim edit` and `delete` take. `author` is present only on
comments added through the CLI. `side` is `old` (the base version) or `new` (the
working file). Line numbers are lines of the file on that side. Comments are
saved as you type in `.git/review-nvim/<base>.json` and reload on the next
`:ReviewStart <base>`.

## Agent CLI: `review-nvim`

A coding agent can add comments without opening Neovim. The CLI and the plugin
share one file per base, so a comment an agent adds appears in your open review
at once (marked with its author, like `[claude]`), and you can edit or delete it
there like any other.

```sh
review-nvim --help                    # what an agent should read first
review-nvim add --file src/api.ts --line 40-44 --body "Return 404, not 500."
echo "text" | review-nvim add --file src/api.ts --line 12 --author claude
review-nvim add --json < comments.json   # many at once, all or none
review-nvim list [--json]
review-nvim edit 3 --body "new text"
review-nvim delete 3
review-nvim export                    # the JSON above, same as the copy key
```

Put `nvim-review/bin` on your `PATH` (or symlink `bin/review-nvim`). Run it
inside the repo. `--base` picks the review (the `:ReviewStart` argument); left
out, it uses the only saved review, or `HEAD`. `--file` must be a file changed
against that base, and the line numbers are checked, so a wrong line is an error
instead of a comment in the wrong place. Exit codes: 0 ok, 1 failed (message on
stderr), 2 bad usage.

The CLI runs `nvim --headless -l`, so it needs Neovim >= 0.10 and nothing else.

Safe to run in parallel (several agents, or an agent and you): each change takes
a lock on the session file, so no comment is lost and ids stay unique. A
mistyped option such as `--bse` is an error, so nothing is written to the wrong
review. If the session file cannot be read, the CLI stops and names the file
instead of overwriting it; the plugin moves it aside as `*.corrupt-<time>` and
starts a new review.

## Code jumps

`gd` and `gr` use the LSP client attached to the buffer. They work on the
**new** side, because that is the real file. The old side is a read-only copy
of a past version, so no LSP is attached there.

A jump opens the target in a separate "walk" tab, so the diff windows keep
their layout. In the walk tab `gd`, `gr` and `<C-t>` keep working, so you can
follow a call chain and back out step by step.

## Limits

- Reviews the working tree against one base. A branch-to-branch review is
  not supported because LSP needs the real file on the new side.
- Comment text under a line is drawn as virtual lines. In a diff, these can
  shift the two sides out of line until you scroll. Not checked visually yet.
- Renamed files show the old path on the old side; the file tree lists the new path.
- If you and an agent change the same comment at the same moment, the last save wins.

## Test

```sh
nvim-review/test/run.sh                 # all tests, about 20 seconds
NVIM=/path/to/nvim nvim-review/test/run.sh   # another Neovim
```

CI runs them on Neovim 0.10.4 and on the latest stable. Three files:

- `test/run.lua`: the main flows (diff, comments, list, jumps, resize, CLI, sync).
- `test/edge1.lua`: no UI. The comment store, git, the session file, and the real
  `review-nvim` script: bad input, unicode, huge bodies, 25 parallel writers,
  stale locks, corrupt files, mistyped options.
- `test/edge2.lua`: the plugin in a real Neovim. Closing windows or tabs by hand,
  odd files (binary, symlink, 50,000 lines, names with `%` `#` `"`), a tiny
  terminal, hostile LSP answers, bad `setup()` values.
