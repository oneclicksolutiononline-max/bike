// What people write to My Bike, and what the app says when it stopped working.
//
// A report is kept with the person's own records, so that they see it and its answer, and in the
// accounts database, where the admin reads it. A fault is counted by version and says what broke,
// never whose phone it was: whatever could name someone is taken out, on the phone and here again.
import { checkRateLimit, errRes, isEmail, jsonRes, logEvent, nowIso, safeJsonParse, toHex, uid } from "./user_api.js";

export const REPORT_SCHEMA = [
  `CREATE TABLE IF NOT EXISTS reports (id TEXT PRIMARY KEY, kind TEXT NOT NULL, text TEXT NOT NULL, photos_json TEXT NOT NULL DEFAULT '[]',
    created_at TEXT NOT NULL, answer TEXT, answered_at TEXT, read_at TEXT)`,
];
const KINDS = ["problem", "idea", "other"];
const words = (v, n) => String(v ?? "").replace(/\r/g, "").trim().slice(0, n);
const line = (v, n) => words(v, n).replace(/[^\p{L}\p{N} ()._+,/-]/gu, "");
const A_DAY = 20;

/** Something new for the admin: a line on the dashboard, and their open app hears of it. */
async function tellAdmin(env, id, level, text, about) {
  try {
    const r = await env.DB.prepare("INSERT OR IGNORE INTO admin_alerts (id, level, text, about_json, created_at) VALUES (?, ?, ?, ?, ?)").bind(id, level, text, JSON.stringify(about), nowIso()).run();
    const admin = r.meta.changes ? await env.DB.prepare("SELECT user_id FROM super_admin").first() : null;
    if (admin) await env.USERS.get(env.USERS.idFromName(admin.user_id)).fetch(new Request("https://bike-api/internal/admin-news", { method: "POST", headers: { "X-Internal-User": admin.user_id } }));
  } catch (e) {
    // It is saved all the same, and the admin sees it on the page.
    logEvent("admin_not_told", { error: String(e?.message || e).slice(0, 120) });
  }
}

// ---------- The person's side, under /api/feedback ----------
export class Reports {
  constructor(storage, env) {
    this.sql = storage.sql;
    this.env = env;
  }
  rows(query, ...args) { return this.sql.exec(query, ...args).toArray(); }
  /** Answers that have not been read, for the bell. */
  unread() {
    const [r] = this.rows("SELECT COUNT(*) AS n, MAX(answered_at) AS at FROM reports WHERE answer IS NOT NULL AND read_at IS NULL");
    return Number(r.n) ? { n: Number(r.n), id: `answer_${r.at}` } : null;
  }

  /** Returns the answer, and whether anything changed that open apps should hear of. */
  async owner(request, url, userId) {
    const what = `${request.method} ${url.pathname}`;
    if (what === "GET /api/feedback") {
      return jsonRes({ ok: true, reports: this.rows("SELECT * FROM reports ORDER BY created_at DESC LIMIT 100").map(({ photos_json, ...r }) => ({ ...r, photos: safeJsonParse(photos_json, []) })) });
    }
    if (what === "POST /api/feedback/read") {
      this.rows("UPDATE reports SET read_at = ? WHERE answer IS NOT NULL AND read_at IS NULL", nowIso());
      return jsonRes({ ok: true });
    }
    if (what !== "POST /api/feedback") return errRes("Not found", 404);
    const body = await request.json(), text = words(body.text, 4000), id = `rep_${line(body.client_id, 60).replace(/[^A-Za-z0-9-]/g, "") || crypto.randomUUID()}`;
    if (text.length < 3) return errRes("Write what is wrong or what you would like.");
    // Sent again because the answer got lost: it is there already.
    if (this.rows("SELECT 1 FROM reports WHERE id = ?", id).length) return jsonRes({ ok: true, id });
    if (this.rows("SELECT id FROM reports WHERE created_at > ?", new Date(Date.now() - 864e5).toISOString()).length >= A_DAY) return errRes("That is enough for today. Write again tomorrow.", 429);
    const known = (k) => typeof k === "string" && this.rows("SELECT 1 FROM media_files WHERE key = ?", k).length > 0;
    const photos = (Array.isArray(body.photos) ? body.photos : []).filter(known).slice(0, 4), kind = KINDS.includes(body.kind) ? body.kind : "other", at = nowIso();
    await this.env.DB.prepare("INSERT OR IGNORE INTO reports (id, user_id, kind, text, photos_json, app_version, device, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?)")
      .bind(id, userId, kind, text, JSON.stringify(photos), line(body.version, 30) || null, line(body.device, 80) || null, at).run();
    this.rows("INSERT INTO reports (id, kind, text, photos_json, created_at) VALUES (?, ?, ?, ?, ?)", id, kind, text, JSON.stringify(photos), at);
    await tellAdmin(this.env, `report:${id}`, "info", "Someone wrote to My Bike.", { name: "report", report: id });
    return jsonRes({ ok: true, id }, 201);
  }
  answered(id, answer) {
    this.rows("UPDATE reports SET answer = ?, answered_at = ?, read_at = NULL WHERE id = ?", answer, nowIso(), id);
  }
}

