import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { test } from "node:test";
import { runIcon } from "./test/cli-harness.js";
import { mkIconTemp, rmIconTemp } from "./test/temp-dir.js";

test("sicon check uses config from the svg file directory, not cwd", async (t) => {
  const root = mkIconTemp("sicon-cfgroot-");
  t.after(() => rmIconTemp(root));
  const sub = path.join(root, "sub");
  fs.mkdirSync(sub);
  fs.writeFileSync(
    path.join(sub, "sicon.config.json"),
    JSON.stringify({
      grid: 24,
      padding: 1,
      strokeWidth: 1.5,
      linecap: "round",
      linejoin: "round",
    }),
  );
  const svg = path.join(sub, "h.svg");
  fs.writeFileSync(
    svg,
    `<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.5">
  <path d="M12 5v14" />
</svg>\n`,
  );

  const fromSub = await runIcon(["check", "h.svg"], sub);
  assert.equal(fromSub.code, 0, fromSub.stderr);
  assert.match(fromSub.stdout, /ok — no issues/);

  const fromParent = await runIcon(["check", "sub/h.svg"], root);
  assert.equal(fromParent.code, 0, fromParent.stderr);
  assert.match(fromParent.stdout, /ok — no issues/);
});