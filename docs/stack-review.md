# stack-review: local stacked review (design sketch)

Status: sketch only. Nothing here is built. Written 2026-11-29.

## Recommendation

**Build a thin tool, `stkr`, on top of `gh stack` and plain git.** Do not
adopt one existing tool as is. No tool I found does all three steps:

1. split a change into layers,
2. review and fix each layer in a local browser,
3. publish as GitHub stacked PRs.

`gh stack` already does the hard Git and GitHub parts (stack metadata,
cascade rebase, atomic push, PR creation, the native GitHub stack object).
What is missing is the middle: a local browser review that knows about
layers and keeps notes an agent can read from disk. That is the only code
we write. It lives in this repo as `stack-review/`, next to `exo/`.

## Survey

Checked 2026-11-29. `gh stack` v0.3.0 was run locally (help output read).
The others come from their docs and READMEs; I did not install or run them.

| Tool | 1. Split into layers | 2. Local browser review + fix | 3. Publish stacked PRs |
| --- | --- | --- | --- |
| **gh stack** (`github/gh-stack`, installed here, GitHub public preview) | Adopts branches into a stack (`init a b c`); `modify` TUI drops, folds, inserts, reorders. Does **not** split one commit or hunks into layers. | None (terminal only). Fixes: commit on a layer, `rebase` cascades. | Yes, native. `submit` pushes atomically, makes PRs, creates the GitHub stack. `link` works from plain branch names with no local state. Same-repo branches only. |
| **spr** (`ejoffe/spr`) | One commit = one PR. No hunk splitting. | None. | PR per commit chained by base branches. I did not find native GitHub stack support. |
| **git-spice** (`gs`) | Branch stacks, restack, can split a branch. | None. | `gs stack submit` creates and updates PRs for the whole stack. Uses its own chaining, not the native stack object (from docs, untested). |
| **Graphite** (`gt`) | Stacks, `gt split`. | Review is on Graphite's web app, not local. Needs an account and hosted PRs. | Own stack model on its service. |
| **Jujutsu** (`jj`) | Best of all: `jj split`, descendants rebase on their own. | None. | Not built in. Add-ons exist (jj-spr, jj-stack, stakk, jj-vine). `gh stack link` is documented for jj users. |
| **Sapling** (`sl` + ISL) | `sl split`, interactive split UI. | **ISL is a local browser UI.** Its comparison view is read-only, and it has no per-line notes. | `sl pr submit --stack` makes one PR per commit. |
| **difit**, diffx, iReview, glimpse (local diff reviewers) | None. | **Yes: local browser, line comments, "copy prompt" for an agent.** difit takes a commit or branch range. But it is not stack-aware, shows one diff at a time, and keeps comments in browser `localStorage`, so an agent on disk cannot read them. | None (difit can read an existing PR). |

What this says:

- Publish (step 3) is solved by `gh stack`. Alternatives add nothing here.
- Local browser review (step 2) exists only as single-diff tools. None knows
  about layers or stores notes where an agent can read them.
- Splitting by hunk (step 1) exists only inside `jj`, `sl` and `gt`. All
  three mean changing VCS or joining a service.
- Jujutsu is the strongest base for restacking. It is not chosen because it
  would replace Git for every repo here, and it still needs a review UI and a
  publisher. Revisit if `stkr`'s restack code turns painful.

## User workflow

```text
git switch my-big-change          # all work is on one branch, ahead of main
stkr split                        # open browser: assign hunks to layers
stkr review                       # browser: read layer 1, leave notes
stkr notes --open                 # (agent) read open notes as Markdown
  ... agent fixes layer 1, commits on that branch ...
stkr restack                      # cascade rebase, re-place notes
stkr publish                      # open notes? stop. else gh stack submit
```

Changing the stack mid-review is normal: move a hunk, split or merge layers,
reorder. See "Split and restack".

## What is stored locally

All state sits in the Git common dir, outside the working tree, so nothing is
committed by accident and all worktrees share it:

```text
<git-common-dir>/stkr/<stack-id>/
  stack.json      layers (ordered), base, title/body per layer, hunk plan
  notes.json      review notes (+ revision counter)
  review.md       generated Markdown of open notes (for agents)
  history.jsonl   append-only log of split / restack / publish events
refs/stkr/<stack-id>/source          the original branch tip (never moved)
refs/stkr/<stack-id>/backup/<n>      tip of every layer before each restack
```

`gh stack` keeps its own stack record. `stkr` reads it with
`gh stack view --json` and never edits it by hand, so there is one owner of
branch order.

## Split and restack

Two phases keep this simple.

**Plan phase** (before any fix). Layers are a pure function of
`source + plan`.

1. `git diff base...source` is cut into hunks with stable ids (file + hash of
   the hunk text).
2. The browser lets the user assign each hunk to a layer (and name layers).
3. Layer N's tree = base + hunks of layers 1..N, built with a temporary
   index (`GIT_INDEX_FILE`, `git apply --cached`, `write-tree`,
   `commit-tree`). The working tree is never touched.
