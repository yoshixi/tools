import fs from "node:fs";
import path from "node:path";

export type IconConfig = {
  grid: number;
  padding: number;
  strokeWidth: number;
  linecap: "round" | "butt" | "square";
  linejoin: "round" | "miter" | "bevel";
};

export const DEFAULT_ICON_CONFIG: IconConfig = {
  grid: 24,
  padding: 1,
  strokeWidth: 2,
  linecap: "round",
  linejoin: "round",
};

const CONFIG_FILE = "sicon.config.json";

export function expectedViewBox(config: IconConfig): string {
  return `0 0 ${config.grid} ${config.grid}`;
}

export function findConfigPath(startDir: string): string | null {
  let dir = path.resolve(startDir);
  for (;;) {
    const candidate = path.join(dir, CONFIG_FILE);
    if (fs.existsSync(candidate)) return candidate;
    const parent = path.dirname(dir);
    if (parent === dir) return null;
    dir = parent;
  }
}

export function parseConfigJson(raw: string): IconConfig {
  const data: unknown = JSON.parse(raw);
  if (typeof data !== "object" || data === null) {
    throw new Error("sicon.config.json must be a JSON object");
  }
  const o = data as Record<string, unknown>;
  return {
    grid: numberField(o, "grid", DEFAULT_ICON_CONFIG.grid),
    padding: numberField(o, "padding", DEFAULT_ICON_CONFIG.padding),
    strokeWidth: numberField(o, "strokeWidth", DEFAULT_ICON_CONFIG.strokeWidth),
    linecap: capJoinField(o, "linecap", DEFAULT_ICON_CONFIG.linecap),
    linejoin: capJoinField(o, "linejoin", DEFAULT_ICON_CONFIG.linejoin),
  };
}

export function loadConfigFromDir(startDir: string): IconConfig {
  const configPath = findConfigPath(startDir);
  if (!configPath) return { ...DEFAULT_ICON_CONFIG };
  return parseConfigJson(fs.readFileSync(configPath, "utf8"));
}

export function loadConfigForSvgFile(svgFilePath: string): IconConfig {
  return loadConfigFromDir(path.dirname(path.resolve(svgFilePath)));
}

export function defaultConfigJson(): string {
  return `${JSON.stringify(DEFAULT_ICON_CONFIG, null, 2)}\n`;
}

function numberField(
  o: Record<string, unknown>,
  key: string,
  fallback: number,
): number {
  const v = o[key];
  if (v === undefined) return fallback;
  if (typeof v !== "number" || !Number.isFinite(v)) {
    throw new Error(`sicon.config.json: "${key}" must be a number`);
  }
  return v;
}

function capJoinField<T extends string>(
  o: Record<string, unknown>,
  key: string,
  fallback: T,
): T {
  const v = o[key];
  if (v === undefined) return fallback;
  if (typeof v !== "string") {
    throw new Error(`sicon.config.json: "${key}" must be a string`);
  }
  return v as T;
}