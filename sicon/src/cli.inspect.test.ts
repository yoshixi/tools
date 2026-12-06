import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { test } from "node:test";
import { fixture } from "./test/paths.js";
import { runIcon } from "./test/cli-harness.js";
import { mkIconTemp, rmIconTemp } from "./test/temp-dir.js";

test("sicon inspect lucide-house prints rounded bbox lines", async (t) => {
  const dir = mkIconTemp("sicon-insp-");
  t.after(() => rmIconTemp(dir));
  const file = path.join(dir, "house.svg");
  fs.copyFileSync(fixture("lucide-house.svg"), file);
  const { code, stdout } = await runIcon(["inspect", file], dir);
  assert.equal(code, 0);
  assert.match(stdout, /path#1 bbox x 9–15 y 12–21 center 12,16\.5/);
  assert.match(stdout, /overall bbox x 3–21 y 2–21/);
  assert.doesNotMatch(stdout, /999|0–24/);
});

test("sicon inspect padding repro shows path#1 minX 1.8", async (t) => {
  const dir = mkIconTemp("sicon-insp-repro-");
  t.after(() => rmIconTemp(dir));
  const file = path.join(dir, "house.svg");
  fs.copyFileSync(fixture("bad-padding-repro.svg"), file);
  const { code, stdout } = await runIcon(["inspect", file], dir);
  assert.equal(code, 0);
  assert.match(stdout, /path#1 bbox x 1\.8/);
  assert.doesNotMatch(stdout, /path#1 bbox x 2[^.]/);
});

test("sicon inspect --json returns rounded shape reports", async (t) => {
  const dir = mkIconTemp("sicon-inspj-");
  t.after(() => rmIconTemp(dir));
  const file = path.join(dir, "house.svg");
  fs.copyFileSync(fixture("lucide-house.svg"), file);
  const { code, stdout } = await runIcon(["inspect", file, "--json"], dir);
  assert.equal(code, 0);
  const data = JSON.parse(stdout) as {
    shapes: { bbox: { minY: number } }[];
    overall: { minX: number };
  };
  assert.equal(data.shapes.length, 2);
  assert.equal(data.shapes[1]!.bbox.minY, 2);
  assert.equal(data.overall.minX, 3);
});