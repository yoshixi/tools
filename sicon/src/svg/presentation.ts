const ROOT_PRESENTATION = [
  "fill",
  "stroke",
  "stroke-width",
  "stroke-linecap",
  "stroke-linejoin",
  "stroke-miterlimit",
  "opacity",
  "fill-opacity",
  "stroke-opacity",
] as const;

function escapeAttr(v: string): string {
  return v.replace(/&/g, "&amp;").replace(/"/g, "&quot;");
}

/** Root <svg> paint attrs for nested embed (Lucide puts stroke on root). */
export function rootPresentationAttrString(
  rootAttrs: Record<string, string>,
  fgColor: string,
): string {
  const bits: string[] = [];
  for (const key of ROOT_PRESENTATION) {
    let val = rootAttrs[key];
    if (val === undefined) continue;
    if (val.toLowerCase() === "currentcolor") val = fgColor;
    bits.push(`${key}="${escapeAttr(val)}"`);
  }
  return bits.join(" ");
}