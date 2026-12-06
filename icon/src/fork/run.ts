import { createRequire } from "node:module";
import fs from "node:fs";
import path from "node:path";
import { stripVendorHelperPaths } from "./strip.js";

const require = createRequire(import.meta.url);

export type ForkSet = "lucide" | "tabler";

export type ForkResult = {
  svgText: string;
  outName: string;
};

const ICON_NAME_RE = /^[a-z0-9-]+$/;

export function validateIconName(iconName: string): void {
  if (!ICON_NAME_RE.test(iconName)) {
    throw new Error(
      `invalid icon name "${iconName}" (use lowercase letters, digits, hyphens)`,
    );
  }
}

function packageRoot(packageName: string): string {
  const pkgPath = require.resolve(`${packageName}/package.json`);
  return path.dirname(pkgPath);
}

export function resolveForkSource(set: ForkSet, iconName: string): string {
  validateIconName(iconName);
  const pkg = set === "lucide" ? "lucide-static" : "@tabler/icons";
  const root = packageRoot(pkg);
  const rel =
    set === "lucide"
      ? path.join("icons", `${iconName}.svg`)
      : path.join("icons", "outline", `${iconName}.svg`);
  const filePath = path.join(root, rel);
  if (!fs.existsSync(filePath)) {
    throw new Error(`no such icon in ${set}: ${iconName}`);
  }
  return filePath;
}

export function readForkIcon(set: ForkSet, iconName: string): string {
  return fs.readFileSync(resolveForkSource(set, iconName), "utf8");
}

export function packageMeta(set: ForkSet): {
  packageName: string;
  version: string;
  license: string;
} {
  const pkgName = set === "lucide" ? "lucide-static" : "@tabler/icons";
  const pkgPath = require.resolve(`${pkgName}/package.json`);
  const pkg = JSON.parse(fs.readFileSync(pkgPath, "utf8")) as {
    version: string;
    license: string;
  };
  return {
    packageName: pkgName,
    version: pkg.version,
    license: pkg.license,
  };
}

/** SVGO keeps `<!--! ... -->` comments; mark fork attribution that way. */
export function forkLicenseComment(
  set: ForkSet,
  iconName: string,
  meta: { packageName: string; version: string; license: string },
): string {
  return `<!--! @icon-tool fork ${set}/${iconName} from ${meta.packageName}@${meta.version} (${meta.license}) -->\n`;
}

export function normalizeForkedSvg(stripped: string): string {
  const noClass = stripped.replace(/\sclass="[^"]*"/gi, "");
  return noClass.replace(/<svg([^>]*)>/is, (_m, attrs: string) => {
    const compact = attrs.replace(/\s+/g, " ").trim();
    return `<svg ${compact}>`;
  }).trim();
}

export function buildForkSvg(
  set: ForkSet,
  iconName: string,
  asName?: string,
): ForkResult {
  validateIconName(iconName);
  const raw = readForkIcon(set, iconName);
  const meta = packageMeta(set);
  const comment = forkLicenseComment(set, iconName, meta);
  const stripped = raw.replace(/<!--[\s\S]*?-->\s*/g, "");
  const cleaned = normalizeForkedSvg(stripVendorHelperPaths(stripped));
  const svgText = `${comment}${cleaned}\n`;
  const outName = asName ?? iconName;
  return { svgText, outName };
}