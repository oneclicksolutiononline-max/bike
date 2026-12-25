// Whose mobile number it is: the person sends a code to My Bike's WhatsApp number, and WhatsApp
// tells this server who sent it. WhatsApp has proven the number itself, no phone of ours is in
// between, and what is received costs nothing. My Bike answers nothing there.
import { checkRateLimit, errRes, getIntegrationSecret, jsonRes, logEvent, nowIso, safeJsonParse, timingSafeEq, toHex } from "./user_api.js";

export const WORD = "MYBIKE";
const FOR_MS = 10 * 60000, LETTERS = "ABCDEFGHJKMNPQRSTUVWXYZ23456789";
/** Ten digits of an Indian mobile number, however it is written; null for anything else. */
export const mobileOf = (v) => { const d = String(v ?? "").replace(/\D/g, "").replace(/^0+/, "").replace(/^91(?=\d{10}$)/, ""); return /^[6-9]\d{9}$/.test(d) ? d : null; };

export async function numberSettings(DB) {
  const row = await DB.prepare("SELECT value FROM business_settings WHERE key = 'number'").first();
  return { on: false, to: null, verify: null, heard_at: null, ...safeJsonParse(row?.value, {}) };
}
const save = (DB, v) => DB.prepare("INSERT OR REPLACE INTO business_settings (key, value, updated_at) VALUES ('number', ?, ?)").bind(JSON.stringify(v), nowIso()).run();
/** What a free trial is remembered by, also when somebody hides the number later. */
export const namesOf = (p) => [...new Set([p.number, p.wa_user && `wa:${p.wa_user}`].filter(Boolean))];
export const provenOf = (DB, userId) => DB.prepare("SELECT number, wa_user, proven_at FROM proven_numbers WHERE user_id = ?").bind(userId).first();

/** For the person: GET says how it stands, POST begins anew. */
export async function handleNumber(request, env, user, method) {
  const DB = env.DB, s = await numberSettings(DB), on = s.on && !!s.to;
  if (method === "GET") {
    const have = await provenOf(DB, user.id), last = await DB.prepare("SELECT result, expires_at FROM number_checks WHERE user_id = ? ORDER BY created_at DESC LIMIT 1").bind(user.id).first();
    return jsonRes({ ok: true, on, number: have && !have.number.startsWith("wa:") ? have.number : null, proven: !!have, proven_at: have?.proven_at ?? null, last: last ? last.result ?? (last.expires_at > nowIso() ? "waiting" : "over") : null });
  }
  if (method !== "POST") return errRes("Not found", 404);
  if (!on) return errRes("Numbers cannot be checked right now.", 503);
  for (const [key, most, sec] of [[`number:${user.id}`, 6, 3600], ["number:all", 500, 86400]]) if (!(await checkRateLimit(env, key, most, sec)).allowed) return errRes("Too many tries. Wait a while.", 429);
  const code = [...crypto.getRandomValues(new Uint8Array(8))].map((b) => LETTERS[b % LETTERS.length]).join(""), now = nowIso();
  await DB.batch([
    DB.prepare("DELETE FROM number_checks WHERE expires_at < ? OR (user_id = ? AND result IS NULL)").bind(new Date(Date.now() - 864e5).toISOString(), user.id),
    DB.prepare("INSERT INTO number_checks (code, user_id, created_at, expires_at) VALUES (?, ?, ?, ?)").bind(code, user.id, now, new Date(Date.now() + FOR_MS).toISOString()),
  ]);
  return jsonRes({ ok: true, url: `https://wa.me/91${s.to}?text=${encodeURIComponent(`${WORD} ${code}`)}`, minutes: FOR_MS / 60000 });
}

const secretOf = async (env) => safeJsonParse((await getIntegrationSecret(env, "whatsapp")).key, {}).token || null;

