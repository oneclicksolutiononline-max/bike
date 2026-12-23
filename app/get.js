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

/** Every published version with how often its files were fetched, newest first. Kept for ten minutes. */
export async function releases() {
  const res = await fetch("https://api.github.com/repos/oneclicksolutiononline-max/bike/releases?per_page=30", { headers: { "User-Agent": "my-bike-studio", Accept: "application/vnd.github+json" }, cf: { cacheTtl: 600, cacheEverything: true } });
  if (!res.ok) throw new Error(`HTTP ${res.status}`);
  return (await res.json()).filter((r) => !r.draft).map((r) => ({
    version: String(r.tag_name).replace(/^v/, ""), at: r.published_at, test: !!r.prerelease, page: r.html_url,
    downloads: (r.assets || []).filter((a) => a.name.endsWith(".apk")).reduce((n, a) => n + a.download_count, 0),
    // The app itself asks for this file when it looks for an update.
    looked: (r.assets || []).find((a) => a.name === "update.json")?.download_count ?? 0,
    bytes: (r.assets || []).find((a) => /arm64\.apk$/.test(a.name))?.size ?? (r.assets || []).find((a) => a.name.endsWith(".apk"))?.size ?? null,
  }));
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
