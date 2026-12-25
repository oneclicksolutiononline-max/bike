// Whose mobile number it is, as UPI apps find out: the person's own SIM sends a message with a code
// to My Bike's number, and the network says who sent it. The phone that has that number hands over
// only messages that begin with MYBIKE (an app such as MacroDroid does it), with a key of its own.
// My Bike pays for no message, and the app needs no permission to read any.
import { checkRateLimit, errRes, jsonRes, logEvent, nowIso, safeJsonParse, timingSafeEq, toHex } from "./user_api.js";

export const WORD = "MYBIKE";
const FOR_MS = 10 * 60000, LETTERS = "ABCDEFGHJKMNPQRSTUVWXYZ23456789";
const hashOf = async (v) => toHex(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(`number|${v}`)));
/** Ten digits of an Indian mobile number, however it is written; null for anything else. */
export const mobileOf = (v) => { const d = String(v ?? "").replace(/\D/g, "").replace(/^0+/, "").replace(/^91(?=\d{10}$)/, ""); return /^[6-9]\d{9}$/.test(d) ? d : null; };

export async function numberSettings(DB) {
  const row = await DB.prepare("SELECT value FROM business_settings WHERE key = 'number'").first();
  return { on: false, to: null, key_hash: null, heard_at: null, ...safeJsonParse(row?.value, {}) };
}
const save = (DB, v) => DB.prepare("INSERT OR REPLACE INTO business_settings (key, value, updated_at) VALUES ('number', ?, ?)").bind(JSON.stringify(v), nowIso()).run();
export const provenOf = (DB, userId) => DB.prepare("SELECT number, proven_at FROM proven_numbers WHERE user_id = ?").bind(userId).first();

/** For the person: GET says how it stands, POST begins anew. */
export async function handleNumber(request, env, user, method) {
  const DB = env.DB, s = await numberSettings(DB), on = s.on && !!s.to && !!s.key_hash;
  if (method === "GET") {
    const have = await provenOf(DB, user.id), last = await DB.prepare("SELECT result, expires_at FROM number_checks WHERE user_id = ? ORDER BY created_at DESC LIMIT 1").bind(user.id).first();
    return jsonRes({ ok: true, on, number: have?.number ?? null, proven_at: have?.proven_at ?? null, last: last ? last.result ?? (last.expires_at > nowIso() ? "waiting" : "over") : null });
  }
  if (method !== "POST") return errRes("Not found", 404);
  if (!on) return errRes("Numbers cannot be checked right now.", 503);
  for (const [key, most, sec] of [[`number:${user.id}`, 6, 3600], ["number:all", 500, 86400]]) if (!(await checkRateLimit(env, key, most, sec)).allowed) return errRes("Too many tries. Wait a while.", 429);
  const code = [...crypto.getRandomValues(new Uint8Array(8))].map((b) => LETTERS[b % LETTERS.length]).join(""), now = nowIso();
  await DB.batch([
    DB.prepare("DELETE FROM number_checks WHERE expires_at < ? OR (user_id = ? AND result IS NULL)").bind(new Date(Date.now() - 864e5).toISOString(), user.id),
    DB.prepare("INSERT INTO number_checks (code, user_id, created_at, expires_at) VALUES (?, ?, ?, ?)").bind(code, user.id, now, new Date(Date.now() + FOR_MS).toISOString()),
  ]);
  return jsonRes({ ok: true, to: `+91${s.to}`, text: `${WORD} ${code}`, minutes: FOR_MS / 60000 });
}

/** POST /api/number/heard, from the phone with My Bike's number: {key, from, text}. */
export async function heardNumber(request, env, ip) {
  if (!(await checkRateLimit(env, `heard:${ip}`, 120, 900)).allowed) return errRes("Too many requests.", 429);
  const body = await request.json().catch(() => ({})), DB = env.DB, s = await numberSettings(DB);
  if (!s.key_hash || !timingSafeEq(await hashOf(String(body?.key || "")), s.key_hash)) return errRes("Not found", 404);
  await save(DB, { ...s, heard_at: nowIso() });
  const code = new RegExp(`^\\s*${WORD}\\s+([A-Z0-9]{8})\\b`, "i").exec(String(body.text || ""))?.[1]?.toUpperCase(), number = mobileOf(body.from);
  // What it was is not said back: that phone is somebody's daily one, not a part of My Bike.
  const done = jsonRes({ ok: true });
  if (!code) return done;
  const check = await DB.prepare("SELECT * FROM number_checks WHERE code = ? AND result IS NULL AND expires_at > ?").bind(code, nowIso()).first();
  if (!check) return done;
  const owner = number && (await DB.prepare("SELECT user_id FROM proven_numbers WHERE number = ?").bind(number).first());
  const result = !number ? "foreign" : owner && owner.user_id !== check.user_id ? "taken" : "proven", now = nowIso();
  const mark = DB.prepare("UPDATE number_checks SET result = ?, heard_at = ? WHERE code = ? AND result IS NULL").bind(result, now, code);
  await DB.batch(result !== "proven" ? [mark] : [mark,
    DB.prepare("DELETE FROM proven_numbers WHERE user_id = ?").bind(check.user_id),
    DB.prepare("INSERT INTO proven_numbers (number, user_id, proven_at) VALUES (?, ?, ?)").bind(number, check.user_id, now),
    DB.prepare("UPDATE users SET phone = ?, updated_at = ? WHERE id = ?").bind(`+91 ${number}`, now, check.user_id),
  ]);
  logEvent("number_checked", { result });
  return done;
}

/** For the Studio. The key is shown once and only its hash is kept. */
export async function adminNumber(DB, body, act) {
  const s = await numberSettings(DB);
  if (act === "key") {
    const key = toHex(crypto.getRandomValues(new Uint8Array(16)));
    await save(DB, { ...s, key_hash: await hashOf(key), heard_at: null });
    return jsonRes({ ok: true, key });
  }
  const to = body.to === undefined ? s.to : mobileOf(body.to), on = body.on === undefined ? s.on : body.on === true;
  if (body.to !== undefined && !to) return errRes("Enter a mobile number with 10 digits.");
  if (on && (!to || !s.key_hash)) return errRes("Enter the number and make a key first.");
  await save(DB, { ...s, to, on });
  return jsonRes({ ok: true });
}
export async function numberState(DB) {
  const { on, to, key_hash, heard_at } = await numberSettings(DB);
  const [{ n }] = (await DB.prepare("SELECT COUNT(*) AS n FROM proven_numbers").all()).results;
  return { on, to, has_key: !!key_hash, heard_at, proven: n };
}
