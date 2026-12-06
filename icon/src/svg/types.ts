export type BBox = {
  minX: number;
  minY: number;
  maxX: number;
  maxY: number;
};

export type SvgElement = {
  tag: string;
  attrs: Record<string, string>;
  children: SvgElement[];
  siblingIndex: number;
};

export type ParsedIcon = {
  rootAttrs: Record<string, string>;
  tree: SvgElement[];
  shapes: SvgElement[];
  innerMarkup: string;
  source: string;
};

export const SHAPE_TAGS = new Set([
  "path",
  "circle",
  "rect",
  "ellipse",
  "line",
  "polyline",
  "polygon",
]);