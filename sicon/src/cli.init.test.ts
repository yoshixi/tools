import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { test } from "node:test";
import { runIcon } from "./test/cli-harness.js";
import { mkIconTemp, rmIconTemp } from "./test/temp-dir.js";

test("sicon init writes sicon.config.json", async (t) => {
  const dir = mkIconTemp("sicon-init-");
  t.after(() => rmIconTemp(dir));
  const { code, stdout } = await runIcon(["init"], dir);
  assert.equal(code, 0);
  const cfg = path.join(dir, "sicon.config.json");
  assert.equal(fs.realpathSync(stdout.trim()), fs.realpathSync(cfg));
  assert.match(fs.readFileSync(cfg, "utf8"), /"grid": 24/);
});