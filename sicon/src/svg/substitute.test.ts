import assert from "node:assert/strict";
import { test } from "node:test";
import { substituteCurrentColor } from "./substitute.js";

test("substituteCurrentColor replaces stroke and fill tokens", () => {
  const s =
    '<path stroke="currentColor" fill="none"/> text currentColor';
  const out = substituteCurrentColor(s, "#111");
  assert.equal(out.includes("currentColor"), false);
  assert.ok(out.includes("#111"));
});