// Whose mobile number it is: the phone shows the numbers of its own SIMs, the person taps one, and
// this server keeps it. No message is sent, so it costs nothing. It keeps one free trial for each
// number; it is the word of the app, so nothing that has to be secret may rest on it.
import { checkRateLimit, errRes, jsonRes, nowIso, safeJsonParse } from "./user_api.js";

/** Ten digits of an Indian mobile number, however it is written; null for anything else. */
export const mobileOf = (v) => { const d = String(v ?? "").replace(/\D/g, "").replace(/^0+/, "").replace(/^91(?=\d{10}$)/, ""); return /^[6-9]\d{9}$/.test(d) ? d : null; };

export async function numberSettings(DB) {
  const row = await DB.prepare("SELECT value FROM business_settings WHERE key = 'number'").first();
  return { on: safeJsonParse(row?.value, {}).on === true };
}
export const provenOf = (DB, userId) => DB.prepare("SELECT number, proven_at FROM proven_numbers WHERE user_id = ?").bind(userId).first();

/** For the person: GET says how it stands, POST brings the number of the SIM. */
export async function handleNumber(request, env, user, method) {
  const DB = env.DB, { on } = await numberSettings(DB);
  if (method === "GET") return jsonRes({ ok: true, on, number: (await provenOf(DB, user.id))?.number ?? null });
  if (method !== "POST") return errRes("Not found", 404);
  if (!on) return errRes("Numbers cannot be checked right now.", 503);
  if (!(await checkRateLimit(env, `number:${user.id}`, 6, 3600)).allowed) return errRes("Too many tries. Wait a while.", 429);
  const number = mobileOf((await request.json().catch(() => null))?.number), now = nowIso();
  if (!number) return errRes("Only Indian mobile numbers can be checked.");
  // A number goes along with its SIM: whoever has it now, has it. Its free trial stays used.
  await DB.batch([
    DB.prepare("DELETE FROM proven_numbers WHERE user_id = ? OR number = ?").bind(user.id, number),
    DB.prepare("INSERT INTO proven_numbers (number, user_id, proven_at) VALUES (?, ?, ?)").bind(number, user.id, now),
    DB.prepare("UPDATE users SET phone = ?, updated_at = ? WHERE id = ?").bind(`+91 ${number}`, now, user.id),
  ]);
  return jsonRes({ ok: true, number });
}

/** For the Studio. */
export async function adminNumber(DB, body) {
  await DB.prepare("INSERT OR REPLACE INTO business_settings (key, value, updated_at) VALUES ('number', ?, ?)").bind(JSON.stringify({ on: body.on === true }), nowIso()).run();
  return jsonRes({ ok: true });
}
export const numberState = async (DB) => ({ ...(await numberSettings(DB)), proven: (await DB.prepare("SELECT COUNT(*) AS n FROM proven_numbers").first()).n });
