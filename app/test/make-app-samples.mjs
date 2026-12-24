// Writes real answers of the server, about made-up people, for the tests of the app. Run it
// after changing what the admin or plan addresses give back:
//   node app/test/make-app-samples.mjs
import { createHash } from "node:crypto";
import fs from "node:fs";
import path from "node:path";
import { APP_DIR, callApi, newPerson, setupEnv } from "./support.mjs";
import { signToken, todayIst } from "../user_api.js";
import { addDays, daysOf } from "../costs.js";

const SECRET = "test-secret-key-at-least-32-chars-long-012345";
const subs = new Map();
globalThis.fetch = async (url, opt = {}) => {
  const u = new URL(url), body = opt.body ? JSON.parse(opt.body) : null, json = (s, b) => new Response(JSON.stringify(b), { status: s });
  if (!u.host.endsWith("cashfree.com")) throw new Error(u.host);
  const p = u.pathname.replace("/pg/subscriptions", "").split("/").filter(Boolean);
  if (!p.length) { subs.set(body.subscription_id, { status: "INITIALIZED", payments: [], next: null, body }); return json(200, { subscription_session_id: "s" }); }
  const s = subs.get(p[0]);
  if (!s) return json(404, { message: "not found" });
  return json(200, p[1] === "payments" ? s.payments : { subscription_status: s.status, next_schedule_date: s.next });
};
const t = await setupEnv(), { accounts, env } = t, today = todayIst();
env.ADMIN_ADDRESS = createHash("sha256").update("admin@example.com").digest("hex");
accounts.exec("UPDATE users SET email = 'admin@example.com', google_sub = 'g', email_proven = 1, first_name = 'Meera', surname = 'Kulkarni', phone = '9876543210', created_at = '2026-10-02T06:00:00.000Z' WHERE legacy = 1");
const cookie = `majhi_bike_session=${encodeURIComponent(await signToken({ role: "user", uid: "usr_owner", sv: 1, exp: 4e9 }, SECRET))}`;
const headers = { "X-Step-Up-Token": await signToken({ scope: "credentials_write", by: "google", uid: "usr_owner", exp: 4e9 }, SECRET) };
const boss = async (m, p, body) => { const r = await callApi(env, m, p, { cookie, headers, body }); if (r.status >= 300) throw new Error(`${m} ${p}: ${r.text}`); return r.json; };
const people = [];
for (const [i, n] of ["Asha", "Ravi", "Sana", "Vikram"].entries()) people.push(await newPerson(t, `${n.toLowerCase()}@example.com`, n).then((p) => (accounts.prepare("UPDATE users SET created_at = ? WHERE id = ?").run(new Date(Date.now() - (i + 1) * 5 * 864e5).toISOString(), p.id), p)));

