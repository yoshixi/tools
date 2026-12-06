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
test("neighbour icons sit 88px apart so their labels do not touch", () => {
  const sheet = composeSheet({
    icons: [{ label: "house.svg", source: ICON }],
    neighbors: [
      { label: "settings.svg", source: ICON },
      { label: "star.svg", source: ICON },
    ],
    config: DEFAULT_ICON_CONFIG,
  });
  const n0 = sheet.tiles.find((t) => t.id === "with-0-n0")!;
  const n1 = sheet.tiles.find((t) => t.id === "with-0-n1")!;
  assert.equal(n1.x - n0.x, 88);
});

test("long neighbour labels are cut to 16 characters", () => {
  const svg = composeSheet({
    icons: [{ label: "house.svg", source: ICON }],
    neighbors: [{ label: "very-long-icon-name.svg", source: ICON }],
    config: DEFAULT_ICON_CONFIG,
  }).svg;
  assert.match(svg, />very-long-icon-…</);
});
