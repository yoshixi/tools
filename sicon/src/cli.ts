import fs from "node:fs";
import path from "node:path";
import { parseArgs } from "./args.js";
import { checkSvgText } from "./check/run.js";
import {
  formatFindings,
  hasErrors,
} from "./check/findings.js";
import {
  defaultConfigJson,
  loadConfigForSvgFile,
  loadConfigFromDir,
} from "./config.js";
import { buildForkSvg, validateIconName } from "./fork/run.js";
import { helpText } from "./help.js";
import {
  formatInspectReport,
  inspectSvgText,
} from "./inspect/run.js";
import { starterSvg } from "./new/run.js";
import { optimizeSvgText } from "./optimize/run.js";
import { composeSheet } from "./render/sheet.js";
import { svgToPng } from "./render/resvg.js";

const VERSION = "0.1.0";

async function main(): Promise<void> {
  const args = parseArgs(process.argv.slice(2));
  if (args.help || (!args.command && args.files.length === 0)) {
    console.log(helpText());
    return;
  }
  if (args.version) {
    console.log(VERSION);
    return;
  }

  if (!args.command) {
    console.log(helpText());
    return;
  }

  switch (args.command) {
    case "init":
      await runInit();
      break;
    case "new":
      await runNew(args);
      break;
    case "fork":
      await runFork(args);
      break;
    case "check":
      await runCheck(args);
      break;
    case "inspect":
      await runInspect(args);
      break;
    case "optimize":
      await runOptimize(args);
      break;
    case "render":
      await runRender(args);
      break;
    default:
      throw new Error(`unknown command: ${args.command}`);
  }
}

async function runInit(): Promise<void> {
  const target = path.join(process.cwd(), "sicon.config.json");
  if (fs.existsSync(target)) {
    throw new Error(`${target} already exists`);
  }
  fs.writeFileSync(target, defaultConfigJson());
  console.log(target);
}

async function runNew(args: ReturnType<typeof parseArgs>): Promise<void> {
  if (!args.name) throw new Error("usage: sicon new <name> [--dir <d>]");
  const dir = path.resolve(args.dir ?? process.cwd());
  const config = loadConfigFromDir(dir);
  fs.mkdirSync(dir, { recursive: true });
  const file = path.join(dir, `${args.name}.svg`);
  if (fs.existsSync(file)) throw new Error(`${file} already exists`);
  const svg = starterSvg(args.name, config);
  fs.writeFileSync(file, svg);
  console.log(file);
}

async function runFork(args: ReturnType<typeof parseArgs>): Promise<void> {
  if (!args.forkSpec) throw new Error("usage: sicon fork <lucide|tabler>/<name> [--as <newname>]");
  const m = /^(lucide|tabler)\/(.+)$/i.exec(args.forkSpec);
  if (!m) {
    throw new Error("fork spec must be lucide/name or tabler/name");
  }
  const set = m[1]!.toLowerCase() as "lucide" | "tabler";
  const iconName = m[2]!;
  validateIconName(iconName);
  let result;
  try {
    result = buildForkSvg(set, iconName, args.asName ?? undefined);
  } catch (e) {
    throw new Error(
      `fork failed for ${set}/${iconName}: ${e instanceof Error ? e.message : e}`,
    );
  }
  const out = path.join(process.cwd(), `${result.outName}.svg`);
  fs.writeFileSync(out, result.svgText);
  console.log(out);
}

async function runCheck(args: ReturnType<typeof parseArgs>): Promise<void> {
  if (args.files.length === 0) {
    throw new Error("usage: sicon check <file.svg> ... [--json]");
  }
  const reports: { file: string; findings: ReturnType<typeof checkSvgText> }[] =
    [];
  for (const file of args.files) {
    const resolved = path.resolve(file);
    const config = loadConfigForSvgFile(resolved);
    const source = fs.readFileSync(resolved, "utf8");
    reports.push({ file, findings: checkSvgText(source, config) });
  }

  if (args.json) {
    console.log(JSON.stringify(reports, null, 2));
  } else {
    for (const r of reports) {
      console.log(`${r.file}:`);
      console.log(formatFindings(r.findings));
    }
  }
  const failed = reports.some((r) => hasErrors(r.findings));
  if (failed) process.exitCode = 1;
}

async function runInspect(args: ReturnType<typeof parseArgs>): Promise<void> {
  const file = args.files[0];
  if (!file) throw new Error("usage: sicon inspect <file.svg> [--json]");
  const source = fs.readFileSync(path.resolve(file), "utf8");
  const report = inspectSvgText(source);
  if (args.json) {
    console.log(JSON.stringify(report, null, 2));
  } else {
    console.log(formatInspectReport(report));
  }
}

async function runOptimize(args: ReturnType<typeof parseArgs>): Promise<void> {
  if (args.files.length === 0) {
    throw new Error("usage: sicon optimize <file.svg> ... [--out <path>]");
  }
  if (args.files.length > 1 && args.output) {
    throw new Error("--out with multiple files is not supported");
  }
  for (const file of args.files) {
    const resolved = path.resolve(file);
    const source = fs.readFileSync(resolved, "utf8");
    const out = optimizeSvgText(source);
    const target = args.output ? path.resolve(args.output) : resolved;
    fs.writeFileSync(target, out);
    console.log(target);
  }
}

async function runRender(args: ReturnType<typeof parseArgs>): Promise<void> {
  if (args.files.length === 0) {
    throw new Error(
      "usage: sicon render <file.svg> [more ...] [--out <png>] [--with a,b]",
    );
  }
  const icons = args.files.map((f) => {
    const resolved = path.resolve(f);
    return {
      label: path.basename(resolved),
      source: fs.readFileSync(resolved, "utf8"),
    };
  });

  const neighbors = args.withFiles.map((f) => {
    const resolved = path.resolve(f);
    return {
      label: path.basename(resolved),
      source: fs.readFileSync(resolved, "utf8"),
    };
  });

  const sheetConfig = loadConfigForSvgFile(path.resolve(args.files[0]!));
  const sheet = composeSheet({ icons, neighbors, config: sheetConfig });
  const png = svgToPng(sheet.svg);

  const first = path.resolve(args.files[0]!);
  const defaultOut = path.join(
    path.dirname(first),
    `${path.basename(first, path.extname(first))}.preview.png`,
  );
  const outPath = path.resolve(args.output ?? defaultOut);
  fs.writeFileSync(outPath, png);

  const checks = args.files.map((file) => {
    const resolved = path.resolve(file);
    const source = fs.readFileSync(resolved, "utf8");
    return {
      file,
      findings: checkSvgText(source, loadConfigForSvgFile(resolved)),
    };
  });

  if (args.json) {
    console.log(
      JSON.stringify({
        png: outPath,
        width: sheet.width,
        height: sheet.height,
        tiles: sheet.tiles,
        checks,
      }),
    );
    return;
  }

  console.log(outPath);

  for (const { file, findings } of checks) {
    console.log(`${file}:`);
    console.log(formatFindings(findings));
  }
}

main().catch((err: unknown) => {
  console.error(err instanceof Error ? err.message : err);
  process.exit(1);
});