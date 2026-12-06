import assert from "node:assert/strict";
import fs from "node:fs";
import { test } from "node:test";
import { exactPathBBox } from "./path-bbox-exact.js";
import { shapeBBox } from "./bbox.js";
import type { SvgElement } from "./types.js";
import { PKG_ROOT } from "../test/paths.js";
import path from "node:path";

test("exactPathBBox keeps agent-written x=1.8 on horizontal segment", () => {
  const b = exactPathBBox("M1.8 12h10");
  assert.equal(b.minX, 1.8);
  assert.equal(b.maxX, 11.8);
});

test("lucide star path minX is 2 within arc float residual", () => {
  const starPath = fs.readFileSync(
    path.join(
      PKG_ROOT,
      "node_modules/lucide-static/icons/star.svg",
    ),
    "utf8",
  );
  const d = starPath.match(/d="([^"]+)"/)?.[1];
  assert.ok(d);
  const b = exactPathBBox(d!);
  assert.ok(Math.abs(b.minX - 2) < 0.01);
  assert.ok(Math.abs(b.minX - 2) > 1e-4, "raw float residual before denoise");
});

test("path bbox includes arc segments (house roof)", () => {
  const d =
    "M3 10a2 2 0 0 1 .709-1.528l7-6a2 2 0 0 1 2.582 0l7 6A2 2 0 0 1 21 10v9a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z";
  const el: SvgElement = {
    tag: "path",
    attrs: { d },
    children: [],
    siblingIndex: 1,
  };
  const b = shapeBBox(el);
  assert.ok(b.minY <= 2.5);
  assert.ok(b.maxY >= 20);
});