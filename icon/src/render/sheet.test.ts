import assert from "node:assert/strict";
import { test } from "node:test";
import { DEFAULT_ICON_CONFIG } from "../config.js";
import { composeSheet } from "./sheet.js";

const ICON = `<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
  <path d="M12 5v14M5 12h14" />
</svg>`;

test("composeSheetSvg is ~1000px wide and embeds labels", () => {
  const svg = composeSheet({
    icons: [{ label: "test.svg", source: ICON }],
    neighbors: [],
    config: DEFAULT_ICON_CONFIG,
  }).svg;
  assert.match(svg, /width="1000"/);
  assert.match(svg, /test\.svg/);
  assert.match(svg, /on light/);
  assert.match(svg, /on dark/);
  assert.match(svg, /#18181b/);
});