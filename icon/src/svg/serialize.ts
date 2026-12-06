import type { SvgElement } from "./types.js";

export function attrsToString(attrs: Record<string, string>): string {
  return Object.entries(attrs)
    .map(([k, v]) => `${k}="${escapeAttr(v)}"`)
    .join(" ");
}

export function elementToMarkup(el: SvgElement): string {
  const attrs = attrsToString(el.attrs);
  if (el.children.length === 0) {
    return `<${el.tag} ${attrs} />`.replace(/ +\/>/, " />");
  }
  const kids = el.children.map(elementToMarkup).join("");
  return `<${el.tag} ${attrs}>${kids}</${el.tag}>`;
}

function escapeAttr(v: string): string {
  return v.replace(/&/g, "&amp;").replace(/"/g, "&quot;");
}