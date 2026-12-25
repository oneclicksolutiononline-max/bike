import test from "node:test";
import assert from "node:assert/strict";
import { createHash, createHmac } from "node:crypto";
import { mobileOf } from "../number.js";
import { quote } from "../plans.js";
import worker from "../worker.js";
import { signToken } from "../user_api.js";
import { callApi, newPerson, setupEnv } from "./support.mjs";

const SECRET = "test-secret-key-at-least-32-chars-long-012345", ADMIN = "boss@example.com";
async function setup() {
  const t = await setupEnv();
  t.env.ADMIN_ADDRESS = createHash("sha256").update(ADMIN).digest("hex");
  t.accounts.exec(`UPDATE users SET email = '${ADMIN}', google_sub = 'g-1', email_proven = 1 WHERE id = 'usr_owner'`);
  const cookie = `majhi_bike_session=${encodeURIComponent(await signToken({ role: "user", uid: "usr_owner", sv: 1, exp: 4e9 }, SECRET))}`;
  const proof = { "X-Step-Up-Token": await signToken({ scope: "credentials_write", by: "google", uid: "usr_owner", exp: 4e9 }, SECRET) };
  const boss = (m, p, body, headers = proof) => callApi(t.env, m, p, { cookie, body, headers });
  const person = async (email) => { const p = await newPerson(t, email); return { ...p, call: (m, path, body) => callApi(t.env, m, path, { cookie: p.cookie, body }) }; };
  const APP_SECRET = "0123456789abcdef0123456789abcdef";
  const hook = async (value, { secret = APP_SECRET, to = "919000000001" } = {}) => {
    const raw = JSON.stringify({ object: "whatsapp_business_account", entry: [{ id: "1", changes: [{ field: "messages", value: { messaging_product: "whatsapp", metadata: { display_phone_number: to, phone_number_id: "2" }, ...value } }] }] });
    const res = await worker.fetch(new Request("https://bike-api.test/api/whatsapp", { method: "POST", body: raw, headers: { "X-Hub-Signature-256": `sha256=${createHmac("sha256", secret).update(raw).digest("hex")}` } }), t.env);
    return res.status;
  };
  const heard = (from, text, { user, ...o } = {}) => hook({ contacts: [{ wa_id: from, user_id: user }], messages: [{ ...(from ? { from } : {}), ...(user ? { from_user_id: user } : {}), id: "m", type: "text", text: { body: text } }] }, o);
  return { ...t, boss, person, heard, hook, APP_SECRET };
}

test("a number is written in many ways and is one number", () => {
  for (const v of ["+919876543210", "919876543210", "09876543210", "98765 43210", "0091-98765-43210"]) assert.equal(mobileOf(v), "9876543210", v);
  assert.equal(mobileOf("9198765432"), "9198765432", "it may begin with 91");
  for (const v of ["VM-HDFCBK", "+14155550100", "12345", "", null, "5876543210"]) assert.equal(mobileOf(v), null, String(v));
});

