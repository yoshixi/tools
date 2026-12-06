import path from "node:path";
import { fileURLToPath } from "node:url";

/** `sicon/` — this file compiles to `dist/test/paths.js`. */
export const PKG_ROOT = path.resolve(
  path.dirname(fileURLToPath(import.meta.url)),
  "..",
  "..",
);

export const BIN_PATH = path.join(PKG_ROOT, "bin", "sicon.mjs");

export function fixture(name: string): string {
  return path.join(PKG_ROOT, "test", "fixtures", name);
}