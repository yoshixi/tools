import { PNG } from "pngjs";

export type Rgba = [number, number, number, number];

export function decodePng(buffer: Buffer): PNG {
  return PNG.sync.read(buffer);
}

export function pixelAt(png: PNG, x: number, y: number): Rgba {
  const px = Math.floor(x);
  const py = Math.floor(y);
  const i = (py * png.width + px) << 2;
  return [
    png.data[i] ?? 0,
    png.data[i + 1] ?? 0,
    png.data[i + 2] ?? 0,
    png.data[i + 3] ?? 0,
  ];
}

export function rgbNear(
  c: Rgba,
  r: number,
  g: number,
  b: number,
  tolerance = 48,
): boolean {
  return (
    Math.abs(c[0] - r) <= tolerance &&
    Math.abs(c[1] - g) <= tolerance &&
    Math.abs(c[2] - b) <= tolerance
  );
}

/** Grid coordinate → pixel inside an icon preview tile. */
export function gridToTilePixel(
  tile: { x: number; y: number; width: number; height: number },
  gx: number,
  gy: number,
  grid = 24,
): { x: number; y: number } {
  return {
    x: tile.x + (gx / grid) * tile.width,
    y: tile.y + (gy / grid) * tile.height,
  };
}

export function tileHasColor(
  png: PNG,
  tile: { x: number; y: number; width: number; height: number },
  r: number,
  g: number,
  b: number,
  tolerance = 48,
): boolean {
  for (let dy = 2; dy < tile.height - 2; dy++) {
    for (let dx = 2; dx < tile.width - 2; dx++) {
      if (rgbNear(pixelAt(png, tile.x + dx, tile.y + dy), r, g, b, tolerance)) {
        return true;
      }
    }
  }
  return false;
}

export function tileHasInk(
  png: PNG,
  tile: { x: number; y: number; width: number; height: number },
  bg: [number, number, number],
): boolean {
  for (let dy = 2; dy < tile.height - 2; dy++) {
    for (let dx = 2; dx < tile.width - 2; dx++) {
      const c = pixelAt(png, tile.x + dx, tile.y + dy);
      if (!rgbNear(c, bg[0], bg[1], bg[2], 8)) return true;
    }
  }
  return false;
}