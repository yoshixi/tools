import assert from "node:assert/strict";
import fs from "node:fs";
import { test } from "node:test";
import { DEFAULT_ICON_CONFIG } from "../config.js";
import { fixture } from "../test/paths.js";
import {
  decodePng,
  gridToTilePixel,
  pixelAt,
  rgbNear,
  tileHasColor,
  tileHasInk,
} from "./png-pixels.js";
import { composeSheet } from "./sheet.js";
import { svgToPng } from "./resvg.js";

const HOUSE = fs.readFileSync(fixture("lucide-house.svg"), "utf8");
const COMPARE_A = fs.readFileSync(fixture("compare-a.svg"), "utf8");
const COMPARE_B = fs.readFileSync(fixture("compare-b.svg"), "utf8");

function renderHouseSheet(extra?: Partial<Parameters<typeof composeSheet>[0]>) {
  return composeSheet({
    icons: [{ label: "house.svg", source: HOUSE }],
    neighbors: [],
    config: DEFAULT_ICON_CONFIG,
    ...extra,
  });
}

test("house 48px light tile shows hollow door and stroke ink", () => {
  const sheet = renderHouseSheet();
  const png = decodePng(Buffer.from(svgToPng(sheet.svg)));
  assert.equal(png.width, sheet.width);
  assert.ok(png.width >= 990 && png.width <= 1010);
  assert.equal(png.height, sheet.height);

  const tile = sheet.tiles.find((t) => t.id === "col0-light-48");
  assert.ok(tile);

  const door = gridToTilePixel(tile!, 12, 17);
  const doorPx = pixelAt(png, door.x, door.y);
  assert.ok(
    rgbNear(doorPx, 255, 255, 255),
    `door interior should be light bg, got ${doorPx}`,
  );

  assert.ok(
    tileHasColor(png, tile!, 0x18, 0x18, 0x1b),
    "light tile should include dark stroke pixels",
  );
});

test("house 48px dark tile uses light stroke color", () => {
  const sheet = renderHouseSheet();
  const png = decodePng(Buffer.from(svgToPng(sheet.svg)));
  const tile = sheet.tiles.find((t) => t.id === "col0-dark-48");
  assert.ok(tile);
  assert.ok(
    tileHasColor(png, tile!, 0xfa, 0xfa, 0xfa),
    "dark tile should include light stroke pixels",
  );
});

test("compare mode puts ink in both columns", () => {
  const sheet = composeSheet({
    icons: [
      { label: "a.svg", source: COMPARE_A },
      { label: "b.svg", source: COMPARE_B },
    ],
    neighbors: [],
    config: DEFAULT_ICON_CONFIG,
  });
  const png = decodePng(Buffer.from(svgToPng(sheet.svg)));
  const t0 = sheet.tiles.find((t) => t.id === "col0-light-48");
  const t1 = sheet.tiles.find((t) => t.id === "col1-light-48");
  assert.ok(t0 && t1);
  assert.ok(tileHasInk(png, t0, [255, 255, 255]));
  assert.ok(tileHasInk(png, t1, [255, 255, 255]));
});

test("with neighbours row has ink in neighbour tiles", () => {
  const sheet = composeSheet({
    icons: [{ label: "house.svg", source: HOUSE }],
    neighbors: [{ label: "dot.svg", source: COMPARE_A }],
    config: DEFAULT_ICON_CONFIG,
  });
  const png = decodePng(Buffer.from(svgToPng(sheet.svg)));
  const neighbor = sheet.tiles.find((t) => t.id === "with-0-n0");
  assert.ok(neighbor);
  assert.ok(tileHasInk(png, neighbor, [255, 255, 255]));
});