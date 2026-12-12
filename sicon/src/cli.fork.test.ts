import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { test } from "node:test";
import { runIcon } from "./test/cli-harness.js";
import { mkIconTemp, rmIconTemp } from "./test/temp-dir.js";

test("sicon fork lucide/house writes svg with license comment", async (t) => {
  const dir = mkIconTemp("sicon-fork-");
  t.after(() => rmIconTemp(dir));
  const { code, stdout } = await runIcon(["fork", "lucide/house"], dir);
  assert.equal(code, 0);
  const file = path.join(dir, "house.svg");
  assert.equal(fs.realpathSync(stdout.trim()), fs.realpathSync(file));
  const text = fs.readFileSync(file, "utf8");
  assert.match(text, /<!--! @sicon fork lucide\/house/);
  assert.match(text, /stroke="currentColor"/);
  assert.doesNotMatch(text, /M0 0h24v24H0z/);
});

test("sicon fork tabler/home resolves package files", async (t) => {
  const dir = mkIconTemp("sicon-fork-tabler-");
  t.after(() => rmIconTemp(dir));
  const { code, stdout } = await runIcon(["fork", "tabler/home"], dir);
  assert.equal(code, 0);
  const text = fs.readFileSync(stdout.trim(), "utf8");
  assert.doesNotMatch(text, /M0 0h24v24H0z/);
});

test("sicon fork reports missing icon", async (t) => {
  const dir = mkIconTemp("sicon-fork-miss-");
  t.after(() => rmIconTemp(dir));
  const { code, stderr } = await runIcon(
    ["fork", "lucide/not-a-real-icon-name-zzz"],
    dir,
  );
  assert.equal(code, 1);
  assert.match(stderr, /no such icon in lucide/);
});

test("sicon fork rejects bad icon name", async (t) => {
  const dir = mkIconTemp("sicon-fork-bad-");
  t.after(() => rmIconTemp(dir));
  const { code, stderr } = await runIcon(["fork", "lucide/UPPER"], dir);
  assert.equal(code, 1);
  assert.match(stderr, /invalid icon name/i);
});