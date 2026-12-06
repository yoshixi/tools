import type { BBox, SvgElement } from "./types.js";
import { SHAPE_TAGS } from "./types.js";
import { exactPathBBox } from "./path-bbox-exact.js";

export function emptyBBox(): BBox {
  return { minX: Infinity, minY: Infinity, maxX: -Infinity, maxY: -Infinity };
}

export function isEmptyBBox(b: BBox): boolean {
  return !Number.isFinite(b.minX) || b.maxX < b.minX;
}

export function unionBBox(a: BBox, b: BBox): BBox {
  if (isEmptyBBox(a)) return { ...b };
  if (isEmptyBBox(b)) return { ...a };
  return {
    minX: Math.min(a.minX, b.minX),
    minY: Math.min(a.minY, b.minY),
    maxX: Math.max(a.maxX, b.maxX),
    maxY: Math.max(a.maxY, b.maxY),
  };
}

export function bboxCenter(b: BBox): { x: number; y: number } {
  return { x: (b.minX + b.maxX) / 2, y: (b.minY + b.maxY) / 2 };
}

export function shapeBBox(el: SvgElement): BBox {
  const tag = el.tag;
  const a = el.attrs;

  if (tag === "path") {
    const d = a.d;
    if (!d) return emptyBBox();
    return exactPathBBox(d);
  }

  if (tag === "circle") {
    const cx = num(a.cx, 0);
    const cy = num(a.cy, 0);
    const r = num(a.r, 0);
    return { minX: cx - r, minY: cy - r, maxX: cx + r, maxY: cy + r };
  }

  if (tag === "ellipse") {
    const cx = num(a.cx, 0);
    const cy = num(a.cy, 0);
    const rx = num(a.rx, 0);
    const ry = num(a.ry, 0);
    return {
      minX: cx - rx,
      minY: cy - ry,
      maxX: cx + rx,
      maxY: cy + ry,
    };
  }

  if (tag === "rect") {
    const x = num(a.x, 0);
    const y = num(a.y, 0);
    const w = num(a.width, 0);
    const h = num(a.height, 0);
    return { minX: x, minY: y, maxX: x + w, maxY: y + h };
  }

  if (tag === "line") {
    const x1 = num(a.x1, 0);
    const y1 = num(a.y1, 0);
    const x2 = num(a.x2, 0);
    const y2 = num(a.y2, 0);
    return {
      minX: Math.min(x1, x2),
      minY: Math.min(y1, y2),
      maxX: Math.max(x1, x2),
      maxY: Math.max(y1, y2),
    };
  }

  if (tag === "polyline" || tag === "polygon") {
    const pts = parsePoints(a.points ?? "");
    if (pts.length === 0) return emptyBBox();
    let b = emptyBBox();
    for (const [x, y] of pts) {
      b = unionBBox(b, { minX: x, minY: y, maxX: x, maxY: y });
    }
    return b;
  }

  return emptyBBox();
}

export function iconOverallBBox(shapes: SvgElement[]): BBox {
  let b = emptyBBox();
  for (const s of shapes) {
    if (!SHAPE_TAGS.has(s.tag)) continue;
    b = unionBBox(b, shapeBBox(s));
  }
  return b;
}

/** Uniform half-width pad; butt caps do not extend past line ends (slightly conservative). */
export function inflateStroke(b: BBox, strokeWidth: number): BBox {
  const h = strokeWidth / 2;
  return {
    minX: b.minX - h,
    minY: b.minY - h,
    maxX: b.maxX + h,
    maxY: b.maxY + h,
  };
}

function num(s: string | undefined, fallback: number): number {
  if (s === undefined || s === "") return fallback;
  const n = Number(s);
  return Number.isFinite(n) ? n : fallback;
}

function parsePoints(s: string): [number, number][] {
  const parts = s.trim().split(/[\s,]+/).filter(Boolean);
  const pts: [number, number][] = [];
  for (let i = 0; i + 1 < parts.length; i += 2) {
    pts.push([Number(parts[i]), Number(parts[i + 1])]);
  }
  return pts;
}