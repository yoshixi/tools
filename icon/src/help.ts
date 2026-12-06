export function helpText(): string {
  return `icon — SVG icon toolkit for AI agents

Usage:
  icon                         Show this help
  icon init                    Write icon.config.json (Lucide-compatible defaults)
  icon new <name> [--dir <d>]
  icon render <file.svg> [more ...] [--out <png>] [--with a.svg,b.svg] [--json]
  icon check <file.svg> ... [--json]
  icon inspect <file.svg> [--json]
  icon optimize <file.svg> ... [--out <path>]
  icon fork <set>/<name> [--as <newname>]
  icon -h | --help | -v | --version

Config (icon.config.json, searched upward from each SVG's directory):
  grid 24, padding 1, strokeWidth 2, linecap/linejoin round.
  Used by new (--dir), check, and render.

Agent workflow (write → see → fix loop):
  1. Start from a template:
       icon fork lucide/house        # or tabler/home, or icon new my-icon
  2. Edit the .svg as text (24×24 grid, stroke currentColor, no transforms).
  3. Render one preview sheet (PNG ~1000px wide):
       icon render my-icon.svg
     Open the printed PNG path with vision — sizes on light/dark, grid keylines.
  4. Tune layout with numbers:
       icon inspect my-icon.svg
  5. Repeat edit + render until it looks right.
  6. icon check my-icon.svg until exit 0 (render prints the same check text but
     keeps exit 0 so you can iterate on the PNG first).
  7. icon optimize my-icon.svg last (SVGO, keeps viewBox and strokes).

Commands:
  init       Create default icon.config.json in the current directory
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
  icon
  icon init
  icon fork lucide/house
  icon new sparkle --dir ./icons
  icon render ./icons/sparkle.svg
  icon render before.svg after.svg --out compare.png
  icon render icon.svg --with home.svg,settings.svg
  icon check icon.svg
  icon inspect icon.svg
  icon optimize icon.svg
`;
}