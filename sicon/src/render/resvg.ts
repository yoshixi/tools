import { Resvg } from "@resvg/resvg-js";

export function svgToPng(svg: string): Uint8Array {
  const resvg = new Resvg(svg, {
    font: {
      loadSystemFonts: true,
      defaultFontFamily: "system-ui",
    },
  });
  const rendered = resvg.render();
  return rendered.asPng();
}