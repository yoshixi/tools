import type { IconConfig } from "../config.js";
import { expectedViewBox } from "../config.js";
import {
  inflateStroke,
  isEmptyBBox,
  shapeBBox,
} from "../svg/bbox.js";
import {
  gridGte,
  gridGt,
  gridLt,
  gridLte,
  GRID_EPS,
  denoiseBBox,
} from "../svg/grid-math.js";
import {
  elementRef,
  findForbiddenElements,
  parseSvg,
} from "../svg/parse.js";
import { shapePaintsNothing } from "../svg/paint.js";
import type { SvgElement } from "../svg/types.js";
import { SHAPE_TAGS } from "../svg/types.js";
import type { Finding } from "./findings.js";

const ALLOWED_FILLS = new Set(["none", "currentcolor"]);
const ALLOWED_STROKES = new Set(["none", "currentcolor"]);

export function checkSvgText(source: string, config: IconConfig): Finding[] {
  const findings: Finding[] = [];

  let parsed;
  try {
    parsed = parseSvg(source);
  } catch (e) {
    findings.push({
      severity: "error",
      rule: "parse",
      element: null,
      message: e instanceof Error ? e.message : String(e),
    });
    return findings;
  }

  for (const { ref, tag } of findForbiddenElements(parsed.tree)) {
    findings.push({
      severity: "error",
      rule: "forbidden-tag",
      element: ref,
      message: `embedded <${tag}> is not allowed`,
    });
  }

  const { rootAttrs, shapes } = parsed;
  const vb = rootAttrs.viewbox ?? "";
  const expected = expectedViewBox(config);
  if (vb !== expected) {
    findings.push({
      severity: "error",
      rule: "viewbox",
      element: "svg",
      message: `viewBox must be "${expected}" (got "${vb || "(missing)"}")`,
    });
  }

  const grid = config.grid;
  if (rootAttrs.width && Number(rootAttrs.width) !== grid) {
    findings.push({
      severity: "error",
      rule: "width",
      element: "svg",
      message: `width should be ${grid} (got ${rootAttrs.width})`,
    });
  }
  if (rootAttrs.height && Number(rootAttrs.height) !== grid) {
    findings.push({
      severity: "error",
      rule: "height",
      element: "svg",
      message: `height should be ${grid} (got ${rootAttrs.height})`,
    });
  }

  const strokeWidths = new Set<number>();

  for (const shape of shapes) {
    if (!SHAPE_TAGS.has(shape.tag)) continue;
    if (shapePaintsNothing(shape.attrs)) continue;

    const ref = elementRef(shape);
    const attrs = shape.attrs;

    if (attrs.transform) {
      findings.push({
        severity: "error",
        rule: "transform",
        element: ref,
        message: "transform attributes are not allowed — draw in grid units",
      });
    }
    if (attrs.id) {
      findings.push({
        severity: "warn",
        rule: "id",
        element: ref,
        message: "id attribute is discouraged",
      });
    }
    if (attrs.class) {
      findings.push({
        severity: "warn",
        rule: "class",
        element: ref,
        message: "class attribute is discouraged",
      });
    }

    checkColor(attrs.fill, "fill", ref, findings);
    checkColor(attrs.stroke, "stroke", ref, findings);

    const sw = Number(attrs["stroke-width"] ?? config.strokeWidth);
    if (Number.isFinite(sw)) {
      strokeWidths.add(sw);
      if (attrs["stroke-width"] && sw !== config.strokeWidth) {
        findings.push({
          severity: "error",
          rule: "stroke-width",
          element: ref,
          message: `stroke-width should be ${config.strokeWidth} (got ${sw})`,
        });
      }
    }

    const cap = (attrs["stroke-linecap"] ?? config.linecap).toLowerCase();
    if (cap !== config.linecap) {
      findings.push({
        severity: "error",
        rule: "linecap",
        element: ref,
        message: `stroke-linecap should be ${config.linecap} (got "${cap}")`,
      });
    }
    const join = (attrs["stroke-linejoin"] ?? config.linejoin).toLowerCase();
    if (join !== config.linejoin) {
      findings.push({
        severity: "error",
        rule: "linejoin",
        element: ref,
        message: `stroke-linejoin should be ${config.linejoin} (got "${join}")`,
      });
    }

    const bbox = shapeBBox(shape);
    if (!isEmptyBBox(bbox)) {
      const geom = denoiseBBox(bbox);
      const inflated = inflateStroke(geom, sw);
      if (
        gridLt(inflated.minX, 0) ||
        gridLt(inflated.minY, 0) ||
        gridGt(inflated.maxX, grid) ||
        gridGt(inflated.maxY, grid)
      ) {
        findings.push({
          severity: "error",
          rule: "out-of-grid",
          element: ref,
          message: "shape extends outside the viewBox (including stroke)",
        });
      }
      const pad = config.padding;
      const innerMin = pad;
      const innerMax = grid - pad;
      const insideGrid =
        gridGte(inflated.minX, 0) &&
        gridGte(inflated.minY, 0) &&
        gridLte(inflated.maxX, grid) &&
        gridLte(inflated.maxY, grid);
      const inSafe =
        gridGte(inflated.minX, innerMin) &&
        gridGte(inflated.minY, innerMin) &&
        gridLte(inflated.maxX, innerMax) &&
        gridLte(inflated.maxY, innerMax);
      if (insideGrid && !inSafe) {
        findings.push({
          severity: "warn",
          rule: "padding-zone",
          element: ref,
          message: `shape extends into the ${config.padding}-unit padding band`,
        });
      }

      const w = geom.maxX - geom.minX;
      const h = geom.maxY - geom.minY;
      if (w < 1.5 - GRID_EPS && h < 1.5 - GRID_EPS) {
        findings.push({
          severity: "warn",
          rule: "detail-small",
          element: ref,
          message: "detail may be too small to read at 1x (< ~1.5 grid units)",
        });
      }
    }

    halfPixelWarn(shape, ref, sw, findings);
  }

  if (strokeWidths.size > 1) {
    findings.push({
      severity: "error",
      rule: "stroke-width-mixed",
      element: null,
      message: `mixed stroke widths: ${[...strokeWidths].join(", ")}`,
    });
  }

  return findings;
}

