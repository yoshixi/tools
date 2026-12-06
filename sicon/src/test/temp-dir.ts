import fs from "node:fs";
import os from "node:os";
import path from "node:path";

export function mkIconTemp(prefix: string): string {
  return fs.mkdtempSync(path.join(os.tmpdir(), prefix));
}

export function rmIconTemp(dir: string): void {
  fs.rmSync(dir, { recursive: true, force: true });
}