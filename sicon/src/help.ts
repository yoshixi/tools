export function helpText(): string {
  return `sicon — SVG icon toolkit for AI agents

Usage:
  sicon                        Show this help
  sicon init                   Write sicon.config.json (Lucide-compatible defaults)
  sicon new <name> [--dir <d>]
  sicon render <file.svg> [more ...] [--out <png>] [--with a.svg,b.svg] [--json]
  sicon check <file.svg> ... [--json]
  sicon inspect <file.svg> [--json]
  sicon optimize <file.svg> ... [--out <path>]
  sicon fork <set>/<name> [--as <newname>]
  sicon -h | --help | -v | --version

Config (sicon.config.json, searched upward from each SVG's directory):
  grid 24, padding 1, strokeWidth 2, linecap/linejoin round.
  Used by new (--dir), check, and render.

Agent workflow (write → see → fix loop):
  1. Start from a template:
       sicon fork lucide/house        # or tabler/home, or sicon new my-icon
  2. Edit the .svg as text (24×24 grid, stroke currentColor, no transforms).
  3. Render one preview sheet (PNG ~1000px wide):
       sicon render my-icon.svg
     Open the printed PNG path with vision — sizes on light/dark, grid keylines.
  4. Tune layout with numbers:
       sicon inspect my-icon.svg
  5. Repeat edit + render until it looks right.
  6. sicon check my-icon.svg until exit 0 (render prints the same check text but
     keeps exit 0 so you can iterate on the PNG first).
  7. sicon optimize my-icon.svg last (SVGO, keeps viewBox and strokes).

Commands:
  init       Create default sicon.config.json in the current directory
  new        Write <name>.svg starter using config style
  render     PNG preview sheet + check summary (exit 0 even if check reports errors)
  check      Style and grid rules; exit 1 on errors
  inspect    Bounding boxes and centers in grid units
  optimize   SVGO in place (or --out); run after check is clean
  fork       Copy lucide/* or tabler/* icon (MIT) as a starting SVG

Render options:
  --out <png>           Output path (default: <first-file-stem>.preview.png)
  --with <a.svg,b.svg>  Show neighbor icons beside each target for set consistency
  --json                Machine-readable: png path, sheet size, tile layout, check results

Examples:
  sicon
  sicon init
  sicon fork lucide/house
  sicon new sparkle --dir ./icons
  sicon render ./icons/sparkle.svg
  sicon render before.svg after.svg --out compare.png
  sicon render icon.svg --with home.svg,settings.svg
  sicon check icon.svg
  sicon inspect icon.svg
  sicon optimize icon.svg
`;
}