function checkColor(
  value: string | undefined,
  kind: string,
  ref: string,
  findings: Finding[],
): void {
  if (value === undefined) return;
  const norm = value.trim().toLowerCase();
  const allowed = kind === "fill" ? ALLOWED_FILLS : ALLOWED_STROKES;
  if (allowed.has(norm)) return;
  if (norm.startsWith("url(")) {
    findings.push({
      severity: "error",
      rule: "hard-coded-color",
      element: ref,
      message: `${kind} must be currentColor or none (got gradient/pattern)`,
    });
    return;
  }
  findings.push({
    severity: "error",
    rule: "hard-coded-color",
    element: ref,
    message: `${kind} must be currentColor or none (got "${value}")`,
  });
}

function isWhole(n: number): boolean {
  return Math.abs(n - Math.round(n)) < GRID_EPS;
}

function isHalf(n: number): boolean {
  return (
    Math.abs(n * 2 - Math.round(n * 2)) < GRID_EPS &&
    Math.round(n * 2) % 2 === 1
  );
}

/** Crisp 1x stroke: odd width → .5 coords; even width → whole coords. */
function axisCrisp(coord: number, sw: number): boolean {
  const odd = Math.round(sw) % 2 !== 0;
  return odd ? isHalf(coord) : isWhole(coord);
}

function halfPixelWarn(
  shape: SvgElement,
  ref: string,
  sw: number,
  findings: Finding[],
): void {
  if (!Number.isFinite(sw)) return;

  if (shape.tag === "line") {
    const x1 = Number(shape.attrs.x1);
    const y1 = Number(shape.attrs.y1);
    const x2 = Number(shape.attrs.x2);
    const y2 = Number(shape.attrs.y2);
    if (x1 === x2 && Number.isFinite(x1) && !axisCrisp(x1, sw)) {
      findings.push({
        severity: "warn",
        rule: "half-pixel",
        element: ref,
        message:
          "vertical line x vs stroke-width may look blurry at 1x (use .5 for odd width, whole for even)",
      });
    }
    if (y1 === y2 && Number.isFinite(y1) && !axisCrisp(y1, sw)) {
      findings.push({
        severity: "warn",
        rule: "half-pixel",
        element: ref,
        message:
          "horizontal line y vs stroke-width may look blurry at 1x (use .5 for odd width, whole for even)",
      });
    }
  }

  if (shape.tag === "rect") {
    const x = Number(shape.attrs.x);
    const y = Number(shape.attrs.y);
    for (const n of [x, y]) {
      if (!Number.isFinite(n)) continue;
      if (!axisCrisp(n, sw)) {
        findings.push({
          severity: "warn",
          rule: "half-pixel",
          element: ref,
          message:
            "rect origin vs stroke-width may alias at 1x (use .5 for odd width, whole for even)",
        });
        break;
      }
    }
  }
}