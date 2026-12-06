import assert from "node:assert/strict";
import { test } from "node:test";
import { runIcon } from "./test/cli-harness.js";

test("bare icon prints help and exits 0", async () => {
  const { code, stdout } = await runIcon([], process.cwd());
  assert.equal(code, 0);
  assert.match(stdout, /icon render/);
  assert.match(stdout, /write → see → fix/);
});

test("icon --help mentions render exit 0 during look step", async () => {
  const { code, stdout } = await runIcon(["--help"], process.cwd());
  assert.equal(code, 0);
  assert.match(stdout, /exit 0 even if check reports errors/);
});