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
  return { ...t, boss, person };
}

test("a number is written in many ways and is one number", () => {
  for (const v of ["+919876543210", "919876543210", "09876543210", "98765 43210", "0091-98765-43210"]) assert.equal(mobileOf(v), "9876543210", v);
  assert.equal(mobileOf("9198765432"), "9198765432", "it may begin with 91");
  for (const v of ["VM-HDFCBK", "+14155550100", "12345", "", null, "5876543210"]) assert.equal(mobileOf(v), null, String(v));
});

test("the number that the phone shows is kept, and goes along with its SIM", async () => {
  const s = await setup(), asha = await s.person("asha@example.com"), ravi = await s.person("ravi@example.com");
  const give = async (p, number) => { const r = await p.call("POST", "/api/number", { number }); return [r.status, r.json.number]; };
  const has = async (p) => (await p.call("GET", "/api/number")).json.number;
  assert.deepEqual(await give(asha, "+919876543210"), [503, undefined], "it is switched off");
  assert.equal((await asha.call("PUT", "/api/admin/number", { on: true })).status, 404);
  assert.equal((await s.boss("PUT", "/api/admin/number", { on: true }, {})).status, 403, "asks for Google first");
  assert.equal((await s.boss("PUT", "/api/admin/number", { on: true })).status, 200);
  assert.deepEqual(await give(asha, "+919876543210"), [200, "9876543210"]);
  assert.equal((await asha.call("GET", "/api/profile")).json.profile.phone, "+91 9876543210");
  for (const v of ["+12025550100", "", null, { a: 1 }]) assert.equal((await give(ravi, v))[0], 400, String(v));
  assert.deepEqual(await give(asha, "9333333333"), [200, "9333333333"], "an own new number takes the place of the old one");
  // The company gave the SIM to somebody else.
  assert.deepEqual(await give(ravi, "09333333333"), [200, "9333333333"]);
  assert.deepEqual([await has(asha), await has(ravi)], [null, "9333333333"]);
  const { on, proven } = (await s.boss("GET", "/api/admin/number")).json;
  assert.deepEqual([on, proven], [true, 1]);
  await give(ravi, "9333333333");
  assert.equal((await give(ravi, "9333333333"))[0], 429, "not without end");
});

test("one free trial for each number, also after the account was deleted", async () => {
  const s = await setup();
  s.accounts.exec("INSERT INTO plan_prices (id, plan_id, months, amount_paise, kind, version, starts_on, created_at, created_by) VALUES ('p1', 'basic', 1, 2500, 'normal', 1, '2020-01-01', '', 'x')");
  s.accounts.exec("UPDATE plans SET available = 1");
  s.accounts.exec(`INSERT OR REPLACE INTO business_settings (key, value, updated_at) VALUES ('trial', '{"on":true,"days":3,"plans":["basic"]}', '')`);
  const user = async (email) => { const p = await s.person(email); return s.accounts.prepare("SELECT * FROM users WHERE id = ?").get(p.id); };
  const a = await user("a@example.com"), b = await user("b@example.com"), want = { plan_id: "basic", months: 1 };
  assert.deepEqual([(await quote(s.env, a, want)).trial_days, (await quote(s.env, a, want)).needs_number], [3, undefined], "not asked for while it is off");
  s.accounts.exec(`INSERT INTO business_settings (key, value, updated_at) VALUES ('number', '{"on":true}', '')`);
  assert.equal((await quote(s.env, a, want)).needs_number, true);
  const straight = await quote(s.env, a, { ...want, no_trial: true });
  assert.deepEqual([straight.needs_number, straight.trial_days, straight.today_paise], [undefined, 0, 2500], "a phone that shows no number can still buy");
  s.accounts.exec(`INSERT INTO proven_numbers (number, user_id, proven_at) VALUES ('9876543210', '${a.id}', '')`);
  const q = await quote(s.env, a, want);
  assert.deepEqual([q.trial_days, q.needs_number], [3, undefined]);
  const { markOf } = await import("../erase.js");
  s.accounts.prepare("INSERT INTO trial_marks (mark, started_at) VALUES (?, '')").run(await markOf(s.env, { number: "9876543210" }));
  s.accounts.exec(`UPDATE proven_numbers SET user_id = '${b.id}'`);
  const again = await quote(s.env, b, want);
  assert.deepEqual([again.trial_days, again.needs_number, again.today_paise], [0, undefined, 2500], "it can still be bought");
});