// ---------- From the website, without an account ----------
/** Cloudflare Turnstile: whether a person's browser made [token]. Without its key, as in tests, nothing is asked. */
async function isPerson(env, token, ip) {
  if (!env.TURNSTILE_SECRET) return true;
  if (typeof token !== "string" || !token || token.length > 2048) return false;
  try {
    const res = await fetch("https://challenges.cloudflare.com/turnstile/v0/siteverify", {
      method: "POST", headers: { "Content-Type": "application/json" }, signal: AbortSignal.timeout(8000),
      body: JSON.stringify({ secret: env.TURNSTILE_SECRET, response: token, remoteip: ip }),
    });
    const said = await res.json();
    if (!said.success) logEvent("contact_check", { codes: said["error-codes"] });
    return said.success === true && said.action === "contact";
  } catch {
    // The check itself is out of order. A message matters more, and the limits still hold.
    return true;
  }
}

export async function handleContact(request, env, ip) {
  const late = () => errRes("Too many messages. Try again later.", 429);
  if (!(await checkRateLimit(env, `contact:${ip}`, 5, 3600)).allowed) return late();
  const body = await request.json().catch(() => ({})), text = words(body.text, 4000), email = words(body.email, 120).toLowerCase();
  if (!isEmail(email)) return errRes("Enter a valid email address.");
  if (text.length < 3) return errRes("Write what is wrong or what you would like.");
  if (!(await isPerson(env, body.check, ip))) return errRes("The check against robots did not pass. Try again.", 403);
  // Counted after the check, so that robots cannot use up the day of everyone else.
  if (!(await checkRateLimit(env, "contact:all", 200, 86400)).allowed) return late();
  const id = uid("rep");
  await env.DB.prepare("INSERT INTO reports (id, kind, text, email, created_at) VALUES (?, 'web', ?, ?, ?)").bind(id, text, email, nowIso()).run();
  await tellAdmin(env, `report:${id}`, "info", "Someone wrote to My Bike.", { name: "report", report: id });
  return jsonRes({ ok: true }, 201);
}

