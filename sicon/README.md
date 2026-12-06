# @yoshixi/sicon

CLI for designing stroke SVG icons on a **24×24 grid** — built for AI agents that
edit SVG as text but need to **see** the result and keep sets consistent.

## Why

Agents already write SVG well, so this tool does not help them write it. It helps
with the two things they cannot do alone:

- **See the icon.** `sicon render` draws one PNG sheet that the agent opens with vision.
- **Keep a set consistent.** `sicon check` and `sicon inspect` report problems that are
  hard to see in a picture: wrong viewBox, shapes in the padding, mixed stroke widths,
  hard-coded colors.

```mermaid
flowchart LR
  Start["sicon fork / sicon new"] --> Edit["edit SVG text"]
  Edit --> Render["sicon render"]
  Render --> Look["open PNG, read check output"]
  Look -->|not right| Edit
  Look -->|looks right, check clean| Optimize["sicon optimize"]
```

Example sheet from `sicon render house.svg home.svg --with settings.svg,star.svg`
(Lucide house on the left, Tabler home on the right):

![Preview sheet](docs/preview.png)

## Install

From this monorepo:

```bash
cd icon && pnpm install && pnpm build
node bin/sicon.mjs --help
# or: pnpm link --global  →  sicon --help
```

Requires **Node ≥ 24**.

## Config

`sicon.config.json` is searched **upward from each SVG file's directory** (or from
`--dir` for `sicon new`), not from the shell's cwd:

```json
{
  "grid": 24,
  "padding": 1,
  "strokeWidth": 2,
  "linecap": "round",
  "linejoin": "round"
}
```

`sicon init` writes these defaults in the current directory.

## Commands

| Command | Purpose |
| --- | --- |
| `sicon new <name>` | Starter SVG using config |
| `sicon fork lucide/house` | Copy from Lucide (or `tabler/home`) |
| **`sicon render`** | **PNG preview sheet** + check summary |
| `sicon check` | Lint; exit code 1 on errors |
| `sicon inspect` | Bbox / center in grid units |
| `sicon optimize` | SVGO in place (after check is clean) |

### Render

```bash
sicon render my-icon.svg
# → my-icon.preview.png + check output on stdout

sicon render my-icon.svg --json
# → JSON: png path, width/height, tile layout (e.g. col0-light-48), per-file check results

sicon render before.svg after.svg --out compare.png
sicon render icon.svg --with home.svg,settings.svg
```

The sheet (~1000px wide) shows each file at **16 / 24 / 48px** on light and dark
backgrounds, plus a **256px grid view** with padding keylines. Multi-file renders
label columns for before/after comparison; `--with` labels neighbour filenames.

`sicon render` exits **0** even when check reports issues (look first); `sicon check`
exits **1** on errors.

### Inspect

Numbers help when the picture is not enough, for example to center a shape:

```console
$ sicon inspect house.svg
path#1 bbox x 9–15 y 12–21 center 12,16.5
path#2 bbox x 3–21 y 2–21 center 12,11.5
overall bbox x 3–21 y 2–21
```

Add `--json` for machine-readable output.

### Check

```console
$ sicon check bad.svg
bad.svg:
error [stroke-width] path#1: stroke-width should be 2 (got 1.5)
warn [padding-zone] path#2: shape extends into the 1-unit padding band
error [stroke-width-mixed]: mixed stroke widths: 1.5, 2
```

---

## Agent playbook (read this)

You already write SVG well. This tool closes the loop: **write → render → look → fix**.

### Style rules (enforced by `sicon check`)

1. **Canvas:** `viewBox="0 0 24 24"`, `width`/`height` 24.
2. **Stroke icons:** `fill="none"`, `stroke="currentColor"`, `stroke-width`,
   `stroke-linecap`, `stroke-linejoin` matching `sicon.config.json` (Lucide defaults:
   width **2**, cap/join **round** — often on the root `<svg>`).
3. **No hard-coded colors** — only `currentColor` and `none`.
4. **No** `<image>`, `<style>`, `<script>`, or `transform` — draw in grid units.
5. **Stay inside the grid**; warn when stroke extends into the 1-unit **padding band**.
6. **Half-pixel** warnings when line coordinates and stroke width disagree at 1x.
7. **`sicon fork tabler/…`** strips Tabler's invisible full-viewBox helper path; invisible
   shapes are skipped in check/inspect.

### Loop

1. **Start:** `sicon fork lucide/alarm-clock` or `sicon new my-icon`.
2. **Edit** the `.svg` as text (paths only).
3. **Render:** `sicon render my-icon.svg` → open the printed `.preview.png` with vision.
4. **Measure:** `sicon inspect my-icon.svg` for bbox numbers when alignment is tricky.
5. **Repeat** steps 2–4 until the PNG looks right.
6. **Lint:** `sicon check my-icon.svg` until clean (`render` also prints check output).
7. **Ship:** `sicon optimize my-icon.svg` once checks pass (keeps `<!--!` fork comment).

### Fork sets

- `sicon fork lucide/<name>` — [Lucide](https://lucide.dev) (`lucide-static`, ISC)
- `sicon fork tabler/<name>` — [Tabler](https://tabler.io/icons) (`@tabler/icons`, MIT)

Fork comments use `<!--! … -->` so SVGO keeps attribution.

---

## Development

See [AGENTS.md](./AGENTS.md).

```bash
pnpm typecheck
pnpm build
pnpm test
```

Stock-icon CLI tests (`cli.fork-stock.test.ts`) require `sicon check` to be completely
clean on forked Lucide/Tabler icons — treat any new warning on those as a rule bug.