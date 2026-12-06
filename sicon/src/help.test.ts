import assert from "node:assert/strict";
import { test } from "node:test";
import { helpText } from "./help.js";

test("help mentions agent workflow and render", () => {
  const h = helpText();
  assert.match(h, /sicon render/);
  assert.match(h, /fork lucide/);
  assert.match(h, /write → see → fix/);
  assert.match(h, /exit 0 even if check reports errors/);
  assert.match(h, /--json/);
});