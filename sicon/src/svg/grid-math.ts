/** Tolerance for bbox/grid comparisons (path sampling noise). */
export const GRID_EPS = 1e-3;

export function gridGte(a: number, b: number): boolean {
  return a >= b - GRID_EPS;
}

export function gridLte(a: number, b: number): boolean {
  return a <= b + GRID_EPS;
}

export function gridLt(a: number, b: number): boolean {
  return a < b - GRID_EPS;
}

export function gridGt(a: number, b: number): boolean {
  return a > b + GRID_EPS;
}

export function roundGrid(n: number): number {
  return Math.round(n * 1000) / 1000;
}

export function roundBBox(b: {
  minX: number;
  minY: number;
  maxX: number;
  maxY: number;
}): { minX: number; minY: number; maxX: number; maxY: number } {
  return {
    minX: roundGrid(b.minX),
    minY: roundGrid(b.minY),
    maxX: roundGrid(b.maxX),
    maxY: roundGrid(b.maxY),
  };
}

const DENOISE_UNIT = 0.01;

/**
 * Collapse arc float residual (~2e-3) onto integers/half-integers without
 * moving real off-grid coords (e.g. 1.8 stays 1.8). Option (b) noise gate.
 */
export function denoiseCoord(n: number): number {
  const whole = Math.round(n);
  if (Math.abs(n - whole) <= DENOISE_UNIT) return whole;
  const half = Math.round(n * 2) / 2;
  if (Math.abs(n - half) <= DENOISE_UNIT) return half;
  return n;
}

export function denoiseBBox(b: {
  minX: number;
  minY: number;
  maxX: number;
  maxY: number;
}): { minX: number; minY: number; maxX: number; maxY: number } {
  return {
    minX: denoiseCoord(b.minX),
    minY: denoiseCoord(b.minY),
    maxX: denoiseCoord(b.maxX),
    maxY: denoiseCoord(b.maxY),
  };
}