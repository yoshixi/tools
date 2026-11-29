import fs from "node:fs";
import path from "node:path";

/**
 * Workspace root for a CLI invocation:
 * - a single directory argument becomes the workspace
 * - otherwise the process cwd is the workspace
 */
export function inferWorkspace(
  pathArgs: readonly string[],
  cwd = process.cwd(),
): string {
  if (pathArgs.length === 1) {
    const only = path.resolve(cwd, pathArgs[0]!);
    if (fs.existsSync(only) && fs.statSync(only).isDirectory()) {
      return only;
    }
  }
  return path.resolve(cwd);
}

/**
 * Whether `exo start` should refuse because nothing matched. A workspace
 * with no drawings yet is a normal start (drawings are made from the UI):
 * no path arguments, or one argument that is the workspace folder itself
 * (as a launchd service passes it). Files or globs that match nothing are a
 * mistake worth an error. Returns the message, or null to start.
 */
export function emptyStartError(
  pathArgs: readonly string[],
  matched: number,
  workspace: string,
  recursive: boolean,
  cwd = process.cwd(),
): string | null {
  if (matched > 0 || pathArgs.length === 0) return null;
  const onlyArg = pathArgs.length === 1 ? path.resolve(cwd, pathArgs[0]!) : null;
  if (onlyArg !== null && onlyArg === workspace && isDirectory(onlyArg)) return null;
  return recursive
    ? `no .excalidraw files found under ${workspace}`
    : `no .excalidraw files found under ${workspace} (try -R to search subdirectories)`;
}

function isDirectory(p: string): boolean {
  return fs.existsSync(p) && fs.statSync(p).isDirectory();
}