/** What WhatsApp calls: once with GET to see that the address is ours, then with every message. */
export async function handleWhatsApp(request, env, url) {
  const DB = env.DB, s = await numberSettings(DB);
  if (request.method === "GET") {
    const fits = s.verify && url.searchParams.get("hub.mode") === "subscribe" && timingSafeEq(url.searchParams.get("hub.verify_token") || "", s.verify);
    return fits ? new Response(String(url.searchParams.get("hub.challenge") || "").slice(0, 200), { headers: { "Content-Type": "text/plain" } }) : errRes("Not found", 404);
  }
  const raw = await request.text(), secret = await secretOf(env), said = (request.headers.get("X-Hub-Signature-256") || "").replace(/^sha256=/, "");
  if (!secret || !said) return errRes("Not found", 404);
  const key = await crypto.subtle.importKey("raw", new TextEncoder().encode(secret), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  if (!timingSafeEq(toHex(await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(raw))), said)) return errRes("Not found", 404);
  const values = (safeJsonParse(raw, {}).entry || []).flatMap((e) => e?.changes || []).filter((c) => c?.field === "messages").map((c) => c.value || {});
  const mine = values.filter((v) => mobileOf(v.metadata?.display_phone_number) === s.to), list = mine.flatMap((v) => (v.messages || []).map((m) => ({ m, contact: v.contacts?.[0] })));
  if (list.length) await save(DB, { ...s, heard_at: nowIso() });
  // One call can bring several; what is not a code is neither kept nor answered.
  for (const { m, contact } of list.slice(0, 50)) await heard(DB, m.text?.body, m.from || contact?.wa_id, m.from_user_id || contact?.user_id);
  return jsonRes({ ok: true });
}

async function heard(DB, text, from, waUser) {
  const code = new RegExp(`^\\s*${WORD}\\s+([A-Z0-9]{8})\\b`, "i").exec(String(text || ""))?.[1]?.toUpperCase();
  if (!code) return;
  const check = await DB.prepare("SELECT * FROM number_checks WHERE code = ? AND result IS NULL AND expires_at > ?").bind(code, nowIso()).first();
  if (!check) return;
  const wa = /^[A-Za-z0-9._-]{4,140}$/.test(waUser || "") ? waUser : null, digits = /^\+?\d{8,15}$/.test(String(from || "")), mobile = digits ? mobileOf(from) : null;
  const number = mobile ?? (!digits && wa ? `wa:${wa}` : null);
  const owner = number && (await DB.prepare("SELECT user_id FROM proven_numbers WHERE (number = ?1 OR (?2 IS NOT NULL AND wa_user = ?2)) AND user_id <> ?3").bind(number, wa, check.user_id).first());
  const result = !number ? "foreign" : owner ? "taken" : "proven", now = nowIso();
  const mark = DB.prepare("UPDATE number_checks SET result = ?, heard_at = ? WHERE code = ? AND result IS NULL").bind(result, now, code);
  await DB.batch(result !== "proven" ? [mark] : [mark,
    DB.prepare("DELETE FROM proven_numbers WHERE user_id = ?").bind(check.user_id),
    DB.prepare("INSERT INTO proven_numbers (number, user_id, proven_at, wa_user) VALUES (?, ?, ?, ?)").bind(number, check.user_id, now, wa),
    ...(mobile ? [DB.prepare("UPDATE users SET phone = ?, updated_at = ? WHERE id = ?").bind(`+91 ${mobile}`, now, check.user_id)] : []),
  ]);
  logEvent("number_checked", { result, hidden: !mobile });
}

/** For the Studio. */
export async function adminNumber(env, body) {
  const DB = env.DB, s = await numberSettings(DB), to = body.to === undefined ? s.to : mobileOf(body.to), on = body.on === undefined ? s.on : body.on === true;
  if (body.to !== undefined && !to) return errRes("Enter a mobile number with 10 digits.");
  if (on && (!to || !(await secretOf(env)))) return errRes("Enter the number and the WhatsApp key first.");
  await save(DB, { ...s, to, on });
  return jsonRes({ ok: true });
}
export async function numberState(env) {
  const DB = env.DB, had = await numberSettings(DB);
  // Made up here once; it only says to WhatsApp that this address is ours.
  if (!had.verify) await save(DB, { ...had, verify: toHex(crypto.getRandomValues(new Uint8Array(12))) });
  const { on, to, verify, heard_at } = await numberSettings(DB);
  const [{ n }] = (await DB.prepare("SELECT COUNT(*) AS n FROM proven_numbers").all()).results;
  return { on, to, verify, has_key: !!(await secretOf(env)), heard_at, proven: n };
}
