import {
  arcTools,
  cubicTools,
  lineTools,
  pathToAbsolute,
  quadTools,
} from "svg-path-commander/util";
import type { BBox } from "./types.js";
import { emptyBBox, unionBBox } from "./bbox.js";

type Pt = { x: number; y: number };

/** Per-segment exact bbox (lines, cubics/quads, arcs) on an absolute path. */
export function exactPathBBox(d: string): BBox {
  const segs = pathToAbsolute(d);
  if (segs.length === 0) return emptyBBox();

  let cur: Pt = { x: 0, y: 0 };
  let move: Pt = { x: 0, y: 0 };
  let b = emptyBBox();
  let qcx: number | null = null;
  let qcy: number | null = null;
  let c2x = 0;
  let c2y = 0;

  for (const seg of segs) {
    const cmd = seg[0];
    let segBox: [number, number, number, number] | null = null;

    if (cmd === "M") {
      cur = { x: seg[1]!, y: seg[2]! };
      move = { ...cur };
      segBox = lineTools.getLineBBox(cur.x, cur.y, cur.x, cur.y);
    } else if (cmd === "L") {
      segBox = lineTools.getLineBBox(cur.x, cur.y, seg[1]!, seg[2]!);
      cur = { x: seg[1]!, y: seg[2]! };
    } else if (cmd === "H") {
      segBox = lineTools.getLineBBox(cur.x, cur.y, seg[1]!, cur.y);
      cur = { x: seg[1]!, y: cur.y };
    } else if (cmd === "V") {
      segBox = lineTools.getLineBBox(cur.x, cur.y, cur.x, seg[1]!);
      cur = { x: cur.x, y: seg[1]! };
    } else if (cmd === "C") {
      segBox = cubicTools.getCubicBBox(
        cur.x,
        cur.y,
        seg[1]!,
        seg[2]!,
        seg[3]!,
        seg[4]!,
        seg[5]!,
        seg[6]!,
      );
      c2x = seg[3]!;
      c2y = seg[4]!;
      cur = { x: seg[5]!, y: seg[6]! };
      qcx = null;
      qcy = null;
    } else if (cmd === "S") {
      const cp1x = c2x * 2 - cur.x;
      const cp1y = c2y * 2 - cur.y;
      segBox = cubicTools.getCubicBBox(
        cur.x,
        cur.y,
        cp1x,
        cp1y,
        seg[1]!,
        seg[2]!,
        seg[3]!,
        seg[4]!,
      );
      c2x = seg[1]!;
      c2y = seg[2]!;
      cur = { x: seg[3]!, y: seg[4]! };
    } else if (cmd === "Q") {
      segBox = quadTools.getQuadBBox(
        cur.x,
        cur.y,
        seg[1]!,
        seg[2]!,
        seg[3]!,
        seg[4]!,
      );
      qcx = seg[1]!;
      qcy = seg[2]!;
      cur = { x: seg[3]!, y: seg[4]! };
    } else if (cmd === "T") {
      const qx: number = qcx === null ? cur.x : qcx * 2 - cur.x;
      const qy: number = qcy === null ? cur.y : qcy * 2 - cur.y;
      segBox = quadTools.getQuadBBox(cur.x, cur.y, qx, qy, seg[1]!, seg[2]!);
      qcx = qx;
      qcy = qy;
      cur = { x: seg[1]!, y: seg[2]! };
    } else if (cmd === "A") {
      segBox = arcTools.getArcBBox(
        cur.x,
        cur.y,
        seg[1]!,
        seg[2]!,
        seg[3]!,
        seg[4]!,
        seg[5]!,
        seg[6]!,
        seg[7]!,
      );
      cur = { x: seg[6]!, y: seg[7]! };
      qcx = null;
      qcy = null;
    } else if (cmd === "Z") {
      segBox = lineTools.getLineBBox(cur.x, cur.y, move.x, move.y);
      cur = { ...move };
    }

    if (segBox) {
      b = unionBBox(b, {
        minX: segBox[0],
        minY: segBox[1],
        maxX: segBox[2],
        maxY: segBox[3],
      });
    }
  }

  return b;
}