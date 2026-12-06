import { bboxCenter, iconOverallBBox, isEmptyBBox, shapeBBox } from "../svg/bbox.js";
import { roundGrid } from "../svg/grid-math.js";
import { elementRef, parseSvg } from "../svg/parse.js";
import { shapePaintsNothing } from "../svg/paint.js";
import { SHAPE_TAGS } from "../svg/types.js";

export type InspectLine = {
  element: string;
  bbox: { minX: number; minY: number; maxX: number; maxY: number };
  center: { x: number; y: number };
};

export type InspectReport = {
  shapes: InspectLine[];
  overall: { minX: number; minY: number; maxX: number; maxY: number } | null;
};

function roundBBox(b: {
  minX: number;
  minY: number;
  maxX: number;
  maxY: number;
}) {
  return {
    minX: roundGrid(b.minX),
    minY: roundGrid(b.minY),
    maxX: roundGrid(b.maxX),
    maxY: roundGrid(b.maxY),
  };
}

export function inspectSvgText(source: string): InspectReport {
  const parsed = parseSvg(source);
  const shapes: InspectLine[] = [];
  const paintShapes = parsed.shapes.filter(
    (s) => SHAPE_TAGS.has(s.tag) && !shapePaintsNothing(s.attrs),
  );

  for (const shape of paintShapes) {
    const b = shapeBBox(shape);
    if (isEmptyBBox(b)) continue;
    const center = bboxCenter(b);
    shapes.push({
      element: elementRef(shape),
      bbox: roundBBox(b),
      center: { x: roundGrid(center.x), y: roundGrid(center.y) },
    });
  }
  const overallBBox = iconOverallBBox(paintShapes);
  const overall = isEmptyBBox(overallBBox)
    ? null
    : roundBBox(overallBBox);
  return { shapes, overall };
}

export function formatInspectReport(report: InspectReport): string {
  const lines: string[] = [];
  for (const s of report.shapes) {
    const { minX, minY, maxX, maxY } = s.bbox;
    const { x, y } = s.center;
    lines.push(
      `${s.element} bbox x ${fmt(minX)}–${fmt(maxX)} y ${fmt(minY)}–${fmt(maxY)} center ${fmt(x)},${fmt(y)}`,
    );
  }
  if (report.overall) {
    const o = report.overall;
    lines.push(
      `overall bbox x ${fmt(o.minX)}–${fmt(o.maxX)} y ${fmt(o.minY)}–${fmt(o.maxY)}`,
    );
  }
  return lines.join("\n");
}

function fmt(n: number): string {
  const r = roundGrid(n);
  return Number.isInteger(r) ? String(r) : r.toFixed(3).replace(/\.?0+$/, "");
}