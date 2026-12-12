import assert from "node:assert/strict";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { test } from "node:test";
import {
  DEFAULT_ICON_CONFIG,
  findConfigPath,
  loadConfigForSvgFile,
  loadConfigFromDir,
  parseConfigJson,
} from "./config.js";

test("parseConfigJson merges defaults", () => {
  const cfg = parseConfigJson('{"grid": 32}');
  assert.equal(cfg.grid, 32);
  assert.equal(cfg.strokeWidth, DEFAULT_ICON_CONFIG.strokeWidth);
});

test("findConfigPath walks upward", () => {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), "icon-cfg-"));
  const nested = path.join(root, "a", "b");
  fs.mkdirSync(nested, { recursive: true });
  const cfgPath = path.join(root, "sicon.config.json");
  fs.writeFileSync(cfgPath, "{}");
  assert.equal(findConfigPath(nested), cfgPath);
  assert.equal(loadConfigFromDir(nested).grid, 24);
  fs.rmSync(root, { recursive: true });
});

test("loadConfigForSvgFile walks from file directory", () => {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), "icon-cfgfile-"));
  const sub = path.join(root, "sub");
  fs.mkdirSync(sub);
  fs.writeFileSync(path.join(sub, "sicon.config.json"), '{"strokeWidth":3}');
  const svg = path.join(sub, "x.svg");
  fs.writeFileSync(svg, "<svg/>");
  assert.equal(loadConfigForSvgFile(svg).strokeWidth, 3);
  fs.rmSync(root, { recursive: true });
});