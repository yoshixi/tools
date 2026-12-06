import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { test } from "node:test";
import { runIcon } from "./test/cli-harness.js";
import { mkIconTemp, rmIconTemp } from "./test/temp-dir.js";

test("icon optimize keeps viewBox stroke and fork license comment", async (t) => {
  const dir = mkIconTemp("icon-opt-");
  t.after(() => rmIconTemp(dir));
  const { code: fcode } = await runIcon(["fork", "lucide/house"], dir);
  assert.equal(fcode, 0);
  const file = path.join(dir, "house.svg");
  const { code, stderr, stdout } = await runIcon(["optimize", file], dir);
  assert.equal(code, 0);
  assert.equal(stderr, "");
  assert.equal(stdout.trim(), file);
  const out = fs.readFileSync(file, "utf8");
  assert.match(out, /viewBox="0 0 24 24"/);
  assert.match(out, /stroke="currentColor"/);
  assert.match(out, /<!--! @icon-tool fork lucide\/house/);
});