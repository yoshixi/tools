/** resvg does not resolve CSS currentColor; substitute before rasterizing. */
export function substituteCurrentColor(markup: string, color: string): string {
  return markup
    .replace(/currentColor/gi, color)
    .replace(/stroke:\s*currentcolor/gi, `stroke:${color}`);
}