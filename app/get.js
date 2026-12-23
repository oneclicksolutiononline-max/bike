// Where a shared link leads: always to the newest signed file, whatever its name is.
import { jsonRes, logEvent } from "./user_api.js";

const RELEASES = "https://github.com/oneclicksolutiononline-max/bike/releases";
const FILES = `${RELEASES}/download/`;

/** The newest release as its own update.json describes it, kept for five minutes. */
async function newest() {
  const res = await fetch(`${RELEASES}/latest/download/update.json`, { cf: { cacheTtl: 300, cacheEverything: true } });
  if (!res.ok) throw new Error(`HTTP ${res.status}`);
  const m = await res.json(), small = (m.variants || []).find((v) => v.abi === "arm64-v8a");
  const one = (f) => (f && String(f.apkUrl).startsWith(FILES) ? { url: f.apkUrl, bytes: Number(f.sizeBytes) || null } : null);
  const all = one(m);
  if (!all) throw new Error("Not a release file");
  return { version: String(m.versionName), all, small: one(small) || all };
}

export async function handleGet(request, path) {
  if (request.method !== "GET" && request.method !== "HEAD") return new Response(null, { status: 405 });
  const all = new URL(request.url).searchParams.has("all");
  try {
    const now = await newest(), file = all ? now.all : now.small;
    if (path === "/get/info") return jsonRes({ ok: true, version: now.version, bytes: file.bytes }, 200, { "Cache-Control": "public, max-age=300" });
    return new Response(null, { status: 302, headers: { Location: file.url, "Cache-Control": "no-store" } });
  } catch (e) {
    logEvent("release_unread", { error: String(e?.message || e).slice(0, 120) });
    if (path === "/get/info") return jsonRes({ ok: false }, 502);
    return new Response(null, { status: 302, headers: { Location: `${RELEASES}/latest`, "Cache-Control": "no-store" } });
  }
}
