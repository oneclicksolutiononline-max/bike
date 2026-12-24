// My Bike Studio on this computer, with the made-up people of make-app-samples.mjs. Nothing leaves it.
//   node app/test/studio-server.mjs [port]     then open the address it writes
import fs from "node:fs";
import http from "node:http";
import path from "node:path";
import { fileURLToPath } from "node:url";
import worker from "../worker.js";
import { made } from "./make-app-samples.mjs";
import { APP_DIR } from "./support.mjs";

const PUBLIC = path.join(APP_DIR, "public");
const TYPES = { ".html": "text/html; charset=utf-8", ".js": "text/javascript; charset=utf-8", ".css": "text/css; charset=utf-8", ".svg": "image/svg+xml", ".webp": "image/webp", ".woff2": "font/woff2", ".txt": "text/plain; charset=utf-8", ".tsv": "text/plain; charset=utf-8", ".webmanifest": "application/manifest+json" };
/** Files as Cloudflare serves them: "/studio" is studio.html. */
const assets = {
  async fetch(request) {
    const at = decodeURIComponent(new URL(request.url).pathname);
    for (const f of [at === "/" ? "/index.html" : at, `${at}.html`]) {
      const file = path.join(PUBLIC, path.normalize(f));
      if (file.startsWith(PUBLIC) && fs.existsSync(file) && fs.statSync(file).isFile()) return new Response(fs.readFileSync(file), { headers: { "Content-Type": TYPES[path.extname(file)] || "application/octet-stream", "Cache-Control": "no-store" } });
    }
    return new Response("Not found", { status: 404 });
  },
};
const RELEASES = JSON.stringify([["v3.9.0", "2026-12-23T07:38:39Z", 41, 61587422], ["v3.8.0", "2026-12-23T05:31:00Z", 6, 61433182], ["v3.7.0", "2026-12-22T21:04:00Z", 9, 60911002]].map(([tag_name, published_at, n, size]) => ({ tag_name, published_at, draft: false, prerelease: false, html_url: `https://github.com/oneclicksolutiononline-max/bike/releases/tag/${tag_name}`, assets: [{ name: `MyBike-${tag_name}-arm64.apk`, download_count: n, size }, { name: "update.json", download_count: n * 7, size: 3000 }] })));

export async function serve(port = 0) {
  const outside = globalThis.fetch;
  globalThis.fetch = (url, opt) => (String(url).startsWith("https://api.github.com/") ? Promise.resolve(new Response(RELEASES)) : outside(url, opt));
  const env = { ...made.env, ASSETS: assets };
  const asha = made.people[0], now = new Date().toISOString(), shot = "report/22222222-2222-4222-8222-222222222222.webp";
  await made.env.MEDIA.put(`u/${asha.id}/${shot}`, fs.readFileSync(path.join(PUBLIC, "mybike.webp")), { httpMetadata: { contentType: "image/webp" } });
  for (const [i, purpose, choice] of [[1, "account", "given"], [2, "location", "given"], [3, "ai", "taken_back"]]) await made.objectOf(asha.id).consents.add({ id: `seen-${i}-0000`, purpose, choice, version: "1", lang: "mr", at: now, phone_at: null, app_version: "3.18.0", device: "Pixel 7" });
  const write = made.accounts.prepare("INSERT OR IGNORE INTO reports (id, user_id, kind, text, photos_json, email, app_version, device, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)");
  write.run("rep_1", asha.id, "problem", "The map stays white when I open a trip.\nIt began after the last update.", JSON.stringify([shot]), null, "3.17.0", "Pixel 7", now);
  write.run("rep_2", null, "web", "How can I delete my account?", "[]", "someone@example.com", null, null, now);
  made.accounts.prepare("INSERT OR IGNORE INTO app_errors (id, version, kind, error, stack, device, android, first_at, last_at, n) VALUES ('3.17.0-a', '3.17.0', 'dart', 'TypeError: Null check operator used on a null value', '#0 HomeTab.build (package:my_bike/screens/home.dart:120:9)', 'Pixel 7', '15', ?, ?, 4)").run(now, now);
  const server = http.createServer(async (req, res) => {
    try {
      const url = new URL(req.url, `http://${req.headers.host}`);
      // Signs in as the admin, or as a customer, without a code; and gives the proof Google would.
      if (url.pathname === "/dev/login") { res.writeHead(302, { "Set-Cookie": `${url.searchParams.has("customer") ? made.people[0].cookie : made.cookie}; Path=/`, Location: url.searchParams.get("to") || "/studio" }); return res.end(); }
      if (url.pathname === "/dev/proof") return res.end(made.headers["X-Step-Up-Token"]);
      const chunks = [];
      for await (const c of req) chunks.push(c);
      const file = /^\/(api|get)\//.test(url.pathname) ? null : await assets.fetch(new Request(url));
      const out = file?.ok ? file : await worker.fetch(new Request(url, { method: req.method, headers: req.headers, body: chunks.length ? Buffer.concat(chunks) : undefined, redirect: "manual" }), env, {});
      const headers = Object.fromEntries(out.headers);
      // A cookie for https would not be kept by http.
      if (headers["set-cookie"]) headers["set-cookie"] = headers["set-cookie"].replace("; Secure", "");
      res.writeHead(out.status, headers);
      res.end(Buffer.from(await out.arrayBuffer()));
    } catch (e) {
      res.writeHead(500);
      res.end(String(e?.stack || e));
    }
  });
  await new Promise((ok) => server.listen(port, ok));
  return { env, server, url: `http://localhost:${server.address().port}`, close: () => server.close() };
}
if (process.argv[1] === fileURLToPath(import.meta.url)) console.log(`${(await serve(Number(process.argv[2]) || 8788)).url}/dev/login`);
