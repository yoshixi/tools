export type CliCommand =
  | "init"
  | "new"
  | "render"
  | "check"
  | "inspect"
  | "optimize"
  | "fork"
  | null;

export type CliArgs = {
  command: CliCommand;
  help: boolean;
  version: boolean;
  json: boolean;
  name: string | null;
  forkSpec: string | null;
  asName: string | null;
  dir: string | null;
  files: string[];
  output: string | null;
  withFiles: string[];
};

export function parseArgs(argv: readonly string[]): CliArgs {
  const args: CliArgs = {
    command: null,
    help: false,
    version: false,
    json: false,
    name: null,
    forkSpec: null,
    asName: null,
    dir: null,
    files: [],
    output: null,
    withFiles: [],
  };

  let i = 0;
  const cmds = new Set([
    "init",
    "new",
    "render",
    "check",
    "inspect",
    "optimize",
    "fork",
  ]);
  if (argv[0] && cmds.has(argv[0])) {
    args.command = argv[0] as CliCommand;
    i = 1;
  }

  for (; i < argv.length; i++) {
    const a = argv[i]!;
    if (a === "--help" || a === "-h") args.help = true;
    else if (a === "--version" || a === "-v") args.version = true;
    else if (a === "--json") args.json = true;
    else if (a === "--dir") {
      const v = argv[++i];
      if (!v) throw new Error("--dir requires a value");
      args.dir = v;
    } else if (a === "--out" || a === "-o") {
      const v = argv[++i];
      if (!v) throw new Error(`${a} requires a value`);
      args.output = v;
    } else if (a === "--as") {
      const v = argv[++i];
      if (!v) throw new Error("--as requires a value");
      args.asName = v;
    } else if (a === "--with") {
      const v = argv[++i];
      if (!v) throw new Error("--with requires a comma-separated list");
      args.withFiles = v.split(",").map((s) => s.trim()).filter(Boolean);
    } else if (a.startsWith("-")) {
      throw new Error(`unknown option: ${a}`);
    } else if (args.command === "new" && args.name === null) {
      args.name = a;
    } else if (args.command === "fork" && args.forkSpec === null) {
      args.forkSpec = a;
    } else {
      args.files.push(a);
    }
  }

  return args;
}