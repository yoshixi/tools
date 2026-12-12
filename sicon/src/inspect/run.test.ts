import assert from "node:assert/strict";
import { test } from "node:test";
import { formatInspectReport, inspectSvgText } from "./run.js";

const HOUSE = `<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
  <path d="M15 21v-8a1 1 0 0 0-1-1h-4a1 1 0 0 0-1 1v8" />
  <path d="M3 10a2 2 0 0 1 .709-1.528l7-6a2 2 0 0 1 2.582 0l7 6A2 2 0 0 1 21 10v9a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z" />
</svg>`;

test("inspect reports path bboxes and overall", () => {
  const report = inspectSvgText(HOUSE);
  assert.equal(report.shapes.length, 2);
  assert.ok(report.overall);
  const text = formatInspectReport(report);
  assert.match(text, /path#1 bbox/);
  assert.match(text, /overall bbox/);
});