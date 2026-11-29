import type { IncomingHttpHeaders } from "node:http";

const LOOPBACK = new Set(["127.0.0.1", "::1", "::ffff:127.0.0.1"]);

/**
 * Whether native file dialogs make sense for this request: they open on the
 * machine exo runs on, so only a browser on that same machine should get
 * them. A browser on another machine (for example through Tailscale Serve,
 * which forwards from loopback but adds its own headers) would see nothing
 * while the dialog waits on the server's screen.
 */
export function canUseNativeDialogs(
  remoteAddress: string | undefined,
  headers: IncomingHttpHeaders,
): boolean {
  if (!remoteAddress || !LOOPBACK.has(remoteAddress)) return false;
  if (headers["tailscale-user-login"] !== undefined) return false;
  const forwarded = headers["x-forwarded-for"];
  if (forwarded !== undefined) {
    const hops = (Array.isArray(forwarded) ? forwarded.join(",") : forwarded)
      .split(",")
      .map((h) => h.trim())
      .filter(Boolean);
    if (hops.some((h) => !LOOPBACK.has(h))) return false;
  }
  return true;
}
