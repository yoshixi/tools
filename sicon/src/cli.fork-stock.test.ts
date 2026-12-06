import assert from "node:assert/strict";
import path from "node:path";
import { test } from "node:test";
import { runIcon } from "./test/cli-harness.js";
import { mkIconTemp, rmIconTemp } from "./test/temp-dir.js";

const STOCK = [
  { spec: "lucide/house", file: "house.svg" },
  { spec: "lucide/star", file: "star.svg" },
  { spec: "lucide/heart", file: "heart.svg" },
  { spec: "lucide/settings", file: "settings.svg" },
  { spec: "tabler/home", file: "home.svg" },
  { spec: "tabler/star", file: "star.svg" },
  { spec: "tabler/heart", file: "heart.svg" },
  { spec: "tabler/settings", file: "settings.svg" },
] as const;

for (const { spec, file } of STOCK) {
  test(`sicon fork ${spec} then check has zero findings`, async (t) => {
    const dir = mkIconTemp("sicon-stock-");
    t.after(() => rmIconTemp(dir));
    const fork = await runIcon(["fork", spec], dir);
    assert.equal(fork.code, 0, fork.stderr);
    const svgPath = path.join(dir, file);
    const { code, stdout, stderr } = await runIcon(["check", svgPath], dir);
    assert.equal(code, 0, stderr);
    assert.match(stdout, /ok — no issues/);
    assert.doesNotMatch(stdout, /\[(warn|error)\]/);
  });
}