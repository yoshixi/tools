import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { test } from "node:test";
import { fixture } from "./test/paths.js";
import { runIcon } from "./test/cli-harness.js";
import { mkIconTemp, rmIconTemp } from "./test/temp-dir.js";

function copyFixture(name: string): { dir: string; file: string } {
  const dir = mkIconTemp("sicon-chk-");
  const file = path.join(dir, name);
  fs.copyFileSync(fixture(name), file);
  return { dir, file };
}

test("sicon check clean fixture exits 0", async (t) => {
  const { dir, file } = copyFixture("clean.svg");
  t.after(() => rmIconTemp(dir));
  const { code, stdout } = await runIcon(["check", file], dir);
  assert.equal(code, 0);
  assert.match(stdout, /ok — no issues/);
});

test("sicon check bad-viewbox exits 1 with viewbox rule", async (t) => {
  const { dir, file } = copyFixture("bad-viewbox.svg");
  t.after(() => rmIconTemp(dir));
  const { code, stdout } = await runIcon(["check", file], dir);
  assert.equal(code, 1);
  assert.match(stdout, /\[viewbox\]/);
});

test("sicon check --json returns findings array", async (t) => {
  const { dir, file } = copyFixture("bad-hard-color.svg");
  t.after(() => rmIconTemp(dir));
  const { code, stdout } = await runIcon(["check", file, "--json"], dir);
  assert.equal(code, 1);
  const data = JSON.parse(stdout) as { findings: { rule: string }[] }[];
  assert.equal(data[0]?.findings.some((f) => f.rule === "hard-coded-color"), true);
});

test("sicon check bad-transform reports once on path#1", async (t) => {
  const { dir, file } = copyFixture("bad-transform.svg");
  t.after(() => rmIconTemp(dir));
  const { code, stdout } = await runIcon(["check", file], dir);
  assert.equal(code, 1);
  const hits = stdout.match(/\[transform\]/g) ?? [];
  assert.equal(hits.length, 1);
  assert.match(stdout, /path#1/);
});

test("sicon check bad-image names image#1", async (t) => {
  const { dir, file } = copyFixture("bad-image.svg");
  t.after(() => rmIconTemp(dir));
  const { code, stdout } = await runIcon(["check", file], dir);
  assert.equal(code, 1);
  assert.match(stdout, /image#1/);
  assert.match(stdout, /\[forbidden-tag\]/);
});

test("sicon check bad-half-pixel warns for sw=2 line on x=12.5", async (t) => {
  const { dir, file } = copyFixture("bad-half-pixel.svg");
  t.after(() => rmIconTemp(dir));
  const { code, stdout } = await runIcon(["check", file], dir);
  assert.equal(code, 0);
  assert.match(stdout, /\[half-pixel\]/);
});

test("sicon check ok-half-pixel does not warn", async (t) => {
  const { dir, file } = copyFixture("ok-half-pixel.svg");
  t.after(() => rmIconTemp(dir));
  const { code, stdout } = await runIcon(["check", file], dir);
  assert.equal(code, 0);
  assert.doesNotMatch(stdout, /\[half-pixel\]/);
});

test("sicon check bad-out-of-grid flags path#1", async (t) => {
  const { dir, file } = copyFixture("bad-out-of-grid.svg");
  t.after(() => rmIconTemp(dir));
  const { code, stdout } = await runIcon(["check", file], dir);
  assert.equal(code, 1);
  assert.match(stdout, /\[out-of-grid\].*path#1/);
});

test("sicon check bad-padding-zone warns path#1", async (t) => {
  const { dir, file } = copyFixture("bad-padding-zone.svg");
  t.after(() => rmIconTemp(dir));
  const { code, stdout } = await runIcon(["check", file], dir);
  assert.equal(code, 0);
  assert.match(stdout, /\[padding-zone\].*path#1/);
});

test("sicon check ok-touching-safe-edge has no padding-zone warn", async (t) => {
  const { dir, file } = copyFixture("ok-touching-safe-edge.svg");
  t.after(() => rmIconTemp(dir));
  const { code, stdout } = await runIcon(["check", file], dir);
  assert.equal(code, 0);
  assert.doesNotMatch(stdout, /\[padding-zone\]/);
});

test("sicon check bad-stroke-width flags path#1", async (t) => {
  const { dir, file } = copyFixture("bad-stroke-width.svg");
  t.after(() => rmIconTemp(dir));
  const { code, stdout } = await runIcon(["check", file], dir);
  assert.equal(code, 1);
  assert.match(stdout, /\[stroke-width\].*path#1/);
});

test("sicon check bad-stroke-width-mixed", async (t) => {
  const { dir, file } = copyFixture("bad-stroke-width-mixed.svg");
  t.after(() => rmIconTemp(dir));
  const { code, stdout } = await runIcon(["check", file], dir);
  assert.equal(code, 1);
  assert.match(stdout, /\[stroke-width-mixed\]/);
});

test("sicon check bad-detail-small warns path#1", async (t) => {
  const { dir, file } = copyFixture("bad-detail-small.svg");
  t.after(() => rmIconTemp(dir));
  const { code, stdout } = await runIcon(["check", file], dir);
  assert.equal(code, 0);
  assert.match(stdout, /\[detail-small\].*circle#1/);
});

test("sicon check bad-id warns path#1", async (t) => {
  const { dir, file } = copyFixture("bad-id.svg");
  t.after(() => rmIconTemp(dir));
  const { code, stdout } = await runIcon(["check", file], dir);
  assert.equal(code, 0);
  assert.match(stdout, /\[id\].*path#1/);
});

test("sicon check padding repro warns path#1 not path#2 only", async (t) => {
  const { dir, file } = copyFixture("bad-padding-repro.svg");
  t.after(() => rmIconTemp(dir));
  const { code, stdout } = await runIcon(["check", file], dir);
  assert.equal(code, 1);
  assert.match(stdout, /\[padding-zone\].*path#1/);
  assert.match(stdout, /\[out-of-grid\].*path#2/);
});

test("sicon check bad-linecap errors on inherited butt cap", async (t) => {
  const { dir, file } = copyFixture("bad-linecap.svg");
  t.after(() => rmIconTemp(dir));
  const { code, stdout } = await runIcon(["check", file], dir);
  assert.equal(code, 1);
  assert.match(stdout, /\[linecap\].*path#1/);
});

test("sicon check bad-linejoin errors on inherited miter join", async (t) => {
  const { dir, file } = copyFixture("bad-linejoin.svg");
  t.after(() => rmIconTemp(dir));
  const { code, stdout } = await runIcon(["check", file], dir);
  assert.equal(code, 1);
  assert.match(stdout, /\[linejoin\].*path#1/);
});

test("sicon check bad-class warns path#1", async (t) => {
  const { dir, file } = copyFixture("bad-class.svg");
  t.after(() => rmIconTemp(dir));
  const { code, stdout } = await runIcon(["check", file], dir);
  assert.equal(code, 0);
  assert.match(stdout, /\[class\].*path#1/);
});