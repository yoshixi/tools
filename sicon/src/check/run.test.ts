import assert from "node:assert/strict";
import { test } from "node:test";
import { DEFAULT_ICON_CONFIG } from "../config.js";
import { hasErrors } from "./findings.js";
import { checkSvgText } from "./run.js";

const CFG = { ...DEFAULT_ICON_CONFIG };

const OK = `<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
  <path d="M12 5v14" />
</svg>`;

test("check passes a minimal valid icon", () => {
  const f = checkSvgText(OK, CFG);
  assert.equal(hasErrors(f), false);
});

test("viewbox rule errors on wrong grid", () => {
  const bad = OK.replace("0 0 24 24", "0 0 16 16");
  const f = checkSvgText(bad, CFG);
  assert.ok(f.some((x) => x.rule === "viewbox" && x.severity === "error"));
});

test("hard-coded color is an error", () => {
  const bad = OK.replace('stroke="currentColor"', 'stroke="#000"');
  const f = checkSvgText(bad, CFG);
  assert.ok(f.some((x) => x.rule === "hard-coded-color"));
});

test("forbidden image tag names element", () => {
  const bad = `${OK.replace("</svg>", '<image href="x.png" /></svg>')}`;
  const f = checkSvgText(bad, CFG);
  const hit = f.find((x) => x.rule === "forbidden-tag");
  assert.ok(hit);
  assert.equal(hit!.element, "image#1");
});

test("transform attribute is an error", () => {
  const bad = OK.replace(
    "<path",
    '<path transform="translate(1)"',
  );
  const f = checkSvgText(bad, CFG);
  assert.ok(f.some((x) => x.rule === "transform" && x.severity === "error"));
});

test("mixed stroke widths error", () => {
  const bad = `<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="currentColor">
  <path d="M12 5v14" stroke-width="2" />
  <path d="M5 12h14" stroke-width="1" />
</svg>`;
  const f = checkSvgText(bad, CFG);
  assert.ok(f.some((x) => x.rule === "stroke-width-mixed"));
});