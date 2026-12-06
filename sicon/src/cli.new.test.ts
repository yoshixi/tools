import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { test } from "node:test";
import { runIcon } from "./test/cli-harness.js";
import { mkIconTemp, rmIconTemp } from "./test/temp-dir.js";

test("sicon new creates a starter svg", async (t) => {
  const dir = mkIconTemp("sicon-new-");
  t.after(() => rmIconTemp(dir));
  const { code, stdout } = await runIcon(["new", "sparkle", "--dir", dir], dir);
  assert.equal(code, 0);
  const file = path.join(dir, "sparkle.svg");
  assert.equal(stdout.trim(), file);
  assert.match(fs.readFileSync(file, "utf8"), /viewBox="0 0 24 24"/);
});