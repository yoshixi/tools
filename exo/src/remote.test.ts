import assert from "node:assert/strict";
import test from "node:test";
import { canUseNativeDialogs } from "./remote.js";

test("canUseNativeDialogs: only a browser on the machine exo runs on", () => {
  const cases: { name: string; addr: string | undefined; headers: Record<string, string>; want: boolean }[] = [
    { name: "a browser on this Mac (IPv4)", addr: "127.0.0.1", headers: {}, want: true },
    { name: "a browser on this Mac (IPv6)", addr: "::1", headers: {}, want: true },
    { name: "a browser on this Mac (IPv4 in IPv6)", addr: "::ffff:127.0.0.1", headers: {}, want: true },
    { name: "the laptop through Tailscale Serve (loopback, with its header)", addr: "127.0.0.1", headers: { "tailscale-user-login": "me@example.com" }, want: false },
    { name: "a proxy that forwards another machine", addr: "127.0.0.1", headers: { "x-forwarded-for": "100.64.0.5" }, want: false },
    { name: "a proxy on this machine forwarding this machine", addr: "127.0.0.1", headers: { "x-forwarded-for": "127.0.0.1" }, want: true },
    { name: "exo bound to all interfaces, reached from the LAN", addr: "192.168.1.20", headers: {}, want: false },
    { name: "no address known", addr: undefined, headers: {}, want: false },
  ];
  for (const c of cases) {
    assert.equal(canUseNativeDialogs(c.addr, c.headers), c.want, c.name);
  }
});
