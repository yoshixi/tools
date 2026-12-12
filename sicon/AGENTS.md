# Agents: enhancing sicon

This file is for agents that change **sicon** itself (the package under `sicon/`).
For *using* icon to draw SVG icons in other work, see `sicon --help` and
`sicon/README.md` (agent loop section).

## What sicon is

A CLI that helps agents **see** and **lint** stroke SVG icons on a 24×24 grid:

- `sicon render` — one PNG preview sheet (~1000px wide); primary feedback loop
- `sicon render --json` — png path, dimensions, **tile ids** (`col0-light-48`, …), checks
- `sicon check` — grid/style rules; exit 1 on errors
- `sicon inspect` — bounding boxes in grid units (3-decimal rounding)
- `sicon fork` / `sicon new` — starting SVGs
- `sicon optimize` — SVGO last (`<!--!` comments preserved)

Package name: `@yoshixi/sicon`.

## Layout

| Path | Role |
| --- | --- |
| `src/` | TypeScript CLI (→ `dist/`) |
| `bin/sicon.mjs` | Published bin entry |
| `src/help.ts` | Bare `sicon` / `--help` text (keep agent-discoverable) |
| `src/svg/` | Parse, exact path bbox, paint, grid math |
| `src/check/` | Lint rules |
| `src/render/` | `composeSheet()` + resvg adapter |
| `src/fork/` | Vendor icons + Tabler helper strip |
| `test/fixtures/` | Per-rule SVG fixtures |

## Commands

Run from `sicon/`:

```bash
pnpm install
pnpm build
pnpm typecheck
pnpm test
```

Node **≥ 24**. Package manager: **pnpm** (see `packageManager` in `package.json`).

## Architecture

- **Pure core:** parsing, checks, bbox math, sheet SVG string building take data in
  and return data out. `cli.ts` reads/writes files and calls resvg.
- **Config:** `loadConfigForSvgFile(path)` walks upward from the **SVG's directory**
  (`sicon new` uses `--dir`). Defaults are Lucide-like.
- **Path bbox:** `pathToAbsolute` + per-segment line/cubic/quad/arc bbox; grid rules
  use `denoiseBBox` (0.01 noise gate) after geometry — not 0.5 grid snap.
- **Render:** embed root `<svg>` paint attrs on nested icons (Lucide puts stroke on root);
  one composed SVG → `@resvg/resvg-js`; `currentColor` substituted per theme.
- **Fork:** `<!--! @sicon fork … -->`; strip Tabler `M0 0h24v24H0z` helper.

## Tests

- DAMP style: literal expectations, one outcome per case, no mocks of own modules.
- **CLI e2e:** spawn `bin/sicon.mjs` in temp dirs (`src/cli.*.test.ts`); `t.after` removes temps.
- **Stock icons:** `cli.fork-stock.test.ts` — fork lucide/tabler house/star/heart/settings,
  assert `check` has **zero** findings. Any new warn/error on stock icons is a rule regression.
- **Render pixels:** `render.pixel.test.ts` + `cli.render.test.ts` (`--json` tile layout).
- **Fixtures:** one SVG per check rule under `test/fixtures/`.

## Changing the public surface

Update in the same change:

1. CLI flags / subcommands → `src/help.ts` + `README.md`
2. Check rules → `src/check/run.ts` + fixture + `cli.check.test.ts` + README
3. Config fields → `src/config.ts` + README

## Dependencies (why)

| Package | Role |
| --- | --- |
| `@resvg/resvg-js` | Rasterize composed preview sheet; system fonts for labels |
| `svg-path-commander` | Exact per-segment path bbox (arc/line/cubic tools) |
| `svgo` | `sicon optimize` with pinned safe settings |
| `lucide-static` / `@tabler/icons` | `sicon fork` without network |
| `pngjs` (dev) | Decode PNG in render tests |