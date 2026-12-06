import type { IconConfig } from "../config.js";
import { parseSvg } from "../svg/parse.js";
import { rootPresentationAttrString } from "../svg/presentation.js";
import { substituteCurrentColor } from "../svg/substitute.js";

export const LIGHT_BG = "#ffffff";
export const DARK_BG = "#18181b";
export const LIGHT_FG = "#18181b";
export const DARK_FG = "#fafafa";
export const LABEL_COLOR = "#71717a";
export const GRID_LINE = "#e4e4e7";

export type SheetIconInput = {
  label: string;
  source: string;
};

export type ComposeSheetOptions = {
  icons: SheetIconInput[];
  neighbors: SheetIconInput[];
  config: IconConfig;
  targetWidth?: number;
};

export type SheetTile = {
  id: string;
  x: number;
  y: number;
  width: number;
  height: number;
  /** Icon drawable area (inside tile padding), when kind is icon-preview */
  kind: "icon-preview" | "icon-bg" | "grid-preview";
  theme?: "light" | "dark";
  sizePx?: number;
  col?: number;
};

export type ComposedSheet = {
  svg: string;
  width: number;
  height: number;
  tiles: SheetTile[];
};

const SIZES = [16, 24, 48] as const;
const GRID_VIEW_PX = 256;
const PAD = 16;
const COL_GAP = 24;
const ICON_INSET = 4;

export function composeSheet(options: ComposeSheetOptions): ComposedSheet {
  const { icons, neighbors, config } = options;
  const targetWidth = options.targetWidth ?? 1000;
  const colCount = icons.length;
  const colWidth = Math.floor(
    (targetWidth - PAD * 2 - COL_GAP * (colCount - 1)) / colCount,
  );

  const tiles: SheetTile[] = [];
  const rows: string[] = [];
  let y = PAD;
  const rowH = 56;
  const gridBlockH = GRID_VIEW_PX + 40;

  const xCols: number[] = [];
  for (let c = 0; c < colCount; c++) {
    xCols.push(PAD + c * (colWidth + COL_GAP));
  }

  if (colCount > 1) {
    rows.push(
      textEl(PAD, y + 12, "compare (left → right)", 11, LABEL_COLOR, "normal"),
    );
    y += 20;
  }

  for (let c = 0; c < icons.length; c++) {
    const x0 = xCols[c]!;
    const label =
      colCount > 1 ? `[${c + 1}] ${icons[c]!.label}` : icons[c]!.label;
    rows.push(textEl(x0, y + 14, label, 14, "#3f3f46", "600"));
  }
  y += rowH;

  y = drawSizeRow(rows, tiles, icons, xCols, colWidth, y, "light", LIGHT_BG, LIGHT_FG);
  y += 8;
  y = drawSizeRow(rows, tiles, icons, xCols, colWidth, y, "dark", DARK_BG, DARK_FG);
  y += 16;

  for (let c = 0; c < icons.length; c++) {
    const x0 = xCols[c]!;
    rows.push(
      textEl(x0, y + 14, "grid (24×24)", 11, LABEL_COLOR, "normal"),
    );
    rows.push(gridViewBlock(x0, y + 20, colWidth, icons[c]!.source, config, LIGHT_FG));
    tiles.push({
      id: `col${c}-grid`,
      x: x0,
      y: y + 20,
      width: Math.min(GRID_VIEW_PX, colWidth - 8),
      height: Math.min(GRID_VIEW_PX, colWidth - 8),
      kind: "grid-preview",
      col: c,
    });
  }
  y += gridBlockH;

  if (neighbors.length > 0) {
    y += 8;
    rows.push(
      textEl(PAD, y + 12, "with set neighbors", 11, LABEL_COLOR, "normal"),
    );
    y += 24;
    const neighborSize = 32;
    // Wide slots so file-name labels under the icons do not run into each other.
    const slotW = 88;

    for (let ti = 0; ti < icons.length; ti++) {
      const icon = icons[ti]!;
      let nx = PAD;
      const rowY = y;

      const parsed = parseSvg(icon.source);
      rows.push(
        embedIcon(
          nx,
          rowY,
          neighborSize,
          parsed.innerMarkup,
          parsed.rootAttrs,
          LIGHT_FG,
        ),
      );
      rows.push(
        textEl(nx, rowY + neighborSize + 12, shortLabel(icon.label), 9, LABEL_COLOR, "normal"),
      );
      tiles.push({
        id: `with-${ti}-main`,
        x: nx,
        y: rowY,
        width: neighborSize,
        height: neighborSize,
        kind: "icon-preview",
        theme: "light",
        sizePx: neighborSize,
        col: ti,
      });
      nx += slotW;

      for (let ni = 0; ni < neighbors.length; ni++) {
        const n = neighbors[ni]!;
        const p = parseSvg(n.source);
        rows.push(
          embedIcon(nx, rowY, neighborSize, p.innerMarkup, p.rootAttrs, LIGHT_FG),
        );
        rows.push(
          textEl(nx, rowY + neighborSize + 12, shortLabel(n.label), 9, LABEL_COLOR, "normal"),
        );
        tiles.push({
          id: `with-${ti}-n${ni}`,
          x: nx,
          y: rowY,
          width: neighborSize,
          height: neighborSize,
          kind: "icon-preview",
          theme: "light",
          sizePx: neighborSize,
          col: ti,
        });
        nx += slotW;
      }
      y += neighborSize + 28;
    }
  }

  const height = y + PAD;
  const width = targetWidth;

  const svg = `<?xml version="1.0" encoding="UTF-8"?>
<svg xmlns="http://www.w3.org/2000/svg" width="${width}" height="${height}" viewBox="0 0 ${width} ${height}">
  <rect width="100%" height="100%" fill="${LIGHT_BG}"/>
  ${rows.join("\n  ")}
</svg>`;

  return { svg, width, height, tiles };
}