// ---------- Faults of the app ----------
/** Addresses, places, long numbers and what stands in quotes can say something about a person. */
export const scrub = (text) => String(text ?? "")
  .replace(/[\w.+-]+@[\w-]+\.[\w.]+/g, "<email>")
  .replace(/\b(https?|content|file):\/\/[^\s)'"]+/gi, "<link>")
  .replace(/\/(data|storage|sdcard)\/[^\s:)'"]+/g, "<path>")
  .replace(/"[^"\n]{0,400}"|'[^'\n]{12,400}'/g, "<text>")
  .replace(/-?\d+\.\d{3,}/g, "<n>")
  .replace(/\b\+?\d[\d -]{6,}\d\b/g, "<n>");
const FAULTS = ["dart", "android", "native", "stuck"];

export async function handleErrors(request, env, ip) {
  if (!(await checkRateLimit(env, `fault:${ip}`, 30, 3600)).allowed) return errRes("Later.", 429);
  const body = await request.json().catch(() => ({})), at = nowIso();
  for (const f of (Array.isArray(body.faults) ? body.faults : []).slice(0, 10)) {
    const version = line(f?.version, 20), error = words(scrub(f?.error), 400);
    if (!/^\d+\.\d+\.\d+/.test(version) || !error || !FAULTS.includes(f.kind)) continue;
    const stack = words(scrub(f.stack), 5000), n = Math.min(50, Math.max(1, Math.round(Number(f.n)) || 1));
    // The same fault has the same kind, words and first lines, whatever numbers are in it.
    const same = `${f.kind}|${error.replace(/\d+/g, "#")}|${stack.split("\n").slice(0, 4).join("|").replace(/0x[0-9a-f]+|\d+/gi, "#")}`;
    const id = `${version}-${toHex(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(same))).slice(0, 16)}`;
    const known = await env.DB.prepare("SELECT closed_at FROM app_errors WHERE id = ?").bind(id).first();
    if (!known && !(await checkRateLimit(env, "fault:new", 100, 86400)).allowed) continue;
    await env.DB.prepare(`INSERT INTO app_errors (id, version, kind, error, stack, device, android, first_at, last_at, n) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?8, ?9)
      ON CONFLICT (id) DO UPDATE SET n = n + excluded.n, last_at = excluded.last_at, device = excluded.device, android = excluded.android, closed_at = NULL`)
      .bind(id, version, f.kind, error, stack || null, line(f.device, 80) || null, line(f.android, 20) || null, at, n).run();
    if (!known || known.closed_at) await tellAdmin(env, `fault:${id}:${known ? at.slice(0, 10) : "new"}`, "warning", `The app had a fault in version ${version}.`, { name: "fault", fault: id });
  }
  return jsonRes({ ok: true });
}

// ---------- The admin's side ----------
const all = async (DB, sql, ...args) => (await DB.prepare(sql).bind(...args).all()).results || [];
export async function adminReports(env, method, p, url, body) {
  const DB = env.DB, [what, id, act, n] = p;
  if (what === "reports" && method === "GET" && !id) {
    const closed = url.searchParams.get("state") === "closed", page = Math.max(0, Number(url.searchParams.get("page")) || 0);
    const list = await all(DB, `SELECT r.*, u.first_name, u.surname, u.email AS account FROM reports r LEFT JOIN users u ON u.id = r.user_id WHERE r.closed_at IS ${closed ? "NOT " : ""}NULL ORDER BY r.created_at DESC LIMIT 31 OFFSET ?`, page * 30);
    await DB.prepare("UPDATE reports SET seen_at = ? WHERE seen_at IS NULL").bind(nowIso()).run();
    return jsonRes({ ok: true, more: list.length > 30, reports: list.slice(0, 30).map(({ photos_json, first_name, surname, account, ...r }) => ({ ...r, photos: safeJsonParse(photos_json, []).length, name: [first_name, surname].filter(Boolean).join(" ") || account || r.email })) });
  }
  if (what === "reports" && id) {
    const r = await DB.prepare("SELECT * FROM reports WHERE id = ?").bind(id).first();
    if (!r) return errRes("Not found", 404);
    // Only what this person added to this report, nothing else of theirs.
    if (method === "GET" && act === "photo") {
      const key = safeJsonParse(r.photos_json, [])[Number(n)], file = key && r.user_id ? await env.MEDIA.get(`u/${r.user_id}/${key}`) : null;
      if (!file) return errRes("Not found", 404);
      const type = String(file.httpMetadata?.contentType || "");
      return new Response(file.body, { headers: { "Content-Type": /^image\/(jpeg|png|webp)$/.test(type) ? type : "application/octet-stream", "Cache-Control": "private, max-age=3600", "X-Content-Type-Options": "nosniff", "Content-Security-Policy": "default-src 'none'" } });
    }
    if (method === "POST" && act === "answer") {
      const answer = words(body.text, 2000);
      if (!answer) return errRes("Write an answer.");
      if (!r.user_id) return errRes("This came from the website. Answer it by email.", 409);
      const res = await env.USERS.get(env.USERS.idFromName(r.user_id)).fetch(new Request("https://bike-api/internal/report-answer", { method: "POST", headers: { "X-Internal-User": r.user_id, "Content-Type": "application/json" }, body: JSON.stringify({ id, answer }) }));
      if (!res.ok) return errRes("That did not work. Try again in a minute.", 503);
      await DB.prepare("UPDATE reports SET answer = ?, answered_at = ? WHERE id = ?").bind(answer, nowIso(), id).run();
      return jsonRes({ ok: true });
    }
    if (method === "POST" && act === "close") {
      await DB.prepare("UPDATE reports SET closed_at = ? WHERE id = ?").bind(body.open === true ? null : nowIso(), id).run();
      return jsonRes({ ok: true });
    }
  }
  if (what === "faults" && method === "GET") return jsonRes({ ok: true, faults: await all(DB, "SELECT * FROM app_errors WHERE closed_at IS NULL ORDER BY last_at DESC LIMIT 60") });
  if (what === "faults" && method === "POST" && act === "close") {
    await DB.prepare("UPDATE app_errors SET closed_at = ? WHERE id = ?").bind(nowIso(), id).run();
    return jsonRes({ ok: true });
  }
  return null;
}
export const waitingReports = async (DB) => ({
  reports: Number((await DB.prepare("SELECT COUNT(*) AS n FROM reports WHERE closed_at IS NULL AND answer IS NULL").first()).n),
  faults: Number((await DB.prepare("SELECT COUNT(*) AS n FROM app_errors WHERE closed_at IS NULL").first()).n),
});
