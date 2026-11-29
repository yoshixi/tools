import assert from "node:assert/strict";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import test from "node:test";
import { emptyStartError, inferWorkspace } from "./workspace.js";

test("inferWorkspace uses a single directory argument as the workspace", () => {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), "exo-ws-"));
  const drawings = path.join(root, "exo-files");
  fs.mkdirSync(drawings);
  assert.equal(inferWorkspace(["exo-files"], root), drawings);
});

test("inferWorkspace falls back to cwd for file arguments", () => {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), "exo-ws-"));
  assert.equal(inferWorkspace(["a.excalidraw"], root), root);
});

test("inferWorkspace falls back to cwd when no paths are given", () => {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), "exo-ws-"));
  assert.equal(inferWorkspace([], root), root);
});

test("emptyStartError: when an empty start is fine and when it is a mistake", () => {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), "exo-ws-"));
  const empty = path.join(root, "logs");
  fs.mkdirSync(empty);
  const cases: { name: string; args: string[]; matched: number; workspace: string; recursive: boolean; refuse: boolean }[] = [
    { name: "a folder with no drawings yet, as the launchd service passes it", args: [empty], matched: 0, workspace: empty, recursive: true, refuse: false },
    { name: "the same folder given relative to cwd", args: ["logs"], matched: 0, workspace: empty, recursive: false, refuse: false },
    { name: "no arguments in an empty workspace", args: [], matched: 0, workspace: root, recursive: false, refuse: false },
    { name: "drawings found", args: [empty], matched: 2, workspace: empty, recursive: true, refuse: false },
    { name: "a file that does not exist", args: ["missing.excalidraw"], matched: 0, workspace: root, recursive: false, refuse: true },
    { name: "a glob that matches nothing", args: ["*.excalidraw", "b.excalidraw"], matched: 0, workspace: root, recursive: false, refuse: true },
    { name: "a folder that does not exist", args: ["nope"], matched: 0, workspace: root, recursive: true, refuse: true },
  ];
  for (const c of cases) {
    const msg = emptyStartError(c.args, c.matched, c.workspace, c.recursive, root);
    assert.equal(msg !== null, c.refuse, c.name);
  }
  assert.match(emptyStartError(["nope"], 0, root, false, root) ?? "", /try -R/, "the hint without -R");
});
