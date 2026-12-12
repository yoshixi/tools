import type { IconConfig } from "../config.js";
import { expectedViewBox } from "../config.js";

export function starterSvg(name: string, config: IconConfig): string {
  const vb = expectedViewBox(config);
  const g = config.grid;
  return `<!-- ${name} — edit paths; use stroke="currentColor" fill="none" -->
<svg xmlns="http://www.w3.org/2000/svg" width="${g}" height="${g}" viewBox="${vb}" fill="none" stroke="currentColor" stroke-width="${config.strokeWidth}" stroke-linecap="${config.linecap}" stroke-linejoin="${config.linejoin}">
  <path d="M12 5v14M5 12h14" />
</svg>
`;
}