await boss("PUT", "/api/integrations/cashfree", { client_id: "test-client-0001", client_secret: "made-up", mode: "live" });
let paise = 9900;
for (const plan_id of ["basic", "plus", "premium"]) for (const months of [1, 3, 6, 12]) await boss("POST", "/api/admin/prices", { plan_id, months, amount_paise: (paise += 3000) });
await boss("POST", "/api/admin/prices", { plan_id: "plus", months: 12, amount_paise: 29900, kind: "offer", ends_on: addDays(today, 20) });
const words = { basic: ["For one bike and its papers", ["Petrol, bills and income", "Trips with routes"]], plus: ["For riding every day", ["Everything in Basic", "Directions while riding", "Sufi answers your questions"]], premium: ["Everything My Bike can do", ["Everything in Plus", "As many bikes as you have"]] };
for (const [id, [description, benefits]] of Object.entries(words)) await boss("PUT", `/api/admin/plans/${id}`, { description, benefits, available: true });
await boss("PUT", "/api/admin/settings/plans", { open: true, enforced: true });
await boss("PUT", "/api/admin/settings/trial", { on: true, days: 14, plans: ["plus", "premium"] });
await boss("PUT", "/api/admin/settings/features", {
  none: { bikes: { on: true, limit: 1 }, sufi: { on: false }, navigation: { on: false }, ocr: { on: false }, maps3d: { on: false }, excel: { on: false } },
  basic: { bikes: { on: true, limit: 1 }, sufi: { on: true, limit: 5 }, navigation: { on: false }, ocr: { on: true, limit: 10 }, maps3d: { on: false } }, plus: { bikes: { on: true, limit: 3 }, sufi: { on: true, limit: 20 }, ocr: { on: true, limit: 60 } },
});
await boss("POST", "/api/admin/rates", { currency: "USD", effective_from: "2026-10-01", inr_e4: 900000 });
await boss("PUT", "/api/admin/settings/budgets", { month_paise: 300000, ai_month_paise: 150000, maps_month_paise: 50000, storage_mb: 2000 });
await boss("POST", "/api/admin/fixed", { service: "cloudflare", name: "Workers plan", amount_minor: 500, currency: "USD", every: "month", starts_on: "2026-10-01" });
await boss("POST", "/api/admin/fixed", { service: "domain", name: "Domain", amount_minor: 99900, currency: "INR", every: "year", starts_on: "2026-10-01" });
const first = `${addDays(`${today.slice(0, 7)}-01`, -1).slice(0, 7)}-01`;
let n = 7;
const any = (most) => (n = (n * 16807) % 2147483647) % most;
for (const day of daysOf(first, today)) {
  const use = { "claude.in:claude-opus-5-6": 40000 + any(90000), "claude.out:claude-opus-5-6": 4000 + any(16000), "claude.cache_read:claude-opus-5-6": any(200000), "google.routes": 150 + any(400), "google.places_text": any(200), "google.navigation": any(90), "google.geocode": any(40), "cf.worker.requests": 3000 + any(4000), "cf.do.requests": 3000 + any(4000), "cf.sql.read": 40000 + any(90000), "cf.sql.written": 900 + any(900), "cf.r2.a": any(60), "cf.r2.b": any(400), "cf.email": any(12), "ai.sufi": 8 + any(30), "ai.ocr": any(14), "google.map_loads": any(200) };
  for (const [m, u] of Object.entries(use)) accounts.prepare("INSERT INTO usage_total VALUES (?, ?, ?) ON CONFLICT DO UPDATE SET units = units + excluded.units").run(day, m, u);
  const k = daysOf(first, day).length;
  accounts.prepare("INSERT OR REPLACE INTO storage_daily (day, db_bytes, media_bytes, d1_bytes, people) VALUES (?, ?, ?, ?, 5)").run(day, 4e6 + k * 9e4, 3e7 + k * 2.1e6, 6e5 + k * 2e3);
}
for (const [i, p] of [...people, { id: "usr_owner" }].entries()) {
  for (const [m, u] of [["ai.sufi", 40 + i * 9], ["claude.in:claude-opus-5-6", 200000 + i * 120000], ["claude.out:claude-opus-5-6", 40000 + i * 9000], ["google.routes", 300 + i * 80]]) accounts.prepare("INSERT OR REPLACE INTO usage_user VALUES (?, ?, ?, ?)").run(today.slice(0, 7), p.id, m, u);
  accounts.prepare("INSERT OR REPLACE INTO user_storage VALUES (?, ?, ?, ?, ?, '')").run(p.id, 9e5 + i * 2e5, 1.4e7 + i * 4e6, 20 + i * 6, JSON.stringify({ bill: 6e6, document: 4e6, bike: 2e6, gps_points: 15e5, routes: 4e5 }));
  accounts.prepare("UPDATE users SET last_seen_day = ? WHERE id = ?").run(addDays(today, -i), p.id);
}
await boss("POST", "/api/admin/bills", { service: "claude", kind: "invoice", amount_minor: 2210, tax_minor: 398, currency: "USD", period_from: first, period_to: addDays(`${today.slice(0, 7)}-01`, -1), reference: "INV-2041" });
await boss("POST", "/api/admin/bills", { service: "cloudflare", kind: "invoice", amount_minor: 900, currency: "USD", period_from: first, period_to: addDays(`${today.slice(0, 7)}-01`, -1), share_bps: 6000, reference: "CF-118" });
// Two paying, one on trial, one waiting for the bank.
let pay = 5000;
const buy = async (p, plan_id, months, then) => {
  const r = await callApi(env, "POST", "/api/plan/subscribe", { cookie: p.cookie, body: { plan_id, months, agreed: true, agree: (await callApi(env, "POST", "/api/plan/quote", { cookie: p.cookie, body: { plan_id, months } })).json.agree } }), s = subs.get(r.json.id);
  then(s, s.body.plan_details.plan_amount);
  await callApi(env, "POST", "/api/plan/check", { cookie: p.cookie, body: { id: r.json.id } });
};
const paid = (rs, type, days) => ({ cf_payment_id: String(++pay), payment_type: type, payment_amount: rs, payment_status: "SUCCESS", payment_initiated_date: new Date(Date.now() - days * 864e5).toISOString() });
await boss("PUT", "/api/admin/settings/trial", { on: false });
await buy(people[0], "plus", 3, (s, rs) => { s.status = "ACTIVE"; s.next = new Date(Date.now() + 78 * 864e5).toISOString(); s.payments.push(paid(rs, "AUTH", 12)); });
await buy(people[1], "premium", 1, (s, rs) => { s.status = "ACTIVE"; s.next = new Date(Date.now() + 9 * 864e5).toISOString(); s.payments.push(paid(rs, "AUTH", 21)); });
await boss("PUT", "/api/admin/settings/trial", { on: true });
await buy(people[2], "plus", 1, (s) => { s.status = "ACTIVE"; s.next = new Date(Date.now() + 14 * 864e5).toISOString(); s.payments.push({ ...paid(1, "AUTH", 0) }); });
const quote = await callApi(env, "POST", "/api/plan/quote", { cookie: people[3].cookie, body: { plan_id: "premium", months: 6 } });
const buying = (await callApi(env, "GET", "/api/plan", { cookie: people[3].cookie })).json;
await t.alarms();
// Growing evenly up to what everyone has now.
const [now] = accounts.prepare("SELECT SUM(db_bytes) AS db, SUM(media_bytes) AS media FROM user_storage").all(), span = daysOf(first, today);
span.forEach((day, i) => accounts.prepare("UPDATE storage_daily SET db_bytes = ?, media_bytes = ?, d1_bytes = 640000 WHERE day = ?").run(Math.round(now.db * (.6 + .4 * i / (span.length - 1))), Math.round(now.media * (.5 + .5 * i / (span.length - 1))), day));
await env.MEDIA.put("u/usr_gone/bill/0b6f3a52-7c1d-4c0e-9a55-1f2e3d4c5b6a.jpg", new Uint8Array(240000));
env.MEDIA._age("u/usr_gone/bill/0b6f3a52-7c1d-4c0e-9a55-1f2e3d4c5b6a.jpg", new Date(Date.now() - 9 * 864e5));
await boss("POST", "/api/admin/strays/scan", {});
await boss("POST", `/api/admin/users/${people[3].id}/gift`, { plan_id: "basic", days: 30, reason: "Helped to test" });

