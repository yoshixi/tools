/** Tabler's invisible full-viewBox helper — not part of the icon artwork. */
const TABLER_CLIP_RE =
  /<path\s[^>]*(?:stroke="none"[^>]*d="M0 0h24v24H0z"|d="M0 0h24v24H0z"[^>]*stroke="none")[^>]*\/?>\s*/gi;

export function stripVendorHelperPaths(svg: string): string {
  return svg.replace(TABLER_CLIP_RE, "");
}