4. Check: the top layer's tree must equal the source tree. Unassigned hunks or
   a hunk that no longer applies (it depends on a hunk in a later layer) are
   shown as errors in the UI.
5. `gh stack init layer-1 layer-2 ...` adopts the branches.

Moving a hunk or merging layers in this phase just rebuilds branches.

**Edit phase** (after a fix is committed). Layer branches are now the truth.

- Fix = commit on that layer's branch, then `stkr restack`, which runs
  `gh stack rebase` (cascade, `--abort` / `--continue` on conflict) and
  re-places notes.
- Drop, fold, insert, reorder: hand off to `gh stack modify`, then re-place
  notes.
- Move a hunk across layers: "resplit". The top layer's tip becomes the new
  `source`, and the old assignments are re-applied by hunk id. Hunks that no
  longer match show as unassigned. This is the one risky operation, so
  `restack` and `resplit` always write backup refs first.

## Browser review

Same shape as `exo`: a small local Node daemon, one browser UI, bound to
`127.0.0.1`.

- Left rail: layers in order, each with open-note and outdated-note counts.
- Main pane: diff of the selected layer against its parent layer
  (`git diff parent..layer`). A toggle shows the cumulative diff against base.
- Comment on a line or a range; each note has a body and a kind (must-fix,
  suggestion, question).
- Notes save with a revision. A stale save gets HTTP 409 and reloads, as exo
  does. After a commit or restack, the server announces it over SSE and the
  page reloads the diff.
- Diff rendering: use an existing component (for example `diff2html`); pick
  it in the prototype. Borrow difit's prompt wording, not its code.

## Review note to local agent

A note records its place so it survives a restack:

```json
{ "id": "n7", "layer": 2, "branch": "feat/api", "commit": "<sha>",
  "file": "src/api.ts", "side": "new", "lines": [40, 44],
  "anchorText": "<the lines themselves>", "kind": "must-fix",
  "body": "Return 404, not 500.", "status": "open" }
```

Status is `open`, `resolved` or `outdated`. After a restack, each note is
re-placed by finding `anchorText` near its old line in the same file; if it is
not found, it becomes `outdated` (shown, never silently dropped).

Handoff, in order of preference:

1. **Agent pulls:** `stkr notes --open [--layer N] [--format md|json]`
   prints a ready prompt: one section per layer, branch name, file and line,
   quoted code, the note, and the loop to follow (switch to that branch, fix,
   commit, `stkr restack`, `stkr resolve <id>`).
2. **File:** the server rewrites `review.md` on every change; give the agent
   that path.
3. **Browser button:** "Copy for agent" puts the same Markdown on the clipboard.

`stkr --help` documents this, like `exo`'s help, so a fresh agent can find it.

## Publish

1. Preflight: no open notes (override with `--force`), clean worktree, stack
   is rebased with no conflicts, optional `--check "<cmd>"` per layer.
2. Create PRs with the plan's titles and bodies: `gh pr create --draft
   --base <parent>` per layer. (`gh stack submit` alone only offers an
   interactive editor or auto titles.)
3. `gh stack submit` pushes all branches atomically, updates bases and
   creates the GitHub stack. If `gh stack` tracking was bypassed, the fallback
   is `gh stack link <b1> <b2> <b3>`, which needs no local state.
4. Print the PR links. `--open` marks them ready for review.

Limits to remember: GitHub stacked PRs are in public preview; all branches
must be in the same repo (no forks); `gh` 2.90 or newer.

```mermaid
flowchart LR
  S[Source branch] --> P[Split plan]
  P --> L[Layer branches]
  L --> B[Browser review]
  B --> N[Notes on disk]
  N --> A[Local agent fixes]
  A --> R[Restack]
  R --> L
  L --> G[gh stack submit]
  G --> PR[Stacked PRs]
```

The loop from layers to browser to agent to restack repeats until no note is
open. Only then does publish run.

## Layout in this repo

Follow `exo/`: `stack-review/` with `src/` (CLI + server, TypeScript),
`web/` (React + Vite), `bin/stkr.mjs`, `src/help.ts`, its own `AGENTS.md`,
Node >= 24, pnpm. Add one row to the root `README.md` table. Tests follow the
exo style: observable behavior, a real temp Git repo, no mocks of our own
modules. Most logic (hunk split, tree build, note re-anchoring) is pure and
testable without a browser or GitHub.

## Open questions

1. Name: `stkr` is a placeholder.
2. Hunk identity across edits (resplit) may be fragile for heavily changed
   hunks. Start with "unassigned if no exact match" and see how often it hurts.
3. Should fixes be commits on the layer, or fixups folded into the layer's
   commit? Commits are simpler; folding gives cleaner PRs. Decide in the
   prototype.
4. Does `gh stack` work in a colocated `jj` repo? Not tested; matters only if
   the Jujutsu path is revisited.
5. Build a first slice small: split by hunk, one-layer review with notes,
   `notes --open`. Add restack and publish after that.
