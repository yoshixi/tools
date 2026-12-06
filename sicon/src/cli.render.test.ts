import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { test } from "node:test";
import { decodePng, tileHasColor } from "./render/png-pixels.js";
import { fixture } from "./test/paths.js";
import { runIcon } from "./test/cli-harness.js";
import { mkIconTemp, rmIconTemp } from "./test/temp-dir.js";

test("sicon render writes png path stdout and prints check", async (t) => {
  const dir = mkIconTemp("sicon-rnd-");
  t.after(() => rmIconTemp(dir));
  const file = path.join(dir, "house.svg");
  fs.copyFileSync(fixture("lucide-house.svg"), file);
  const { code, stdout } = await runIcon(["render", file], dir);
  assert.equal(code, 0);
  const lines = stdout.trim().split("\n");
  const pngPath = lines[0]!;
  assert.equal(
    fs.realpathSync(pngPath),
    fs.realpathSync(path.join(dir, "house.preview.png")),
  );
  assert.match(stdout, /house\.svg:/);
  assert.doesNotMatch(stdout, /\[hard-coded-color\]/);
});

test("sicon render exits 0 when check would fail", async (t) => {
  const dir = mkIconTemp("sicon-rnd2-");
  t.after(() => rmIconTemp(dir));
  const file = path.join(dir, "bad.svg");
  fs.copyFileSync(fixture("bad-hard-color.svg"), file);
  const { code, stdout } = await runIcon(["render", file], dir);
  assert.equal(code, 0);
  assert.match(stdout, /\[hard-coded-color\]/);
});

test("sicon render --json decodes png with stroke ink in 48px light tile", async (t) => {
  const dir = mkIconTemp("sicon-rndj-");
  t.after(() => rmIconTemp(dir));
  const file = path.join(dir, "house.svg");
  fs.copyFileSync(fixture("lucide-house.svg"), file);
  const { code, stdout } = await runIcon(["render", file, "--json"], dir);
  assert.equal(code, 0);
  const data = JSON.parse(stdout) as {
    png: string;
    width: number;
    height: number;
    tiles: { id: string; x: number; y: number; width: number; height: number }[];
  };
  assert.ok(fs.existsSync(data.png));
  const png = decodePng(fs.readFileSync(data.png));
  assert.equal(png.width, data.width);
  const tile = data.tiles.find((x) => x.id === "col0-light-48");
  assert.ok(tile);
  assert.ok(
    tileHasColor(png, tile!, 0x18, 0x18, 0x1b),
    "CLI render PNG should match in-process stroke pixels",
  );
});