import type { ParsedIcon, SvgElement } from "./types.js";

const VOID_TAGS = new Set([
  "path",
  "circle",
  "rect",
  "ellipse",
  "line",
  "polyline",
  "polygon",
  "image",
]);

/** Strip XML / HTML comments so tag parsing does not see comment bodies. */
export function stripComments(svg: string): string {
  return svg.replace(/<!--[\s\S]*?-->/g, "");
}

/**
 * Minimal SVG parser for icon-sized files: one root <svg>, nested groups allowed.
 * Not a full XML parser; sufficient for Lucide-style icons.
 */
export function parseSvg(source: string): ParsedIcon {
  const cleaned = stripComments(source).trim();
  // Re-use cleaned text for parse failures vs attribute checks.
  const rootMatch = /^<svg\s+([\s\S]*?)>\s*([\s\S]*?)\s*<\/svg>\s*$/i.exec(
    cleaned,
  );
  if (!rootMatch) {
    throw new Error("expected a single root <svg> element");
  }
  const rootAttrs = parseAttrs(rootMatch[1]!);
  const inner = rootMatch[2]!.trim();
  const tree = parseFragment(inner);
  const shapes = collectShapes(tree, rootPaintAttrs(rootAttrs));
  return { rootAttrs, tree, shapes, innerMarkup: inner, source };
}

const FORBIDDEN_TAGS = new Set(["image", "style", "script"]);

/** Visit every element in document order; refs are `tag#n` per tag kind. */
export function walkElements(
  nodes: SvgElement[],
  visit: (el: SvgElement, ref: string) => void,
): void {
  const counts = new Map<string, number>();
  function walk(list: SvgElement[]): void {
    for (const el of list) {
      const n = (counts.get(el.tag) ?? 0) + 1;
      counts.set(el.tag, n);
      visit(el, `${el.tag}#${n}`);
      walk(el.children);
    }
  }
  walk(nodes);
}

export function findForbiddenElements(nodes: SvgElement[]): { ref: string; tag: string }[] {
  const found: { ref: string; tag: string }[] = [];
  walkElements(nodes, (el, ref) => {
    if (FORBIDDEN_TAGS.has(el.tag)) found.push({ ref, tag: el.tag });
  });
  return found;
}

function parseFragment(markup: string): SvgElement[] {
  const nodes: SvgElement[] = [];
  let i = 0;
  const len = markup.length;

  while (i < len) {
    while (i < len && /\s/.test(markup[i]!)) i++;
    if (i >= len) break;
    if (markup[i] !== "<") {
      const textEnd = markup.indexOf("<", i);
      const chunk = markup.slice(i, textEnd === -1 ? len : textEnd).trim();
      if (chunk) throw new Error(`unexpected text in SVG: ${chunk.slice(0, 40)}`);
      i = textEnd === -1 ? len : textEnd;
      continue;
    }

    const close = markup.indexOf(">", i);
    if (close === -1) throw new Error("unclosed tag");
    const tagChunk = markup.slice(i + 1, close);
    const selfClosing = /\/\s*$/.test(tagChunk);
    const innerTag = tagChunk.replace(/\/\s*$/, "").trim();
    const isClose = innerTag.startsWith("/");
    if (isClose) throw new Error(`unexpected closing tag in fragment: ${innerTag}`);

    const nameMatch = /^([a-zA-Z][\w:-]*)\s*/.exec(innerTag);
    if (!nameMatch) throw new Error(`bad tag: ${innerTag}`);
    const tag = nameMatch[1]!.toLowerCase();
    const attrPart = innerTag.slice(nameMatch[0].length);
    const attrs = parseAttrs(attrPart);

    if (selfClosing || VOID_TAGS.has(tag)) {
      nodes.push({ tag, attrs, children: [], siblingIndex: 0 });
      i = close + 1;
      continue;
    }

    const endPat = new RegExp(`</${tag}\\s*>`, "i");
    const rest = markup.slice(close + 1);
    const endMatch = endPat.exec(rest);
    if (!endMatch) throw new Error(`unclosed <${tag}>`);
    const childMarkup = rest.slice(0, endMatch.index);
    const children = parseFragment(childMarkup);
    nodes.push({ tag, attrs, children, siblingIndex: 0 });
    i = close + 1 + endMatch.index + endMatch[0].length;
  }

  return nodes;
}

function parseAttrs(attrString: string): Record<string, string> {
  const attrs: Record<string, string> = {};
  const re =
    /([a-zA-Z_:][\w:.-]*)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'>/]+))/g;
  let m: RegExpExecArray | null;
  while ((m = re.exec(attrString))) {
    const key = m[1]!.toLowerCase();
    attrs[key] = m[2] ?? m[3] ?? m[4] ?? "";
  }
  return attrs;
}

function collectShapes(
  nodes: SvgElement[],
  inherited: Record<string, string>,
): SvgElement[] {
  const out: SvgElement[] = [];
  const tagCounts = new Map<string, number>();

  function walk(list: SvgElement[], inh: Record<string, string>): void {
    for (const node of list) {
      const paintCtx = mergePaint(inh, node.attrs);
      if (node.tag === "g" || node.tag === "svg") {
        walk(node.children, paintCtx);
        continue;
      }
      const count = (tagCounts.get(node.tag) ?? 0) + 1;
      tagCounts.set(node.tag, count);
      out.push({
        ...node,
        attrs: inheritPaint(inh, node.attrs),
        siblingIndex: count,
      });
      if (node.children.length > 0) walk(node.children, paintCtx);
    }
  }

  walk(nodes, inherited);
  return out;
}

const PAINT_KEYS = [
  "stroke",
  "fill",
  "stroke-width",
  "stroke-linecap",
  "stroke-linejoin",
  "opacity",
  "fill-opacity",
  "stroke-opacity",
];

function rootPaintAttrs(attrs: Record<string, string>): Record<string, string> {
  const out: Record<string, string> = {};
  for (const k of PAINT_KEYS) {
    if (attrs[k] !== undefined) out[k] = attrs[k]!;
  }
  return out;
}

function mergePaint(
  parent: Record<string, string>,
  own: Record<string, string>,
): Record<string, string> {
  const merged = { ...parent };
  for (const k of PAINT_KEYS) {
    if (own[k] !== undefined) merged[k] = own[k]!;
  }
  return merged;
}

/** Shape attrs: keep geometry, inherit paint from ancestors. */
function inheritPaint(
  parent: Record<string, string>,
  own: Record<string, string>,
): Record<string, string> {
  const attrs = { ...own };
  for (const k of PAINT_KEYS) {
    if (attrs[k] === undefined && parent[k] !== undefined) {
      attrs[k] = parent[k]!;
    }
  }
  return attrs;
}

export function elementRef(el: SvgElement): string {
  return `${el.tag}#${el.siblingIndex}`;
}