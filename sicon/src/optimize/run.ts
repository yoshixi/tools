import { optimize, type Config } from "svgo";

const SVGO_CONFIG = {
  multipass: true,
  floatPrecision: 3,
  plugins: [
    {
      name: "preset-default",
      params: {
        overrides: {
          convertShapeToPath: false,
          removeUnknownsAndDefaults: {
            keepStrokeAndFill: true,
          },
        },
      },
    },
    {
      name: "convertColors",
      params: {
        currentColor: true,
      },
    },
  ],
} as Config;

/** SVGO with pinned settings: keep viewBox and stroke icons. */
export function optimizeSvgText(source: string): string {
  const result = optimize(source, SVGO_CONFIG);
  if ("error" in result && result.error) {
    throw new Error(String(result.error));
  }
  return `${result.data.trim()}\n`;
}