function drawSizeRow(
  rows: string[],
  tiles: SheetTile[],
  icons: SheetIconInput[],
  xCols: number[],
  colWidth: number,
  y: number,
  kind: "light" | "dark",
  bg: string,
  fg: string,
): number {
  for (let c = 0; c < icons.length; c++) {
    const x0 = xCols[c]!;
    rows.push(
      textEl(
        x0,
        y,
        kind === "light" ? "on light" : "on dark",
        11,
        LABEL_COLOR,
        "normal",
      ),
    );
    let sx = x0;
    const baseY = y + 18;
    for (const size of SIZES) {
      const parsed = parseSvg(icons[c]!.source);
      const tile = size + 8;
      const bgX = sx;
      const bgY = baseY;
      rows.push(
        `<rect x="${bgX}" y="${bgY}" width="${tile}" height="${tile}" rx="4" fill="${bg}" stroke="#d4d4d8" stroke-width="1"/>`,
      );
      const ix = sx + ICON_INSET;
      const iy = baseY + ICON_INSET;
      rows.push(
        embedIcon(ix, iy, size, parsed.innerMarkup, parsed.rootAttrs, fg),
      );
      tiles.push({
        id: `col${c}-${kind}-${size}`,
        x: ix,
        y: iy,
        width: size,
        height: size,
        kind: "icon-preview",
        theme: kind,
        sizePx: size,
        col: c,
      });
      tiles.push({
        id: `col${c}-${kind}-${size}-bg`,
        x: bgX,
        y: bgY,
        width: tile,
        height: tile,
        kind: "icon-bg",
        theme: kind,
        sizePx: size,
        col: c,
      });
      rows.push(
        textEl(sx, baseY + tile + 12, `${size}px`, 10, LABEL_COLOR, "normal"),
      );
      sx += tile + 16;
    }
  }
  return y + 64;
}

function gridViewBlock(
  x: number,
  y: number,
  colWidth: number,
  source: string,
  config: IconConfig,
  fg: string,
): string {
  const size = Math.min(GRID_VIEW_PX, colWidth - 8);
  const parsed = parseSvg(source);
  const grid = config.grid;
  const pad = config.padding;
  const parts: string[] = [];
  parts.push(
    `<rect x="${x}" y="${y}" width="${size}" height="${size}" fill="${LIGHT_BG}" stroke="#d4d4d8" stroke-width="1"/>`,
  );
  const step = size / grid;
  for (let i = 0; i <= grid; i++) {
    const p = i * step;
    const major = i % 6 === 0;
    const stroke = major ? "#d4d4d8" : "#f4f4f5";
    const sw = major ? 1 : 0.5;
    parts.push(
      `<line x1="${x + p}" y1="${y}" x2="${x + p}" y2="${y + size}" stroke="${stroke}" stroke-width="${sw}"/>`,
    );
    parts.push(
      `<line x1="${x}" y1="${y + p}" x2="${x + size}" y2="${y + p}" stroke="${stroke}" stroke-width="${sw}"/>`,
    );
  }
  const inset = pad * step;
  const kx1 = x + inset;
  const kx2 = x + size - inset;
  const ky1 = y + inset;
  const ky2 = y + size - inset;
  parts.push(
    `<rect x="${kx1}" y="${ky1}" width="${kx2 - kx1}" height="${ky2 - ky1}" fill="none" stroke="${GRID_LINE}" stroke-width="1" stroke-dasharray="4 3"/>`,
  );
  const pres = rootPresentationAttrString(parsed.rootAttrs, fg);
  const colored = substituteCurrentColor(parsed.innerMarkup, fg);
  const vb = parsed.rootAttrs.viewbox ?? `0 0 ${grid} ${grid}`;
  parts.push(
    `<svg x="${x}" y="${y}" width="${size}" height="${size}" viewBox="${vb}" ${pres}>${colored}</svg>`,
  );
  return parts.join("\n");
}

function embedIcon(
  x: number,
  y: number,
  size: number,
  inner: string,
  rootAttrs: Record<string, string>,
  color: string,
): string {
  const pres = rootPresentationAttrString(rootAttrs, color);
  const colored = substituteCurrentColor(inner, color);
  const vb = rootAttrs.viewbox ?? "0 0 24 24";
  return `<svg x="${x}" y="${y}" width="${size}" height="${size}" viewBox="${vb}" ${pres}>${colored}</svg>`;
}

function textEl(
  x: number,
  y: number,
  text: string,
  size: number,
  fill: string,
  weight: string,
): string {
  const esc = text.replace(/&/g, "&amp;").replace(/</g, "&lt;");
  return `<text x="${x}" y="${y}" font-family="system-ui, -apple-system, sans-serif" font-size="${size}" font-weight="${weight}" fill="${fill}">${esc}</text>`;
}

const MAX_NEIGHBOR_LABEL = 16;

function shortLabel(label: string): string {
  if (label.length <= MAX_NEIGHBOR_LABEL) return label;
  return `${label.slice(0, MAX_NEIGHBOR_LABEL - 1)}…`;
}