test("a WhatsApp message proves the number, once, and only WhatsApp can say so", async () => {
  const s = await setup(), asha = await s.person("asha@example.com"), ravi = await s.person("ravi@example.com"), before = globalThis.fetch;
  assert.equal((await asha.call("POST", "/api/number", {})).status, 503, "not set up");
  assert.equal((await asha.call("GET", "/api/admin/number")).status, 404);
  assert.equal((await s.boss("PUT", "/api/admin/number", { to: "9000000001" }, {})).status, 403, "asks for Google first");
  assert.equal((await s.boss("PUT", "/api/admin/number", { to: "90000 00001" })).status, 200);
  assert.equal((await s.boss("PUT", "/api/admin/number", { on: true })).status, 400, "no key yet");
  try {
    globalThis.fetch = async (url, init) => { assert.equal(String(url), "https://graph.facebook.com/oauth/access_token"); return new Response("{}", { status: init.body.get("client_secret") === s.APP_SECRET ? 200 : 400 }); };
    assert.equal((await s.boss("PUT", "/api/integrations/whatsapp", { app_id: "123456789012", token: "f".repeat(32) })).status, 422);
    assert.equal((await s.boss("PUT", "/api/integrations/whatsapp", { app_id: "123456789012", token: s.APP_SECRET })).status, 200);
  } finally { globalThis.fetch = before; }
  assert.equal((await s.boss("PUT", "/api/admin/number", { on: true })).status, 200);
  const { verify, ...state } = (await s.boss("GET", "/api/admin/number")).json;
  assert.deepEqual([state.on, state.to, state.has_key, state.heard_at], [true, "9000000001", true, null]);
  assert.equal((await s.boss("GET", "/api/admin/number")).json.verify, verify, "stays the same");
  const hello = (token) => worker.fetch(new Request(`https://bike-api.test/api/whatsapp?hub.mode=subscribe&hub.verify_token=${token}&hub.challenge=1158201444`), s.env);
  assert.equal(await (await hello(verify)).text(), "1158201444");
  assert.equal((await hello("guess")).status, 404);

  const ask = async (p) => { const u = new URL((await p.call("POST", "/api/number", {})).json.url); assert.equal(u.origin + u.pathname, "https://wa.me/919000000001"); return u.searchParams.get("text"); };
  const how = async (p) => { const r = (await p.call("GET", "/api/number")).json; return [r.last, r.number]; };
  const a = await ask(asha);
  assert.match(a, /^MYBIKE [A-Z2-9]{8}$/);
  assert.equal(await s.heard("919876543210", a, { secret: "somebody else" }), 404);
  assert.equal(await s.heard("919876543210", a, { to: "919000000002" }), 200, "another number of the same business");
  assert.deepEqual(await how(asha), ["waiting", null]);
  assert.equal(await s.hook({ statuses: [{ id: "x", status: "read" }] }), 200);
  assert.equal(await s.heard("919876543210", "Hello, is this My Bike?"), 200);
  assert.equal(await s.heard("919876543210", `${a.toLowerCase()} `, { user: "IN.1001" }), 200);
  assert.deepEqual(await how(asha), ["proven", "9876543210"]);
  assert.equal((await asha.call("GET", "/api/profile")).json.profile.phone, "+91 9876543210");
  const seen = (await s.boss("GET", "/api/admin/number")).json;
  assert.ok(seen.heard_at && seen.proven === 1);

  await s.heard("919111111111", a);
  assert.deepEqual(await how(asha), ["proven", "9876543210"], "a code counts once");
  await s.heard("919876543210", await ask(ravi));
  assert.deepEqual(await how(ravi), ["taken", null]);
  // The same person, who hides the number by now.
  await s.heard(undefined, await ask(ravi), { user: "IN.1001" });
  assert.deepEqual(await how(ravi), ["taken", null]);
  await s.heard("12025550100", await ask(ravi));
  assert.deepEqual(await how(ravi), ["foreign", null]);
  const late = await ask(ravi);
  s.accounts.exec("UPDATE number_checks SET expires_at = '2020-01-01' WHERE result IS NULL");
  await s.heard("919222222222", late);
  assert.deepEqual(await how(ravi), ["over", null]);
  // Somebody without a visible number is still one person.
  await s.heard(undefined, await ask(ravi), { user: "IN.2002" });
  assert.deepEqual([...(await how(ravi)), (await ravi.call("GET", "/api/number")).json.proven], ["proven", null, true]);
  await s.heard("919333333333", await ask(asha), { user: "IN.1001" });
  assert.deepEqual(await how(asha), ["proven", "9333333333"], "an own new number takes the place of the old one");
  for (let i = 0; i < 6; i++) await ravi.call("POST", "/api/number", {});
  assert.equal((await ravi.call("POST", "/api/number", {})).status, 429);
});

test("one free trial for each number, also after the account was deleted", async () => {
  const s = await setup();
  s.accounts.exec("INSERT INTO plan_prices (id, plan_id, months, amount_paise, kind, version, starts_on, created_at, created_by) VALUES ('p1', 'basic', 1, 2500, 'normal', 1, '2020-01-01', '', 'x')");
  s.accounts.exec("UPDATE plans SET available = 1");
  s.accounts.exec(`INSERT OR REPLACE INTO business_settings (key, value, updated_at) VALUES ('trial', '{"on":true,"days":3,"plans":["basic"]}', '')`);
  const user = async (email) => { const p = await s.person(email); return s.accounts.prepare("SELECT * FROM users WHERE id = ?").get(p.id); };
  const a = await user("a@example.com"), b = await user("b@example.com"), want = { plan_id: "basic", months: 1 };
  assert.deepEqual([(await quote(s.env, a, want)).trial_days, (await quote(s.env, a, want)).needs_number], [3, undefined], "not asked for while it is off");
  s.accounts.exec(`INSERT INTO business_settings (key, value, updated_at) VALUES ('number', '{"on":true,"to":"9000000001"}', '')`);
  assert.equal((await quote(s.env, a, want)).needs_number, true);
  s.accounts.exec(`INSERT INTO proven_numbers (number, user_id, proven_at, wa_user) VALUES ('9876543210', '${a.id}', '', 'IN.7')`);
  const q = await quote(s.env, a, want);
  assert.deepEqual([q.trial_days, q.needs_number], [3, undefined]);
  const { markOf } = await import("../erase.js");
  s.accounts.prepare("INSERT INTO trial_marks (mark, started_at) VALUES (?, '')").run(await markOf(s.env, { number: "wa:IN.7" }));
  s.accounts.exec(`UPDATE proven_numbers SET user_id = '${b.id}'`);
  const again = await quote(s.env, b, want);
  assert.deepEqual([again.trial_days, again.needs_number, again.today_paise], [0, undefined, 2500], "it can still be bought");
});