/** Everything above, for whoever wants to look at it in a browser (studio-server.mjs). */
export const made = { ...t, cookie, headers, people };

const get = async (p, who = cookie) => (await callApi(env, "GET", p, { cookie: who })).json;
const out = {
  today, first,
  "/api/admin/money": await get(`/api/admin/money?from=${today.slice(0, 7)}-01&to=${today}`),
  "/api/admin/money#last": await get(`/api/admin/money?from=${first}&to=${addDays(`${today.slice(0, 7)}-01`, -1)}`),
  "/api/admin/users": await get("/api/admin/users"), "/api/admin/person": await get(`/api/admin/users/${people[0].id}`), "/api/admin/plans": await get("/api/admin/plans"), "/api/admin/payments": await get("/api/admin/payments"),
  "/api/admin/costs": await get("/api/admin/costs"), "/api/admin/storage": await get("/api/admin/storage"), "/api/admin/health": await get("/api/admin/health"), "/api/admin/audit": await get("/api/admin/audit"),
  "/api/integrations": await get("/api/integrations?all=1"),
  "plan paid": await get("/api/plan", people[0].cookie), "plan trial": await get("/api/plan", people[2].cookie), "plan none": buying, "/api/plan/quote": quote.json,
};
if (process.argv[1]?.endsWith("make-app-samples.mjs")) {
  fs.writeFileSync(path.join(APP_DIR, "../flutter_app/test/support/business.json"), JSON.stringify(out));
  console.log(Object.entries(out).map(([k, v]) => `${k} ${JSON.stringify(v).length}`).join("\n"));
  process.exit(0);
}
