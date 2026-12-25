import test from "node:test";
import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { mobileOf } from "../number.js";
import { quote } from "../plans.js";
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
  const heard = (key, from, text) => callApi(t.env, "POST", "/api/number/heard", { body: { key, from, text } });
  return { ...t, boss, person, heard };
}

test("a number is written in many ways and is one number", () => {
  for (const v of ["+919876543210", "919876543210", "09876543210", "98765 43210", "0091-98765-43210"]) assert.equal(mobileOf(v), "9876543210", v);
  assert.equal(mobileOf("9198765432"), "9198765432", "it may begin with 91");
  for (const v of ["VM-HDFCBK", "+14155550100", "12345", "", null, "5876543210"]) assert.equal(mobileOf(v), null, String(v));
});

test("the message from the own SIM proves the number, once, and only with the key", async () => {
  const s = await setup(), asha = await s.person("asha@example.com"), ravi = await s.person("ravi@example.com");
  assert.equal((await asha.call("POST", "/api/number", {})).status, 503, "not set up");
  assert.equal((await asha.call("GET", "/api/admin/number")).status, 404);
  assert.equal((await s.boss("PUT", "/api/admin/number", { to: "9000000001" }, {})).status, 403, "asks for Google first");
  assert.equal((await s.boss("PUT", "/api/admin/number", { on: true })).status, 400);
  assert.equal((await s.boss("PUT", "/api/admin/number", { to: "90000 00001" })).status, 200);
  const { key } = (await s.boss("POST", "/api/admin/number/key", {})).json;
  assert.equal((await s.boss("PUT", "/api/admin/number", { on: true })).status, 200);
  const state = await s.boss("GET", "/api/admin/number");
  assert.deepEqual([state.json.on, state.json.to, state.json.has_key, state.json.heard_at], [true, "9000000001", true, null]);
  assert.ok(!state.text.includes(key) && !JSON.stringify(s.accounts.prepare("SELECT * FROM business_settings").all()).includes(key));

  const ask = async (p) => (await p.call("POST", "/api/number", {})).json;
  const a = await ask(asha);
  assert.deepEqual([a.to, /^MYBIKE [A-Z2-9]{8}$/.test(a.text)], ["+919000000001", true]);
  assert.equal((await s.heard("wrong", "+919876543210", a.text)).status, 404);
  assert.equal((await asha.call("GET", "/api/number")).json.last, "waiting");
  assert.equal((await s.heard(key, "VM-BANK", "Your OTP is 123456")).status, 200, "says nothing about what it was");
  assert.equal((await s.heard(key, "+919876543210", `${a.text.toLowerCase()} `)).status, 200);
  const now = (await asha.call("GET", "/api/number")).json;
  assert.deepEqual([now.number, now.last], ["9876543210", "proven"]);
  assert.equal((await asha.call("GET", "/api/profile")).json.profile.phone, "+91 9876543210");
  assert.equal((await s.boss("GET", "/api/admin/number")).json.proven, 1);

  // The same code again, from somebody else: nothing.
  await s.heard(key, "+919111111111", a.text);
  assert.equal((await asha.call("GET", "/api/number")).json.number, "9876543210");
  // A number that belongs to another account, a landline, and a code that is too old.
  await s.heard(key, "9876543210", (await ask(ravi)).text);
  assert.deepEqual([(await ravi.call("GET", "/api/number")).json.last, (await ravi.call("GET", "/api/number")).json.number], ["taken", null]);
  await s.heard(key, "+12025550100", (await ask(ravi)).text);
  assert.equal((await ravi.call("GET", "/api/number")).json.last, "foreign");
  const late = await ask(ravi);
  s.accounts.exec("UPDATE number_checks SET expires_at = '2020-01-01' WHERE result IS NULL");
  await s.heard(key, "9222222222", late.text);
  assert.equal((await ravi.call("GET", "/api/number")).json.last, "over");
  // An own new number takes the place of the old one.
  await s.heard(key, "9333333333", (await ask(asha)).text);
  assert.equal((await asha.call("GET", "/api/number")).json.number, "9333333333");
  for (let i = 0; i < 6; i++) await ask(ravi);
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
  s.accounts.exec(`INSERT INTO business_settings (key, value, updated_at) VALUES ('number', '{"on":true,"to":"9000000001","key_hash":"x"}', '')`);
  assert.equal((await quote(s.env, a, want)).needs_number, true);
  s.accounts.exec(`INSERT INTO proven_numbers VALUES ('9876543210', '${a.id}', '')`);
  const q = await quote(s.env, a, want);
  assert.deepEqual([q.trial_days, q.needs_number], [3, undefined]);
  const { markOf } = await import("../erase.js");
  s.accounts.prepare("INSERT INTO trial_marks (mark, started_at) VALUES (?, '')").run(await markOf(s.env, { number: "9876543210" }));
  s.accounts.exec(`UPDATE proven_numbers SET user_id = '${b.id}'`);
  const again = await quote(s.env, b, want);
  assert.deepEqual([again.trial_days, again.needs_number, again.today_paise], [0, undefined, 2500], "it can still be bought");
});
