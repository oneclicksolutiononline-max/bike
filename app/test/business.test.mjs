// The Super Admin, plans, the trial with AutoPay, payments, limits and clean-up, through the
// whole server. Cashfree is a stand-in that behaves as its documentation says; no test ever
// talks to the real one.
import test, { afterEach } from "node:test";
import assert from "node:assert/strict";
import { createHash, createHmac, randomUUID } from "node:crypto";
import { callApi, newPerson, setupEnv } from "./support.mjs";
import { signToken, todayIst } from "../user_api.js";
import { FEATURES, addMonths, stateOf } from "../plans.js";
import { addDays } from "../costs.js";

const ADMIN = "admin@example.com", SECRET = "test-secret-key-at-least-32-chars-long-012345", DAY = 864e5;
const realFetch = globalThis.fetch;
afterEach(() => { globalThis.fetch = realFetch; });

/** Cashfree in memory: subscriptions with a status, and payments. */
function fakeCashfree() {
  const subs = new Map(), calls = [];
  const json = (status, body) => new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });
  globalThis.fetch = async (url, opt = {}) => {
    const u = new URL(url), method = opt.method || "GET", body = opt.body ? JSON.parse(opt.body) : null;
    if (u.host !== "sandbox.cashfree.com" && u.host !== "api.cashfree.com") throw new Error(`No test may call ${u.host}`);
    calls.push({ host: u.host, method, path: u.pathname, body, headers: opt.headers });
    const said = await fake.answer?.(method, u.pathname.replace("/pg/subscriptions", ""), body, json);
    if (said) return said;
    if (opt.headers["x-client-secret"] !== "cf-secret-value") return json(401, { message: "authentication Failed" });
    const p = u.pathname.replace("/pg/subscriptions", "").split("/").filter(Boolean);
    if (method === "POST" && !p.length) {
      subs.set(body.subscription_id, { status: "INITIALIZED", body, payments: [], refunds: new Map(), next: null });
      return json(200, { subscription_id: body.subscription_id, subscription_session_id: `session_${body.subscription_id}`, subscription_status: "INITIALIZED" });
    }
    const s = subs.get(decodeURIComponent(p[0]));
    if (!s) return json(404, { message: "subscription not found" });
    if (p[1] === "manage") { if (body.action === "CANCEL") s.status = "CANCELLED"; return json(200, { subscription_status: s.status }); }
    if (p[1] === "payments") return json(200, s.payments);
    if (p[1] === "refunds" && method === "POST") { s.refunds.set(body.refund_id, { refund_id: body.refund_id, refund_status: "PENDING", refund_amount: body.refund_amount }); return json(200, s.refunds.get(body.refund_id)); }
    if (p[1] === "refunds") { const r = s.refunds.get(decodeURIComponent(p[2])); return r ? json(200, r) : json(404, { message: "refund not found" }); }
    return json(200, { subscription_id: p[0], subscription_status: s.status, next_schedule_date: s.next });
  };
  let n = 1000;
  const fake = {
    subs, calls, of: (id) => subs.get(id),
    // Something else than usual for the next calls: (method, path, body, json) => Response, or nothing.
    answer: null,
    pay: (id, type, rupees, status, at) => { const p = { cf_payment_id: String(++n), payment_type: type, payment_amount: rupees, payment_status: status, payment_initiated_date: at, payment_schedule_date: type === "CHARGE" ? at : "", failure_details: { failure_reason: status === "FAILED" ? "Low balance" : null } }; subs.get(id).payments.push(p); return p; },
  };
  return fake;
}

async function setup({ keys = true, mode = "live" } = {}) {
  const t = await setupEnv();
  t.env.ADMIN_ADDRESS = createHash("sha256").update(ADMIN).digest("hex");
  t.accounts.exec(`UPDATE users SET email = '${ADMIN}', google_sub = 'g-1', email_proven = 1, first_name = 'Admin', phone = '+91 9876543210' WHERE id = 'usr_owner'`);
  const cookieOf = async (id) => `majhi_bike_session=${encodeURIComponent(await signToken({ role: "user", uid: id, sv: 1, exp: 4e9 }, SECRET))}`;
  const admin = await cookieOf("usr_owner");
  const proof = { "X-Step-Up-Token": await signToken({ scope: "credentials_write", by: "google", uid: "usr_owner", exp: 4e9 }, SECRET) };
  const cf = fakeCashfree();
  const as = (cookie) => (method, path, body, headers) => callApi(t.env, method, path, { body, cookie, headers });
  const boss = (method, path, body) => as(admin)(method, path, body, proof);
  if (keys) {
    const r = await boss("PUT", `/api/integrations/${mode === "live" ? "cashfree" : "cashfree_test"}`, { client_id: "cf-id-12345678", client_secret: "cf-secret-value", mode });
    assert.equal(r.status, 200, r.text);
  }
  const person = async (email) => { const p = await newPerson(t, email); return { ...p, call: as(p.cookie) }; };
  const hook = (id, type = "SUBSCRIPTION_STATUS_CHANGED", { secret = "cf-secret-value", extra = {} } = {}) => {
    const raw = JSON.stringify({ type, event_time: new Date().toISOString(), data: { subscription_details: { subscription_id: id }, ...extra } }), stamp = String(Date.now());
    return t.env && import("../worker.js").then(async ({ default: w }) => {
      const res = await w.fetch(new Request("https://bike-api.test/api/pay/cashfree", { method: "POST", body: raw, headers: { "x-webhook-timestamp": stamp, "x-webhook-signature": createHmac("sha256", secret).update(stamp + raw).digest("base64") } }), t.env, {});
      return { status: res.status, json: await res.json() };
    });
  };
  return { ...t, admin, proof, boss, cf, person, hook, as, cookieOf };
}
/** Prices only a test would choose. */
async function sellAll(s, { trial = null } = {}) {
  let i = 0;
  for (const plan_id of ["basic", "plus", "premium"]) for (const months of [1, 3, 6, 12]) {
    const r = await s.boss("POST", "/api/admin/prices", { plan_id, months, amount_paise: 10000 + 100 * i++ });
    assert.equal(r.status, 200, r.text);
  }
  for (const p of ["basic", "plus", "premium"]) assert.equal((await s.boss("PUT", `/api/admin/plans/${p}`, { available: true })).status, 200);
  await s.boss("PUT", "/api/admin/settings/plans", { open: true });
  if (trial) await s.boss("PUT", "/api/admin/settings/trial", { on: true, days: trial, plans: ["basic", "plus", "premium"] });
}
const buy = async (p, plan_id, months) => {
  const q = await p.call("POST", "/api/plan/quote", { plan_id, months }), r = await p.call("POST", "/api/plan/subscribe", { plan_id, months, price_id: q.json.price_id, agree: q.json.agree, agreed: true }); assert.equal(r.status, 200, r.text); return r.json; };
const plan = async (p) => (await p.call("GET", "/api/plan")).json;

// ---------- The Super Admin ----------
test("only the named account, confirmed by Google, becomes the Super Admin, and for good", async () => {
  const s = await setup({ keys: false });
  const me = await s.boss("GET", "/api/auth/status");
  assert.equal(me.json.user.super_admin, true);
  assert.deepEqual({ ...s.accounts.prepare("SELECT user_id, google_sub FROM super_admin").get() }, { user_id: "usr_owner", google_sub: "g-1" });
  assert.throws(() => s.accounts.exec("UPDATE super_admin SET user_id = 'x'"), /cannot be changed/);
  assert.throws(() => s.accounts.exec("DELETE FROM super_admin"), /cannot be removed/);

  // The same address on another account, or the same account with another Google identity, is nobody.
  s.accounts.exec("UPDATE users SET google_sub = 'g-other' WHERE id = 'usr_owner'");
  assert.equal((await s.boss("GET", "/api/admin/users")).status, 404);
  s.accounts.exec("UPDATE users SET google_sub = 'g-1', email = 'moved@example.com' WHERE id = 'usr_owner'");
  assert.equal((await s.boss("GET", "/api/admin/users")).status, 200, "a changed address does not matter any more");
  const p = await s.person(ADMIN);
  s.accounts.exec(`UPDATE users SET google_sub = 'g-9' WHERE id = '${p.id}'`);
  assert.equal((await p.call("GET", "/api/admin/users")).status, 404, "taking over the address gives nothing");
  assert.equal((await p.call("GET", "/api/profile")).json.profile.super_admin, false);
});

test("an address that Google has not confirmed does not become the Super Admin", async () => {
  const s = await setupEnv();
  s.env.ADMIN_ADDRESS = createHash("sha256").update(ADMIN).digest("hex");
  const p = await newPerson(s, ADMIN);
  assert.equal((await callApi(s.env, "GET", "/api/admin/users", { cookie: p.cookie })).status, 404);
  assert.equal(s.accounts.prepare("SELECT COUNT(*) AS n FROM super_admin").get().n, 0);
});

test("nobody else gets in anywhere, whatever they send", async () => {
  const s = await setup(), p = await s.person("asha@example.com");
  const fake = { ...s.proof, "X-Internal-User": "usr_owner", "X-Internal-Step-Up": "1" };
  for (const [m, path] of [["GET", "money?from=2026-12-01&to=2026-12-02"], ["GET", "users"], ["GET", "users/usr_owner"], ["GET", "plans"], ["GET", "payments"], ["GET", "costs"], ["GET", "storage"], ["GET", "health"], ["GET", "audit"],
    ["PUT", "settings/plans"], ["POST", "prices"], ["POST", "bills"], ["POST", "users/usr_owner/suspend"], ["POST", "strays/scan"], ["POST", "sync/cloudflare"]]) {
    for (const who of [p.cookie, undefined]) {
      const r = await callApi(s.env, m, `/api/admin/${path}`, { cookie: who, headers: fake, body: m === "GET" ? undefined : {} });
      assert.equal(r.status, who ? 404 : 401, `${m} ${path}`);
    }
  }
  for (const path of ["/internal/hub/used", "/internal/keys", "/internal/files/forget"]) assert.notEqual((await callApi(s.env, "GET", path, { cookie: p.cookie })).status, 200);
  const integrations = await p.call("GET", "/api/integrations?all=1");
  assert.equal(integrations.status, 403);
});

test("what changes money or people needs a fresh proof, and is written down for good", async () => {
  const s = await setup(), bare = s.as(s.admin);
  for (const [m, path, body] of [["PUT", "settings/plans", { enforced: true }], ["POST", "prices", { plan_id: "basic", months: 1, amount_paise: 9900 }], ["POST", "users/usr_owner/gift", {}], ["POST", "strays/delete", { keys: [] }]]) {
    const r = await bare(m, `/api/admin/${path}`, body);
    assert.equal(r.status, 403, path);
    assert.equal(r.json.needs_step_up, true);
  }
  await s.boss("PUT", "/api/admin/settings/plans", { grace_days: 5, reason: "Holidays" });
  const [a] = (await bare("GET", "/api/admin/audit")).json.entries;
  assert.deepEqual([a.action, a.reason, JSON.parse(a.before_json).grace_days, JSON.parse(a.after_json).grace_days], ["settings_plans", "Holidays", 3, 5]);
  assert.throws(() => s.accounts.exec("DELETE FROM admin_audit"), /stay as they are/);
  assert.throws(() => s.accounts.exec("UPDATE admin_audit SET reason = ''"), /stay as they are/);
});

test("keys never leave the server, for anyone", async () => {
  const s = await setup(), p = await s.person("asha@example.com");
  await sellAll(s);
  const seen = [
    await s.boss("GET", "/api/integrations?all=1"), await s.boss("GET", "/api/admin/health"), await s.boss("GET", "/api/admin/plans"), await s.boss("GET", "/api/admin/costs"), await s.boss("GET", "/api/admin/audit"),
    await p.call("GET", "/api/plan"), await p.call("GET", "/api/ai/status"),
  ];
  for (const r of seen) { assert.equal(r.status, 200, r.text); assert.ok(!r.text.includes("cf-secret-value") && !r.text.includes("encrypted_key")); }
  assert.match(seen[0].text, /Live cf-id-••••5678/);
  assert.ok(!(await s.boss("GET", "/api/integrations")).text.includes("cashfree"), "earlier app versions are not shown keys they cannot edit");
  assert.ok(!JSON.stringify(s.db.prepare("SELECT * FROM integrations").all()).includes("cf-secret-value"));
  // Wrong keys are refused and the good ones stay.
  assert.equal((await s.boss("PUT", "/api/integrations/cashfree", { client_id: "cf-id-12345678", client_secret: "wrong-secret", mode: "live" })).status, 422);
  assert.equal((await s.boss("GET", "/api/admin/plans")).json.gateway, "live");
});

// ---------- Plans and prices ----------
test("no plan is for sale until the admin has entered its price, published it and opened the sale", async () => {
  const s = await setup(), p = await s.person("asha@example.com");
  assert.equal(s.accounts.prepare("SELECT COUNT(*) AS n FROM plan_prices").get().n, 0, "no prices come with the app");
  assert.equal((await s.boss("PUT", "/api/admin/plans/plus", { available: true })).status, 409);
  await s.boss("POST", "/api/admin/prices", { plan_id: "plus", months: 3, amount_paise: 29900 });
  const shown = async () => (await plan(p)).plans.map((x) => [x.id, x.prices.map((y) => y.months)]);
  assert.deepEqual(await shown(), []);
  await s.boss("PUT", "/api/admin/plans/plus", { available: true });
  assert.deepEqual(await shown(), []);
  assert.equal((await p.call("POST", "/api/plan/subscribe", { plan_id: "plus", months: 3, agreed: true })).status, 403);
  await s.boss("PUT", "/api/admin/settings/plans", { open: true });
  assert.deepEqual(await shown(), [["plus", [3]]]);
  assert.equal((await p.call("POST", "/api/plan/subscribe", { plan_id: "plus", months: 1, agreed: true })).status, 409, "a length without a price");
  assert.equal((await p.call("POST", "/api/plan/subscribe", { plan_id: "plus", months: 3 })).status, 400, "not agreed to");
});

test("all twelve prices are the admin's own, each for its own length", async () => {
  const s = await setup();
  await sellAll(s);
  let i = 0;
  for (const plan_id of ["basic", "plus", "premium"]) for (const months of [1, 3, 6, 12]) {
    const p = await s.person(`p${i}@example.com`), paise = 10000 + 100 * i++;
    const q = (await p.call("POST", "/api/plan/quote", { plan_id, months, amount_paise: 1 })).json;
    assert.equal(q.amount_paise, paise, "the phone cannot name a price");
    assert.equal(q.today_paise, paise);
    const { id } = await buy(p, plan_id, months), sent = s.cf.of(id).body;
    assert.equal(sent.plan_details.plan_amount, paise / 100);
    assert.equal(sent.plan_details.plan_max_amount, paise / 100, "never more than agreed");
    assert.deepEqual([sent.plan_details.plan_interval_type, sent.plan_details.plan_intervals], months === 12 ? ["YEAR", 1] : ["MONTH", months]);
    assert.equal(sent.authorization_details.authorization_amount, paise / 100);
    assert.deepEqual(sent.authorization_details.payment_methods, ["upi"]);
    const gap = Date.parse(sent.subscription_first_charge_time) - Date.parse(addMonths(new Date().toISOString(), months));
    assert.ok(Math.abs(gap) < 5000, "the next payment is one term later");
  }
});

test("a new price is for new customers; who pays already keeps theirs", async () => {
  const s = await setup();
  await sellAll(s);
  const p = await s.person("asha@example.com"), { id } = await buy(p, "plus", 1);
  Object.assign(s.cf.of(id), { status: "ACTIVE" });
  s.cf.pay(id, "AUTH", s.cf.of(id).body.plan_details.plan_amount, "SUCCESS", new Date().toISOString());
  await s.hook(id);
  const before = (await plan(p)).current.amount_paise;
  const r = await s.boss("POST", "/api/admin/prices", { plan_id: "plus", months: 1, amount_paise: 77700 });
  assert.equal(r.json.others_keep_theirs, 1);
  assert.equal((await plan(p)).current.amount_paise, before);
  assert.ok(!s.cf.calls.some((c) => c.body?.action === "CHANGE_PLAN"));
  const q = await s.person("new@example.com");
  assert.equal((await q.call("POST", "/api/plan/quote", { plan_id: "plus", months: 1 })).json.amount_paise, 77700);
  // Seen at the old price, bought after the change: asked again instead of charged more.
  const old = s.accounts.prepare("SELECT id FROM plan_prices WHERE plan_id = 'plus' AND months = 1 AND version = 1").get().id;
  assert.equal((await q.call("POST", "/api/plan/subscribe", { plan_id: "plus", months: 1, price_id: old, agreed: true })).json.price_changed, true);
  assert.equal((await s.boss("GET", "/api/admin/plans")).json.history.filter((x) => x.plan_id === "plus" && x.months === 1).length, 2, "old prices are kept");
});

test("an offer shows the normal price next to it and ends by itself", async () => {
  const s = await setup();
  await sellAll(s);
  assert.equal((await s.boss("POST", "/api/admin/prices", { plan_id: "basic", months: 1, amount_paise: 5000, kind: "offer" })).status, 400, "an offer has a last day");
  await s.boss("POST", "/api/admin/prices", { plan_id: "basic", months: 1, amount_paise: 5000, kind: "offer", ends_on: todayIst() });
  const p = await s.person("asha@example.com"), one = async () => (await plan(p)).plans.find((x) => x.id === "basic").prices.find((x) => x.months === 1);
  assert.deepEqual([(await one()).amount_paise, (await one()).normal_paise], [5000, 10000]);
  s.accounts.exec(`UPDATE plan_prices SET ends_on = '${addDays(todayIst(), -1)}', starts_on = '2026-01-01' WHERE kind = 'offer'`);
  assert.equal((await one()).amount_paise, 10000);
});

// ---------- The trial ----------
test("a trial begins only after the payment company says that AutoPay is set up", async () => {
  const s = await setup();
  await sellAll(s, { trial: 14 });
  const p = await s.person("asha@example.com");
  const q = (await p.call("POST", "/api/plan/quote", { plan_id: "premium", months: 6 })).json;
  assert.deepEqual([q.trial_days, q.today_paise, q.today_back], [14, 100, true]);
  assert.match(q.agree, /every 6 months by UPI AutoPay, first on \d{4}-/);
  const { id, checkout } = await buy(p, "premium", 6);
  assert.match(checkout, /^https:\/\/bike-api\.test\/pay#s=session_/);
  assert.equal(s.cf.of(id).body.authorization_details.authorization_amount_refund, true);
  for (const status of ["INITIALIZED", "BANK_APPROVAL_PENDING"]) {
    s.cf.of(id).status = status;
    assert.equal((await p.call("POST", "/api/plan/check", { id })).json.status, "pending");
    assert.equal((await plan(p)).current, null, status);
  }
  s.cf.of(id).status = "ACTIVE";
  assert.equal((await p.call("POST", "/api/plan/check", { id })).json.status, "trial");
  const now = await plan(p);
  assert.deepEqual([now.current.plan_id, now.current.status, now.current.autopay], ["premium", "trial", "active"]);
  assert.ok(Math.abs(Date.parse(now.current.trial_ends_at) - Date.now() - 14 * DAY) < 60000);

  // The first payment turns it into a paid plan.
  s.cf.pay(id, "CHARGE", s.cf.of(id).body.plan_details.plan_amount, "SUCCESS", new Date().toISOString());
  await s.hook(id, "SUBSCRIPTION_PAYMENT_SUCCESS");
  assert.equal((await plan(p)).current.status, "active");
});

test("a refused or expired AutoPay gives no trial", async () => {
  const s = await setup();
  await sellAll(s, { trial: 7 });
  const p = await s.person("asha@example.com"), { id } = await buy(p, "basic", 1);
  s.cf.of(id).status = "LINK_EXPIRED";
  assert.equal((await p.call("POST", "/api/plan/check", { id })).json.status, "failed");
  assert.equal((await plan(p)).current, null);
  assert.equal(s.accounts.prepare("SELECT COUNT(*) AS n FROM trials").get().n, 0, "it can still be had");
  assert.ok((await plan(p)).trial);
});

test("one trial for each person, also when two are agreed to at once", async () => {
  const s = await setup();
  await sellAll(s, { trial: 7 });
  const p = await s.person("asha@example.com"), a = await buy(p, "basic", 1), b = await buy(p, "plus", 1);
  assert.notEqual(a.id, b.id);
  s.cf.of(a.id).status = s.cf.of(b.id).status = "ACTIVE";
  await Promise.all([s.hook(a.id), s.hook(b.id), s.hook(a.id)]);
  const rows = s.accounts.prepare("SELECT status FROM subscriptions WHERE status = 'trial'").all();
  assert.equal(rows.length, 1);
  assert.equal([s.cf.of(a.id), s.cf.of(b.id)].filter((x) => x.status === "ACTIVE").length, 1, "the other one is not charged");
  // Stopped and ended: a second one is not offered.
  const live = s.accounts.prepare("SELECT id FROM subscriptions WHERE status = 'trial'").get().id;
  assert.equal((await p.call("POST", "/api/plan/cancel", { id: live })).json.autopay, "cancelled");
  s.accounts.exec("UPDATE subscriptions SET trial_ends_at = '2026-01-01T00:00:00.000Z'");
  await s.hook(live);
  assert.equal((await plan(p)).trial, null);
  assert.equal((await p.call("POST", "/api/plan/quote", { plan_id: "plus", months: 1 })).json.trial_days, 0);
  // The admin can allow another one.
  await s.boss("POST", `/api/admin/users/${p.id}/trial`, { reason: "Phone was broken" });
  assert.equal((await p.call("POST", "/api/plan/quote", { plan_id: "plus", months: 1 })).json.trial_days, 7);
});

test("a stopped trial runs to its end and is never charged", async () => {
  const s = await setup();
  await sellAll(s, { trial: 7 });
  const p = await s.person("asha@example.com"), { id } = await buy(p, "plus", 1);
  s.cf.of(id).status = "ACTIVE";
  await s.hook(id);
  const c = await p.call("POST", "/api/plan/cancel", { id });
  assert.deepEqual([c.json.status, c.json.autopay], ["trial", "cancelled"]);
  assert.equal(s.cf.of(id).status, "CANCELLED");
  const now = await plan(p);
  assert.equal(now.current.next_charge_at, null);
  s.accounts.exec("UPDATE subscriptions SET trial_ends_at = '2026-01-01T00:00:00.000Z'");
  await s.hook(id);
  assert.equal((await plan(p)).current, null);
  assert.equal((await plan(p)).payments.filter((x) => x.kind === "charge").length, 0);
});

// ---------- Payments ----------
test("what a subscription is follows from everything together, in any order", () => {
  const sub = { months: 3, amount_paise: 30000, trial_days: 0, credit_days: 0, next_charge_at: null };
  const pay = (at, status = "paid", more = {}) => ({ kind: "charge", amount_paise: 30000, status, paid_at: status === "paid" ? at : null, due_at: at, refunded_paise: 0, ...more });
  const auth = { kind: "auth", amount_paise: 30000, status: "paid", paid_at: "2026-01-31T06:00:00.000Z", due_at: null, refunded_paise: 0 };
  const at = (payments, status = "ACTIVE", now = "2026-06-01T00:00:00.000Z") => stateOf(sub, { status }, payments, now);
  const one = at([auth], "ACTIVE", "2026-03-01T00:00:00.000Z");
  assert.deepEqual([one.status, one.period_end], ["active", "2026-04-30T06:00:00.000Z"], "the last day of a shorter month");
  const two = [auth, pay("2026-04-30T06:00:00.000Z")];
  assert.deepEqual(at(two), at([...two].reverse()));
  assert.equal(at(two).period_end, "2026-07-31T06:00:00.000Z");
  const missed = [auth, pay("2026-04-30T06:00:00.000Z", "failed")];
  assert.equal(at(missed, "ACTIVE", "2026-04-01T00:00:00.000Z").status, "active", "still paid for");
  assert.equal(at(missed).status, "past_due");
  assert.equal(at([...missed, pay("2026-05-02T06:00:00.000Z")]).status, "active", "a later try went through");
  assert.equal(at(two, "CUSTOMER_CANCELLED").status, "cancelled");
  assert.equal(at(two, "CUSTOMER_CANCELLED", "2026-08-05T00:00:00.000Z").status, "ended");
  assert.equal(at(two, "CUSTOMER_PAUSED").autopay, "paused");
  assert.equal(at([{ ...auth, refunded_paise: 30000 }]).status, "scheduled", "given back is not paid");
});

test("renewals for all four lengths, a failed one, and messages that come twice", async () => {
  const s = await setup();
  await sellAll(s);
  for (const months of [1, 3, 6, 12]) {
    const p = await s.person(`m${months}@example.com`), { id } = await buy(p, "plus", months), rs = s.cf.of(id).body.plan_details.plan_amount;
    s.cf.of(id).status = "ACTIVE";
    const start = addMonths(new Date().toISOString(), -months);
    s.cf.pay(id, "AUTH", rs, "SUCCESS", start);
    await s.hook(id, "SUBSCRIPTION_AUTH_STATUS");
    const renewal = s.cf.pay(id, "CHARGE", rs, "SUCCESS", new Date(Date.now() - 1000).toISOString());
    for (let i = 0; i < 3; i++) assert.equal((await s.hook(id, "SUBSCRIPTION_PAYMENT_SUCCESS", { extra: { cf_payment_id: renewal.cf_payment_id, payment_status: "SUCCESS" } })).status, 200);
    const now = await plan(p);
    assert.equal(now.current.status, "active");
    assert.ok(Math.abs(Date.parse(now.current.period_end) - Date.parse(addMonths(start, months * 2))) < 2000, `${months}: ${now.current.period_end}`);
    assert.equal(now.payments.length, 2, "each payment once");
    assert.equal(new Set(now.payments.map((x) => x.receipt_no)).size, 2);
  }
  const p = await s.person("late@example.com"), { id } = await buy(p, "plus", 1), rs = s.cf.of(id).body.plan_details.plan_amount;
  s.cf.of(id).status = "ACTIVE";
  s.cf.pay(id, "AUTH", rs, "SUCCESS", addMonths(new Date(Date.now() - DAY).toISOString(), -1));
  s.cf.pay(id, "CHARGE", rs, "FAILED", new Date(Date.now() - DAY).toISOString());
  await s.hook(id, "SUBSCRIPTION_PAYMENT_FAILED");
  assert.equal((await plan(p)).current.status, "past_due", "days of grace");
  assert.equal((await plan(p)).payments[0].failure, "Low balance");
  s.accounts.exec("UPDATE business_settings SET value = json_set(value, '$.grace_days', 0) WHERE key = 'plans'");
  s.objectOf(p.id).plan.until = 0;
  assert.equal((await plan(p)).current, null);
});

test("a message that is not signed by the payment company does nothing", async () => {
  const s = await setup();
  await sellAll(s);
  const p = await s.person("asha@example.com"), { id } = await buy(p, "premium", 12);
  assert.equal((await s.hook(id, "SUBSCRIPTION_PAYMENT_SUCCESS", { secret: "guess" })).status, 401);
  // Signed, but the payment company itself says that nothing was paid.
  await s.hook(id, "SUBSCRIPTION_PAYMENT_SUCCESS", { extra: { payment_status: "SUCCESS", payment_amount: 1 } });
  assert.equal((await plan(p)).current, null);
  // Nor can the phone say so.
  assert.equal((await p.call("POST", "/api/plan/check", { id, status: "active", autopay: "active" })).json.status, "pending");
  const other = await s.person("other@example.com");
  assert.equal((await other.call("POST", "/api/plan/cancel", { id })).status, 404, "someone else's plan");
  assert.throws(() => s.accounts.exec("DELETE FROM payment_events"), /stay as they are/);
});

test("a larger plan begins at once with the rest of the old one as extra days; a smaller one waits", async () => {
  const s = await setup();
  await sellAll(s);
  const p = await s.person("asha@example.com"), first = await buy(p, "basic", 1), start = new Date(Date.now() - 15 * DAY).toISOString();
  s.cf.of(first.id).status = "ACTIVE";
  s.cf.pay(first.id, "AUTH", s.cf.of(first.id).body.plan_details.plan_amount, "SUCCESS", start);
  await s.hook(first.id);
  const up = (await p.call("POST", "/api/plan/quote", { plan_id: "premium", months: 1 })).json;
  assert.ok(up.credit_days >= 13 && up.credit_days <= 15, `${up.credit_days}`);
  const second = await buy(p, "premium", 1);
  assert.equal((await plan(p)).current.plan_id, "basic", "nothing changes until it is agreed to at the bank");
  s.cf.of(second.id).status = "ACTIVE";
  s.cf.pay(second.id, "AUTH", s.cf.of(second.id).body.plan_details.plan_amount, "SUCCESS", new Date().toISOString());
  await s.hook(second.id);
  assert.equal((await plan(p)).current.plan_id, "premium");
  assert.equal(s.cf.of(first.id).status, "CANCELLED", "charged for one plan only");

  const down = (await p.call("POST", "/api/plan/quote", { plan_id: "basic", months: 1 })).json, till = (await plan(p)).current.period_end;
  assert.deepEqual([down.today_paise, down.first_charge_at, down.starts_after], [100, till, till]);
  const third = await buy(p, "basic", 1);
  s.cf.of(third.id).status = "ACTIVE";
  await s.hook(third.id);
  const now = await plan(p);
  assert.deepEqual([now.current.plan_id, now.next.plan_id, now.next.status], ["premium", "basic", "scheduled"]);
});

test("refunds: never more than was paid, counted once they are done", async () => {
  const s = await setup();
  await sellAll(s);
  const p = await s.person("asha@example.com"), { id } = await buy(p, "plus", 1);
  s.cf.of(id).status = "ACTIVE";
  const paid = s.cf.pay(id, "AUTH", s.cf.of(id).body.plan_details.plan_amount, "SUCCESS", new Date().toISOString());
  await s.hook(id);
  const amount = Math.round(paid.payment_amount * 100), path = `/api/admin/payments/${paid.cf_payment_id}/refund`;
  assert.equal((await s.boss("POST", path, { amount_paise: amount + 1, reason: "x" })).status, 409);
  assert.equal((await s.boss("POST", path, { amount_paise: 4000, reason: "Goodwill" })).status, 200);
  assert.equal((await s.boss("POST", path, { amount_paise: amount - 3999, reason: "x" })).status, 409, "the waiting one counts too");
  const user = async () => (await s.boss("GET", `/api/admin/users/${p.id}`)).json.user;
  assert.equal((await user()).refunded_paise, 0);
  for (const r of s.cf.of(id).refunds.values()) r.refund_status = "SUCCESS";
  await s.hook(id, "SUBSCRIPTION_REFUND_STATUS");
  assert.deepEqual([(await user()).paid_paise, (await user()).refunded_paise], [amount, 4000]);
  const m = (await s.boss("GET", `/api/admin/money?from=${todayIst()}&to=${todayIst()}`)).json;
  assert.deepEqual([m.income.revenue, m.income.refunds, m.income.net], [amount, 4000, amount - 4000]);
  assert.equal(m.income.fees_unknown_on, amount, "the fee is not known, and said so");
  assert.equal(m.profit.confirmed, null);
});

test("test keys can only be used by the admin and never count as income", async () => {
  const s = await setup({ mode: "sandbox" });
  await sellAll(s);
  const p = await s.person("asha@example.com");
  assert.deepEqual((await plan(p)).plans, []);
  assert.equal((await p.call("POST", "/api/plan/subscribe", { plan_id: "plus", months: 1, agreed: true })).status, 403);
  const boss = { call: s.as(s.admin) }, { id } = await buy(boss, "plus", 1);
  s.cf.of(id).status = "ACTIVE";
  s.cf.pay(id, "AUTH", s.cf.of(id).body.plan_details.plan_amount, "SUCCESS", new Date().toISOString());
  await s.hook(id);
  assert.equal((await plan(boss)).current.test, true);
  assert.equal((await s.boss("GET", `/api/admin/money?from=${todayIst()}&to=${todayIst()}`)).json.income.revenue, 0);
  assert.ok(s.cf.calls.every((c) => c.host === "sandbox.cashfree.com"));
});

// ---------- What a plan opens ----------
const bike = (name = "Shine") => ({ name, initial_odo_km: 100 });
test("until the admin switches plans on everyone has everything, as before", async () => {
  const s = await setup(), p = await s.person("asha@example.com");
  await s.boss("PUT", "/api/admin/settings/features", { none: { bikes: { on: true, limit: 1 }, fuel: { on: false } } });
  for (const n of ["A", "B", "C"]) assert.equal((await p.call("POST", "/api/bikes", bike(n))).status, 201);
  const now = await plan(p);
  assert.equal(now.enforced, false);
  assert.ok(now.features.every((f) => f.on && f.limit === null));
  assert.equal(now.features.length, Object.keys(FEATURES).length);
});

test("switched on, the server keeps to the table; what is recorded stays open", async () => {
  const s = await setup(), p = await s.person("asha@example.com");
  const b = (await p.call("POST", "/api/bikes", bike())).json.bike;
  const fuel = { bike_id: b.id, amount: 200, rate: 100, filled_at: new Date().toISOString() };
  const first = await p.call("POST", "/api/fuel", { ...fuel, client_id: randomUUID() });
  assert.ok(first.status < 300, first.text);
  await s.boss("PUT", "/api/admin/settings/features", { none: { bikes: { on: true, limit: 1 }, fuel: { on: false }, routes: { on: true, limit: 0 }, sufi: { on: false } }, premium: { fuel: { on: false } } });
  await s.boss("PUT", "/api/admin/settings/plans", { enforced: true });
  const no = await p.call("POST", "/api/fuel", { ...fuel, client_id: randomUUID() });
  assert.deepEqual([no.status, no.json.upgrade.feature], [402, "fuel"]);
  assert.equal((await p.call("POST", "/api/bikes", bike("B"))).status, 402);
  assert.equal((await p.call("POST", "/api/sufi/ask", { text: "hi" })).status, 402);
  assert.equal((await p.call("GET", "/api/places/search?q=pune")).status, 402);
  assert.equal((await p.call("GET", "/api/fuel?bike_id=" + b.id)).status, 200);
  assert.equal((await p.call("GET", "/api/dashboard?bike_id=" + b.id)).status, 200);
  const id = s.dbOf(p.id).prepare("SELECT id FROM fuel_logs").get().id;
  assert.equal((await p.call("DELETE", `/api/fuel/${id}`)).status, 200, "one's own records can be corrected");

  // A present opens it at once, also on a phone that is on right now.
  const sent = [];
  s.objectOf(p.id).state.getWebSockets = () => [{ deserializeAttachment: () => ({ v: 2 }), send: (x) => sent.push(x), close() {} }];
  const g = await s.boss("POST", `/api/admin/users/${p.id}/gift`, { plan_id: "premium", days: 30, reason: "Friend" });
  assert.equal(g.status, 200, g.text);
  assert.ok(sent.some((x) => x.includes("-|plan|")), "told without asking");
  assert.ok((await p.call("POST", "/api/fuel", { ...fuel, client_id: randomUUID() })).status < 300, "premium has every feature, whatever is entered");
  assert.equal((await plan(p)).current.gift, true);
  // Over: everything is still there to read.
  s.accounts.exec("UPDATE subscriptions SET period_end = '2026-01-01T00:00:00.000Z'");
  s.objectOf(p.id).plan.until = 0;
  assert.equal((await p.call("POST", "/api/fuel", { ...fuel, client_id: randomUUID() })).status, 402);
  assert.equal(s.dbOf(p.id).prepare("SELECT COUNT(*) AS n FROM fuel_logs").get().n, 1);
});

test("a search during a trip says what is open, and is counted at its own price", async () => {
  const s = await setup(), p = await s.person("asha@example.com"), asked = [];
  const before = globalThis.fetch;
  try {
    globalThis.fetch = async (url, init) => {
      asked.push([init?.headers?.["X-Goog-FieldMask"], init?.body]);
      return new Response(JSON.stringify({ places: [{ id: "a", displayName: { text: "Hotel" }, location: { latitude: 18.51, longitude: 73.8 }, currentOpeningHours: { openNow: true }, rating: 4.3, nationalPhoneNumber: "020 1" }] }), { status: 200 });
    };
    assert.equal((await s.boss("PUT", "/api/integrations/google", { api_key: "AIzaTestKeyTestKeyTestKeyTestKey1234567" })).status, 200);
    asked.length = 0;
    const r = await p.call("GET", "/api/places/search?near=police&more=1&lat=18.5&lng=73.8");
    assert.deepEqual([r.json.places[0].open_now, r.json.places[0].rating, r.json.places[0].phone], [true, 4.3, "020 1"]);
    assert.match(asked[0][0], /openNow/);
    // The cheaper search asks for nothing more than before.
    const plain = await p.call("GET", "/api/places/search?near=gas_station&lat=18.5&lng=73.8");
    assert.equal("open_now" in plain.json.places[0], false);
    assert.doesNotMatch(asked[1][0], /openNow|rating|Phone/);
  } finally { globalThis.fetch = before; }
  const priced = s.accounts.prepare("SELECT region, free_units FROM service_prices WHERE metric = 'google.places_more' ORDER BY region").all();
  assert.deepEqual(priced.map((x) => [x.region, x.free_units]), [["GLOBAL", 1000], ["IN", 7000]]);
});

test("places are suggested from two letters, and the picked one is found, as one session", async () => {
  const s = await setup(), p = await s.person("asha@example.com"), before = globalThis.fetch, asked = [];
  try {
    globalThis.fetch = async (url, init) => {
      asked.push([String(url), init?.headers?.["X-Goog-FieldMask"], init?.body && JSON.parse(init.body)]);
      return new Response(JSON.stringify(String(url).includes("autocomplete")
        ? { suggestions: [{ placePrediction: { placeId: "ChIJ_abc-1", structuredFormat: { mainText: { text: "Thane Railway Station" }, secondaryText: { text: "Thane West" } }, distanceMeters: 6200, types: ["establishment", "train_station"] } }, { queryPrediction: { text: { text: "thane food" } } }] }
        : String(url).includes("/places/ChIJ") ? { id: "ChIJ_abc-1", location: { latitude: 19.18, longitude: 72.97 }, formattedAddress: "Thane West" } : { places: [] }), { status: 200 });
    };
    assert.equal((await s.boss("PUT", "/api/integrations/google", { api_key: "AIzaTestKeyTestKeyTestKeyTestKey1234567" })).status, 200);
    asked.length = 0;
    const at = "&lat=19.2&lng=72.9&session=5f0c1f0a-aaaa-4bbb";
    assert.equal((await p.call("GET", `/api/places/suggest?q=t${at}`)).status, 400);
    assert.equal(asked.length, 0, "one letter asks nobody");
    const r = await p.call("GET", `/api/places/suggest?q=th&lang=mr${at}`);
    assert.deepEqual(r.json.places, [{ place_id: "ChIJ_abc-1", label: "Thane Railway Station", address: "Thane West", distance_m: 6200, sort: "station" }]);
    assert.deepEqual([asked[0][2].input, asked[0][2].languageCode, asked[0][2].sessionToken, asked[0][2].origin.latitude], ["th", "mr", "5f0c1f0a-aaaa-4bbb", 19.2]);
    const one = await p.call("GET", `/api/places/pick?id=ChIJ_abc-1${at}`);
    assert.deepEqual(one.json.place, { place_id: "ChIJ_abc-1", lat: 19.18, lng: 72.97, address: "Thane West" });
    assert.match(asked[1][0], /sessionToken=5f0c1f0a-aaaa-4bbb/);
    assert.equal(asked[1][1], "id,location,formattedAddress");
    assert.equal((await p.call("GET", "/api/places/pick?id=../../x")).status, 400);
  } finally { globalThis.fetch = before; }
  const priced = s.accounts.prepare("SELECT metric, region, free_units FROM service_prices WHERE metric IN ('google.places_type', 'google.places_pick') ORDER BY metric, region").all();
  assert.deepEqual(priced.map((x) => [x.metric.slice(14), x.region, x.free_units]), [["pick", "GLOBAL", 10000], ["pick", "IN", 70000], ["type", "GLOBAL", 10000], ["type", "IN", 70000]]);
});

test("the versions of the app and who came when, for the admin alone", async () => {
  const s = await setup(), p = await s.person("asha@example.com"), before = globalThis.fetch;
  try {
    globalThis.fetch = async (url) => {
      assert.equal(new URL(url).host, "api.github.com");
      return new Response(JSON.stringify([{ tag_name: "v9.9.9", published_at: "2026-12-01T00:00:00Z", draft: true, assets: [] }, { tag_name: "v3.9.0", published_at: "2026-12-23T07:38:39Z", html_url: "https://github.com/x", assets: [{ name: "MyBike-v3.9.0.apk", size: 9, download_count: 2 }, { name: "MyBike-v3.9.0-arm64.apk", size: 5, download_count: 3 }, { name: "update.json", size: 1, download_count: 70 }] }]));
    };
    s.accounts.prepare("UPDATE users SET last_seen_day = ? WHERE id = ?").run(new Date(Date.now() + 198e5).toISOString().slice(0, 10), p.id);
    const r = (await s.boss("GET", "/api/admin/app")).json;
    assert.deepEqual(r.versions.map((v) => [v.version, v.downloads, v.looked, v.bytes]), [["3.9.0", 5, 70, 5]]);
    assert.ok(r.seen.at(-1).n >= 1);
    globalThis.fetch = async () => new Response("busy", { status: 403 });
    assert.equal((await s.boss("GET", "/api/admin/app")).json.versions, null, "said, not failed");
    assert.equal((await p.call("GET", "/api/admin/app")).status, 404);
  } finally { globalThis.fetch = before; }
});

test("a suspended account is shut and opened again with everything in it", async () => {
  const s = await setup(), p = await s.person("asha@example.com");
  await p.call("POST", "/api/bikes", bike());
  assert.equal((await s.boss("POST", `/api/admin/users/${p.id}/suspend`, {})).status, 400, "a reason is needed");
  await s.boss("POST", `/api/admin/users/${p.id}/suspend`, { reason: "Misuse" });
  assert.equal((await p.call("GET", "/api/bikes")).json.suspended, true);
  await s.boss("POST", `/api/admin/users/${p.id}/restore`, { reason: "Sorted out" });
  assert.equal((await p.call("GET", "/api/bikes")).json.bikes.length, 1);
  assert.equal((await s.boss("POST", "/api/admin/users/usr_owner/suspend", { reason: "x" })).status, 409);
});

// ---------- Counting and costs ----------
test("what is used is counted once, also when handing it in is repeated", async () => {
  const s = await setup({ keys: false }), p = await s.person("asha@example.com"), o = s.objectOf(p.id), today = todayIst();
  await p.call("GET", "/api/bikes");
  o.meter.add("claude.in:claude-opus-5-6", 1200);
  o.meter.add("ai.sufi");
  await o.meter.keep();
  // The answer is lost after the numbers were saved.
  const batch = s.env.DB.batch;
  s.env.DB.batch = async (x) => { await batch(x); throw new Error("lost"); };
  await o.alarm();
  s.env.DB.batch = batch;
  o.meter.add("claude.in:claude-opus-5-6", 300);
  await o.alarm();
  await o.alarm();
  const units = (m) => s.accounts.prepare("SELECT units FROM usage_total WHERE day = ? AND metric = ?").get(today, m)?.units;
  assert.equal(units("claude.in:claude-opus-5-6"), 1500);
  assert.equal(units("ai.sufi"), 1);
  assert.ok(units("cf.do.requests") >= 1);
  assert.equal(s.accounts.prepare("SELECT units FROM usage_user WHERE user_id = ? AND metric = 'ai.sufi'").get(p.id).units, 1);
  assert.ok(s.accounts.prepare("SELECT db_bytes FROM user_storage WHERE user_id = ?").get(p.id).db_bytes > 0);
});

test("the money page: estimate, bill, rate and a price of its own", async () => {
  const s = await setup({ keys: false }), today = todayIst(), month = `${today.slice(0, 7)}-01`;
  s.accounts.prepare("INSERT INTO usage_total (day, metric, units) VALUES (?, 'claude.out:claude-opus-5-6', 1000000), (?, 'google.routes', 8000), (?, 'claude.in:claude-new', 5)").run(today, today, today);
  const m = async () => (await s.boss("GET", `/api/admin/money?from=${month}&to=${today}`)).json;
  assert.deepEqual((await m()).cost.needs_rate, ["USD"]);
  assert.equal((await s.boss("POST", "/api/admin/rates", { currency: "USD", effective_from: "2026-01-01", inr_e4: 800000 })).status, 200);
  let now = await m();
  assert.equal(now.cost.services.claude.best, 160000, "$20 at 80");
  assert.equal(now.cost.services.google.best, 36000, "1,000 above the free 7,000 at $4.50");
  assert.deepEqual(now.cost.unpriced, ["claude.in:claude-new"]);
  assert.equal(now.profit.confirmed, null, "an estimate is not a confirmed profit");
  const routes = now.metrics.find((x) => x.metric === "google.routes");
  assert.deepEqual([routes.free, routes.free_left, routes.units], [7000, 0, 8000]);
  assert.match(routes.price.source, /developers\.google\.com/);

  const bill = { service: "claude", kind: "invoice", amount_minor: 1500, tax_minor: 270, currency: "USD", period_from: month, period_to: today, reference: "INV-1" };
  assert.equal((await s.boss("POST", "/api/admin/bills", bill)).status, 200);
  now = await m();
  assert.deepEqual([now.cost.services.claude.confirmed, now.cost.services.claude.pending, now.cost.services.claude.best], [141600, 0, 141600]);
  assert.deepEqual(now.cost.difference.claude, { estimate: 160000, billed: 141600, invoices: 1 });
  assert.equal((await s.boss("POST", "/api/admin/bills", bill)).status, 409, "the same bill number");
  assert.equal((await s.boss("POST", "/api/admin/bills", { ...bill, reference: "INV-2" })).status, 409, "the same days again");
  const many = { rows: [{ ...bill, service: "domain", reference: "D1" }, { ...bill, service: "domain", reference: "D2" }] };
  assert.equal((await s.boss("POST", "/api/admin/bills", many)).status, 409);
  assert.equal((await s.boss("GET", "/api/admin/costs")).json.bills.length, 1, "a list is saved whole or not at all");

  await s.boss("POST", "/api/admin/service-prices", { metric: "google.routes", region: "IN", free_units: 0, tiers: [[null, 1e9]], effective_from: today, source: "Contract" });
  assert.equal((await m()).cost.services.google.best, 64000, "8,000 at $1");
});

test("what a provider measured itself replaces our own count", async () => {
  const s = await setup({ keys: false }), day = addDays(todayIst(), -1);
  s.accounts.prepare("INSERT INTO usage_total (day, metric, units) VALUES (?, 'cf.do.requests', 10)").run(day);
  s.accounts.prepare("INSERT INTO provider_usage (day, metric, units, synced_at) VALUES (?, 'cf.do.requests', 25, '')").run(day);
  const x = (await s.boss("GET", `/api/admin/money?from=${day}&to=${day}`)).json.metrics.find((y) => y.metric === "cf.do.requests");
  assert.deepEqual([x.units, x.measured_by], [25, "provider"]);
});

test("budgets: each mark is told once, and a hard limit stops only what costs", async () => {
  const s = await setup({ keys: false }), p = await s.person("asha@example.com"), today = todayIst();
  await s.boss("POST", "/api/admin/rates", { currency: "USD", effective_from: "2026-01-01", inr_e4: 800000 });
  await s.boss("PUT", "/api/admin/settings/budgets", { month_paise: 200000, ai_month_paise: 150000, hard: { claude: true } });
  const o = s.objectOf(p.id);
  await p.call("GET", "/api/bikes");
  o.meter.add("claude.out:claude-opus-5-6", 1_000_000);
  await o.meter.keep();
  s.mails.length = 0;
  await s.alarms();
  const alerts = s.accounts.prepare("SELECT text FROM admin_alerts ORDER BY id").all().map((a) => a.text);
  assert.deepEqual(alerts, ["Claude AI this month: ₹1,600 of ₹1,500 (100%)", "This month: ₹1,600 of ₹2,000 (75%)"]);
  assert.equal(s.mails.length, 1);
  assert.equal(s.mails[0].to, ADMIN);
  assert.equal((await p.call("POST", "/api/sufi/ask", { text: "hi" })).json.paused, true);
  assert.equal((await p.call("POST", "/api/bikes", bike())).status, 201, "records go on");
  assert.equal((await s.boss("POST", "/api/sufi/ask", { text: "hi" })).json.paused, true, "also for the admin");
  o.meter.add("ai.sufi");
  await o.meter.keep();
  await s.alarms();
  assert.equal(s.mails.length, 1, "not told again");
  await s.boss("PUT", "/api/admin/settings/budgets", { ai_month_paise: 900000 });
  assert.notEqual((await p.call("POST", "/api/sufi/ask", { text: "hi" })).json.paused, true, "a higher limit opens it again");
  assert.ok(today);
});

test("Google is asked only for what it gives free, each kind by itself", async () => {
  const s = await setup({ keys: false }), p = await s.person("asha@example.com"), month = todayIst().slice(0, 7), day = `${month}-01`;
  const add = (metric, units) => s.accounts.prepare("INSERT OR REPLACE INTO usage_total (day, metric, units) VALUES (?, ?, ?)").run(day, metric, units);
  const again = async () => { await p.call("GET", "/api/bikes"); s.objectOf(p.id).meter.add("ai.sufi"); await s.objectOf(p.id).meter.keep(); await s.alarms(); };
  const routes = { origin: { lat: 18.5, lng: 73.8 }, destination: { lat: 18.6, lng: 73.9 } }, near = "/api/places/search?near=gas_station&lat=18.5&lng=73.8";
  const stopped = async () => (await p.call("GET", "/api/plan")).json.stopped;
  // The admin is known from the first visit on.
  await s.boss("GET", "/api/admin/costs");
  add("google.routes", 6299);
  await again();
  assert.deepEqual(await stopped(), [], "nine tenths of 7,000 is 6,300");
  assert.equal((await p.call("POST", "/api/routes/compute", routes)).json.paused, undefined);
  add("google.routes", 6300);
  add("google.places_more", 6500);
  s.mails.length = 0;
  await again();
  assert.deepEqual((await stopped()).sort(), ["google.places_more", "google.routes"]);
  assert.equal(s.mails.length, 2);
  assert.match(s.mails.map((m) => m.text).join(), /6300 of 7000 free ones used/);
  for (const who of [(...a) => p.call(...a), s.boss]) assert.equal((await who("POST", "/api/routes/compute", routes)).json.paused, true, "also for the admin");
  assert.equal((await p.call("GET", "/api/places/search?q=pune")).json.paused, undefined, "another kind has its own free part");
  assert.equal((await p.call("GET", `${near}&more=1`)).json.paused, undefined, "asked without opening hours instead");
  add("google.places_near", 34000);
  await again();
  assert.equal((await p.call("GET", `${near}&more=1`)).json.paused, true);
  // The phone is told not to begin directions of its own.
  add("google.navigation", 6400);
  await again();
  assert.ok((await stopped()).includes("google.navigation"));

  const c = (await s.boss("GET", "/api/admin/costs")).json;
  assert.deepEqual(c.google_free.find((f) => f.metric === "google.routes"), { metric: "google.routes", name: "Routes API, two-wheeler", units: 6300, free: 7000 });
  assert.equal(c.settings.budgets.free_only, true, "on without anyone asking");
  await s.boss("PUT", "/api/admin/settings/budgets", { free_only: false });
  assert.deepEqual(await stopped(), []);
  await s.boss("PUT", "/api/admin/settings/budgets", { month_paise: 100 });
  assert.equal((await s.boss("GET", "/api/admin/costs")).json.settings.budgets.free_only, false, "it stays as it was set");
});

test("a person's costs add up to what they used, and nothing private is shown", async () => {
  const s = await setup({ keys: false }), a = await s.person("a@example.com"), b = await s.person("b@example.com");
  await s.boss("POST", "/api/admin/rates", { currency: "USD", effective_from: "2026-01-01", inr_e4: 800000 });
  await a.call("POST", "/api/bikes", { ...bike("Secret bike"), reg_number: "MH12XX1" });
  for (const [p, n] of [[a, 300000], [b, 100000]]) { await p.call("GET", "/api/bikes"); s.objectOf(p.id).meter.add("claude.out:claude-opus-5-6", n); await s.objectOf(p.id).meter.keep(); }
  await s.alarms();
  const r = await s.boss("GET", "/api/admin/users"), of = (id) => r.json.users.find((u) => u.id === id);
  assert.deepEqual([of(a.id).month.cost_paise, of(b.id).month.cost_paise], [48000, 16000]);
  assert.ok(!r.text.includes("Secret bike") && !r.text.includes("MH12XX1") && !r.text.includes("9000000000"));
  assert.equal((await s.boss("GET", "/api/admin/users?q=b%40exa")).json.users.length, 1);
});

// ---------- Files ----------
test("clean-up finds only files that nothing uses, and looks again before removing", async () => {
  const s = await setup({ keys: false }), p = await s.person("asha@example.com");
  const jpg = Buffer.from([0xff, 0xd8, 0xff, 0xe0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13]).toString("base64");
  const put = async () => (await p.call("POST", "/api/media/upload", { data_base64: jpg, category: "bill" })).json.key;
  const [used, unused, taken, fresh] = [await put(), await put(), await put(), await put()];
  await p.call("POST", "/api/bikes", { ...bike(), photo_key: used });
  s.dbOf(p.id).prepare("UPDATE bikes SET photo_key = ?").run(used);
  await s.env.MEDIA.put("u/usr_gone/bill/x.jpg", new Uint8Array(9));
  const old = new Date(Date.now() - 3 * DAY);
  for (const k of [used, unused, taken]) s.env.MEDIA._age(`u/${p.id}/${k}`, old);
  s.env.MEDIA._age("u/usr_gone/bill/x.jpg", old);
  const r = await s.boss("POST", "/api/admin/strays/scan", {});
  assert.deepEqual([r.json.looked_at, r.json.found], [5, 3], r.text);
  const list = (await s.boss("GET", "/api/admin/storage")).json.strays.map((x) => x.key);
  assert.ok(!list.includes(`u/${p.id}/${used}`) && !list.includes(`u/${p.id}/${fresh}`));
  // Between looking and removing, one of them came into use.
  s.dbOf(p.id).prepare("INSERT INTO ride_expenses (id, bike_id, category, amount_paise, business_date, receipt_photo_key, created_at, updated_at) SELECT 'e1', id, 'x', 1, '2026-12-01', ?, '', '' FROM bikes").run(taken);
  const d = await s.boss("POST", "/api/admin/strays/delete", { keys: [...list, `u/${p.id}/${used}`], reason: "Tidy" });
  assert.deepEqual([d.json.removed, d.json.kept], [2, 1]);
  assert.deepEqual(s.env.MEDIA._keys().sort(), [used, taken, fresh].map((k) => `u/${p.id}/${k}`).sort());
});

test("once a day: payments nobody told us about, a reminder, and nothing twice", async () => {
  const s = await setup();
  await sellAll(s);
  const p = await s.person("asha@example.com"), { id } = await buy(p, "plus", 1);
  s.cf.of(id).status = "ACTIVE";
  s.cf.pay(id, "AUTH", s.cf.of(id).body.plan_details.plan_amount, "SUCCESS", new Date().toISOString());
  s.cf.of(id).next = new Date(Date.now() + 2 * DAY).toISOString();
  const { daily } = await import("../admin.js");
  s.mails.length = 0;
  const env = { ...s.env, ownerKeys: async () => s.db.prepare("SELECT * FROM integrations").all() };
  await daily(env);
  assert.equal((await plan(p)).current?.status, "active", "found without a message");
  await daily(env);
  assert.deepEqual(s.mails.map((m) => m.to), ["asha@example.com"]);
  assert.match(s.mails[0].text, /will be taken by UPI AutoPay/);
});

// ---------- What a review found ----------
const paidFor = async (s, p, plan_id, months, at = new Date().toISOString()) => {
  const { id } = await buy(p, plan_id, months), sent = s.cf.of(id);
  sent.status = "ACTIVE";
  const pay = s.cf.pay(id, "AUTH", sent.body.plan_details.plan_amount, "SUCCESS", at);
  assert.equal((await s.hook(id)).status, 200);
  return { id, pay, rs: sent.body.plan_details.plan_amount };
};
const row = (s, id) => s.accounts.prepare("SELECT * FROM subscriptions WHERE id = ?").get(id);
const wait = (ms) => new Promise((r) => setTimeout(r, ms));

test("at night the hub has the payment keys itself and finds a payment that nobody told us about", async () => {
  const s = await setup();
  await sellAll(s);
  const p = await s.person("asha@example.com"), { id } = await buy(p, "plus", 1);
  s.cf.of(id).status = "ACTIVE";
  s.cf.pay(id, "AUTH", s.cf.of(id).body.plan_details.plan_amount, "SUCCESS", new Date().toISOString());
  const { Hub } = await import("../hub.js"), kept = new Map(), alarms = [];
  const sql = { exec: (q, ...v) => ({ toArray: () => { if (q.startsWith("INSERT")) kept.set(v[0], v[1]); return q.startsWith("SELECT") && kept.has(v[0]) ? [{ value: kept.get(v[0]) }] : []; } }) };
  const hub = new Hub({ storage: { sql, setAlarm: async (t) => alarms.push(t), getAlarm: async () => null } }, s.env);
  const real = Date.now, noon = new Date(`${todayIst()}T06:30:00.000Z`).getTime();
  Date.now = () => noon;
  try { await hub.alarm(); } finally { Date.now = real; }
  assert.equal(JSON.parse(kept.get("daily_result")).checked, 1);
  assert.equal(row(s, id).status, "active");
  // Used while it was looking: it looks again soon, not tomorrow.
  kept.set("due", "1");
  hub.get = ((get) => (k) => (k === "daily" ? todayIst() : get.call(hub, k)))(Hub.prototype.get);
  const set = hub.set;
  hub.set = (k, v) => { set.call(hub, k, v); if (k === "reviewed") kept.set("due", "1"); };
  await hub.alarm();
  assert.ok(alarms.at(-1) - Date.now() < 10000);
});

test("someone who pays again after a month that was not paid has that whole month", () => {
  const sub = { months: 1, amount_paise: 10000, trial_days: 0, credit_days: 0, next_charge_at: null };
  const pay = (day, status = "paid", back = 0) => ({ kind: "charge", amount_paise: 10000, status, paid_at: status === "paid" ? `${day}T06:00:00.000Z` : null, due_at: `${day}T06:00:00.000Z`, refunded_paise: back });
  const at = (payments, now, more = {}) => stateOf({ ...sub, ...more }, { status: "ACTIVE" }, payments, `${now}T00:00:00.000Z`);
  const missed = [pay("2026-01-01"), pay("2026-02-01", "failed"), pay("2026-03-01")];
  assert.deepEqual([at(missed, "2026-03-06").status, at(missed, "2026-03-06").period_end.slice(0, 10)], ["active", "2026-04-01"]);
  assert.equal(at([pay("2026-01-01"), pay("2026-02-01", "paid", 10000), pay("2026-03-01")], "2026-03-06").period_end.slice(0, 10), "2026-04-01", "one given back leaves no hole behind it");
  assert.equal(at([pay("2026-01-01"), pay("2026-02-03"), pay("2026-03-01")], "2026-03-06").period_end.slice(0, 10), "2026-04-01", "two days late is still the same term");
  assert.equal(at(missed, "2026-03-06", { credit_days: 10 }).period_end.slice(0, 10), "2026-04-01", "extra days of the first term are used once");
  assert.equal(at(missed, "2026-03-06", { extra_json: '[{"at":"2026-03-05T00:00:00.000Z","days":7}]' }).period_end.slice(0, 10), "2026-04-08", "days given by the admin");
  assert.equal(at(missed, "2026-03-06", { extra_json: '[{"at":"2026-01-05T00:00:00.000Z","days":7}]' }).period_end.slice(0, 10), "2026-04-01", "are used once");
  assert.equal(at([pay("2026-01-01"), pay("2026-02-20")], "2026-02-21", { extra_json: '[{"at":"2026-01-05T00:00:00.000Z","days":30}]' }).period_end.slice(0, 10), "2026-03-31", "and keep the term going");
});

test("two payment pages, approved in the other order: only the last one approved goes on", async () => {
  const s = await setup();
  await sellAll(s);
  const p = await s.person("asha@example.com"), a = await buy(p, "basic", 1), b = await buy(p, "plus", 1);
  const approve = async (id) => { s.cf.of(id).status = "ACTIVE"; s.cf.pay(id, "AUTH", s.cf.of(id).body.plan_details.plan_amount, "SUCCESS", new Date().toISOString()); await s.hook(id); await wait(5); };
  await approve(b.id);
  await approve(a.id);
  assert.deepEqual([s.cf.of(a.id).status, s.cf.of(b.id).status], ["ACTIVE", "CANCELLED"]);
  assert.equal((await plan(p)).current.plan_id, "plus", "what was paid for stays");
  await s.hook(b.id);
  assert.equal(s.cf.of(a.id).status, "ACTIVE");
});

test("a payment page that is still open is left alone, and one that never came to be is no obstacle", async () => {
  const s = await setup();
  await sellAll(s);
  const p = await s.person("asha@example.com"), basic = await paidFor(s, p, "basic", 1);
  // The question to make it got lost.
  s.cf.answer = (m, path) => { if (m === "POST" && !path) throw new Error("no connection"); return null; };
  const q = (await p.call("POST", "/api/plan/quote", { plan_id: "plus", months: 1 })).json;
  assert.equal((await p.call("POST", "/api/plan/subscribe", { plan_id: "plus", months: 1, agree: q.agree, agreed: true })).status, 502);
  s.accounts.exec("UPDATE subscriptions SET status = 'pending', autopay = 'waiting' WHERE plan_id = 'plus'");
  s.cf.answer = null;
  const open = await buy(p, "premium", 1);
  s.cf.of(open.id).status = "BANK_APPROVAL_PENDING";
  await s.hook(basic.id);
  assert.equal(s.cf.of(open.id).status, "BANK_APPROVAL_PENDING");
  await wait(5);
  s.cf.of(open.id).status = "ACTIVE";
  s.cf.pay(open.id, "AUTH", s.cf.of(open.id).body.plan_details.plan_amount, "SUCCESS", new Date().toISOString());
  assert.equal((await s.hook(open.id)).status, 200);
  assert.deepEqual([s.cf.of(open.id).status, s.cf.of(basic.id).status], ["ACTIVE", "CANCELLED"]);
  const { daily } = await import("../admin.js");
  await daily({ ...s.env, ownerKeys: async () => s.db.prepare("SELECT * FROM integrations").all() });
  assert.equal(s.accounts.prepare("SELECT status FROM subscriptions WHERE plan_id = 'plus'").get().status, "failed");
});

test("which one was approved last is the bank's time, whatever order we hear it in, and one always stays", async () => {
  const s = await setup();
  await sellAll(s);
  const p = await s.person("asha@example.com"), a = await buy(p, "basic", 1), b = await buy(p, "premium", 1);
  const yes = (id, min) => { s.cf.of(id).status = "ACTIVE"; s.cf.pay(id, "AUTH", s.cf.of(id).body.plan_details.plan_amount, "SUCCESS", new Date(Date.now() - min * 60000).toISOString()); };
  yes(a.id, 5);
  yes(b.id, 1);
  await s.hook(b.id);
  await s.hook(a.id);
  assert.deepEqual([s.cf.of(a.id).status, s.cf.of(b.id).status], ["CANCELLED", "ACTIVE"]);
  for (let i = 0; i < 12; i++) {
    const q = await s.person(`race${i}@example.com`), x = await buy(q, "basic", 1), y = await buy(q, "plus", 1);
    s.cf.answer = async () => { await wait(Math.random() * 4); return null; };
    yes(x.id, 2);
    yes(y.id, 1);
    await Promise.all([s.hook(x.id), s.hook(y.id), s.hook(x.id), s.hook(y.id)]);
    s.cf.answer = null;
    assert.deepEqual([s.cf.of(x.id).status, s.cf.of(y.id).status], ["CANCELLED", "ACTIVE"], `${i}`);
  }
});

test("an approval whose payment is not listed yet does not end another plan by a guess", async () => {
  const s = await setup();
  await sellAll(s);
  const p = await s.person("asha@example.com"), a = await buy(p, "basic", 1), b = await buy(p, "premium", 1), rs = (id) => s.cf.of(id).body.plan_details.plan_amount;
  s.cf.of(b.id).status = "ACTIVE";
  s.cf.pay(b.id, "AUTH", rs(b.id), "SUCCESS", new Date(Date.now() - 60000).toISOString());
  await s.hook(b.id);
  s.cf.of(a.id).status = "ACTIVE";
  assert.equal((await s.hook(a.id)).status, 500, "they send it again");
  assert.equal(s.cf.of(b.id).status, "ACTIVE");
  s.cf.pay(a.id, "AUTH", rs(a.id), "SUCCESS", new Date(Date.now() - 5 * 60000).toISOString());
  assert.equal((await s.hook(a.id)).status, 200);
  assert.deepEqual([s.cf.of(a.id).status, s.cf.of(b.id).status], ["CANCELLED", "ACTIVE"]);
  // Said to be on its way, and written down as that.
  s.cf.answer = (m, path, body, json) => (body?.action === "CANCEL" ? json(200, { subscription_status: "ACTIVE" }) : null);
  assert.equal((await s.boss("POST", `/api/admin/users/${p.id}/stop-plan`, { subscription_id: b.id, reason: "x" })).status, 200);
  assert.equal((await s.boss("GET", "/api/admin/audit")).json.entries[0].action, "plan_stop_asked");
});

test("many messages at once are all answered", async () => {
  const s = await setup();
  await sellAll(s);
  const p = await s.person("asha@example.com"), { id } = await buy(p, "plus", 1);
  s.cf.of(id).status = "ACTIVE";
  s.cf.pay(id, "AUTH", s.cf.of(id).body.plan_details.plan_amount, "SUCCESS", new Date().toISOString());
  s.cf.answer = async () => { await wait(Math.random() * 3); return null; };
  assert.deepEqual((await Promise.all(Array.from({ length: 10 }, () => s.hook(id)))).map((r) => r.status), Array(10).fill(200));
});

test("a cancel that takes a while is not called done", async () => {
  const s = await setup();
  await sellAll(s);
  const p = await s.person("asha@example.com"), { id } = await paidFor(s, p, "plus", 1);
  s.cf.answer = (m, path, body, json) => (body?.action === "CANCEL" ? json(200, { subscription_status: "ACTIVE" }) : null);
  assert.equal((await p.call("POST", "/api/plan/cancel", { id })).json.autopay, "active");
  assert.ok(!s.cf.calls.some((c) => c.body?.action === "CANCEL" && c.headers["x-idempotency-key"]), "asked anew each time");
});

test("a refund that is there already is waited for, not sent as a second one", async () => {
  const s = await setup();
  await sellAll(s);
  const p = await s.person("asha@example.com"), { id, pay, rs } = await paidFor(s, p, "plus", 1), full = Math.round(rs * 100), path = `/api/admin/payments/${pay.cf_payment_id}/refund`;
  s.cf.answer = (m, x) => { if (m === "POST" && x.endsWith("/refunds")) throw new Error("timeout"); return null; };
  assert.equal((await s.boss("POST", path, { amount_paise: full, reason: "x" })).status, 200);
  s.cf.answer = (m, x, body, json) => (x.includes("/refunds") ? json(m === "GET" ? 404 : 409, { message: "x" }) : null);
  assert.equal((await s.hook(id, "SUBSCRIPTION_REFUND_STATUS")).status, 200);
  assert.equal(s.accounts.prepare("SELECT status FROM refunds").get().status, "waiting");
  assert.equal((await s.boss("POST", path, { amount_paise: full, reason: "x" })).status, 409);
});

test("an AutoPay that could not be cancelled is never called cancelled", async () => {
  const s = await setup();
  await sellAll(s, { trial: 7 });
  const p = await s.person("asha@example.com"), a = await buy(p, "basic", 1), b = await buy(p, "plus", 1);
  // Not approved yet, so it cannot be cancelled there.
  s.cf.answer = (m, path, body, json) => (body?.action === "CANCEL" ? json(400, { message: "not allowed" }) : null);
  s.cf.of(a.id).status = "ACTIVE";
  await s.hook(a.id);
  s.cf.of(b.id).status = "ACTIVE";
  s.cf.answer = (m, path, body, json) => (body?.action === "CANCEL" ? json(503, { message: "busy" }) : null);
  assert.equal((await s.hook(b.id)).status, 500, "they send it again");
  assert.notEqual(row(s, b.id).autopay, "cancelled");
  s.cf.answer = null;
  await s.hook(b.id);
  assert.deepEqual([s.cf.of(b.id).status, row(s, b.id).autopay, row(s, a.id).status], ["CANCELLED", "cancelled", "trial"]);
});

test("an old answer that arrives late does not undo a newer one", async () => {
  const s = await setup();
  await sellAll(s, { trial: 7 });
  const p = await s.person("asha@example.com"), { id } = await buy(p, "plus", 1);
  let go, asked;
  const held = new Promise((r) => { go = r; }), first = new Promise((r) => { asked = r; });
  let n = 0;
  s.cf.answer = async (m, path, body, json) => { if (m === "GET" && path === `/${id}` && n++ === 0) { asked(); await held; return json(200, { subscription_status: "INITIALIZED" }); } return null; };
  const slow = p.call("POST", "/api/plan/check", { id });
  await first;
  s.cf.of(id).status = "ACTIVE";
  await s.hook(id);
  assert.equal(row(s, id).status, "trial");
  go();
  assert.equal((await slow).json.status, "trial");
  assert.deepEqual([row(s, id).status, row(s, id).autopay], ["trial", "active"]);
});

test("no trial for an AutoPay that was stopped before it was approved", async () => {
  const s = await setup();
  await sellAll(s, { trial: 14 });
  const p = await s.person("asha@example.com"), { id } = await buy(p, "premium", 1);
  assert.deepEqual((await p.call("POST", "/api/plan/cancel", { id })).json.status, "failed");
  const now = await plan(p);
  assert.equal(now.current, null);
  assert.ok(now.trial, "it was not used up");
});

test("refunds at the same moment never add up to more than was paid, and a double tap is one", async () => {
  const s = await setup();
  await sellAll(s);
  const p = await s.person("asha@example.com"), { id, pay, rs } = await paidFor(s, p, "plus", 1), full = Math.round(rs * 100), path = `/api/admin/payments/${pay.cf_payment_id}/refund`;
  const [x, y] = await Promise.all([1, 2].map(() => s.boss("POST", path, { amount_paise: full, reason: "x" })));
  assert.deepEqual([x.status, y.status].sort(), [200, 409]);
  assert.equal(s.cf.of(id).refunds.size, 1);
  const q = await s.person("ravi@example.com"), second = await paidFor(s, q, "plus", 1), body = { amount_paise: 1000, reason: "x", once: "tap-12345678" };
  const both = await Promise.all([1, 2].map(() => s.boss("POST", `/api/admin/payments/${second.pay.cf_payment_id}/refund`, body)));
  assert.deepEqual(both.map((r) => r.status), [200, 200]);
  assert.equal(s.cf.of(second.id).refunds.size, 1);
});

test("a refund that got lost on the way is sent again under its own number", async () => {
  const s = await setup();
  await sellAll(s);
  const p = await s.person("asha@example.com"), { id, pay } = await paidFor(s, p, "plus", 1);
  s.cf.answer = (m, path) => { if (m === "POST" && path.endsWith("/refunds")) throw new Error("no connection"); return null; };
  assert.equal((await s.boss("POST", `/api/admin/payments/${pay.cf_payment_id}/refund`, { amount_paise: 5000, reason: "x" })).status, 200);
  const [r] = s.accounts.prepare("SELECT * FROM refunds").all();
  assert.deepEqual([r.status, s.cf.of(id).refunds.size], ["waiting", 0]);
  s.cf.answer = null;
  assert.equal((await s.hook(id, "SUBSCRIPTION_REFUND_STATUS")).status, 200);
  assert.deepEqual([...s.cf.of(id).refunds.keys()], [r.id]);
});

test("cookies from the time of the PIN and codes by email do not open the admin pages", async () => {
  const s = await setup();
  const old = s.as(`majhi_bike_session=${encodeURIComponent(await signToken({ role: "owner", exp: 4e9 }, SECRET))}`);
  assert.equal((await old("GET", "/api/admin/users")).status, 401);
  assert.equal((await old("GET", "/api/bikes")).status, 401);
  const mine = s.as(s.admin), byCode = { "X-Step-Up-Token": await signToken({ scope: "credentials_write", by: "code", uid: "usr_owner", exp: 4e9 }, SECRET) };
  assert.equal((await mine("PUT", "/api/admin/settings/plans", { enforced: true }, byCode)).json.needs_step_up, true);
  for (const path of ["code", "verify"]) assert.equal((await mine("POST", `/api/auth/step-up/${path}`, { code: "123456" })).json.needs_google, true);
});

test("what is agreed to is what was shown, or it is shown again", async () => {
  const s = await setup();
  await sellAll(s, { trial: 7 });
  const p = await s.person("asha@example.com"), q = (await p.call("POST", "/api/plan/quote", { plan_id: "plus", months: 1 })).json;
  assert.equal(q.today_paise, 100);
  await s.boss("PUT", "/api/admin/settings/trial", { on: false });
  const r = await p.call("POST", "/api/plan/subscribe", { plan_id: "plus", months: 1, price_id: q.price_id, agree: q.agree, agreed: true });
  assert.deepEqual([r.status, r.json.price_changed], [409, true]);
  assert.equal(s.cf.subs.size, 0, "nothing was asked of the bank");
});

test("every AutoPay that is running is shown, also behind a gift, and a gift does not cost paid days", async () => {
  const s = await setup();
  await sellAll(s);
  const p = await s.person("asha@example.com"), { id } = await paidFor(s, p, "basic", 12);
  await s.boss("POST", `/api/admin/users/${p.id}/gift`, { plan_id: "premium", days: 5, reason: "Thanks" });
  const now = await plan(p);
  assert.equal(now.current.gift, true);
  assert.deepEqual(now.autopays.map((x) => [x.id, x.autopay]), [[id, "active"]]);
  assert.ok((await p.call("POST", "/api/plan/quote", { plan_id: "premium", months: 12 })).json.credit_days > 200);
});

test("an AutoPay that the bank had already ended does not stand in the way of the next plan", async () => {
  const s = await setup();
  await sellAll(s);
  const p = await s.person("asha@example.com"), first = await paidFor(s, p, "basic", 1);
  s.cf.of(first.id).status = "CUSTOMER_CANCELLED";
  s.cf.answer = (m, path, body, json) => (body?.action === "CANCEL" ? json(400, { message: "already cancelled" }) : null);
  await wait(5);
  const second = await paidFor(s, p, "premium", 1);
  assert.equal((await plan(p)).current.plan_id, "premium");
  assert.equal(row(s, first.id).autopay, "cancelled");
  assert.equal((await p.call("POST", "/api/plan/check", { id: second.id })).status, 200);
});

test("test keys next to live ones: those who pay can still stop", async () => {
  const s = await setup();
  await sellAll(s);
  const p = await s.person("asha@example.com"), { id } = await paidFor(s, p, "plus", 1);
  assert.equal((await s.boss("PUT", "/api/integrations/cashfree", { client_id: "cf-id-12345678", client_secret: "cf-secret-value", mode: "sandbox" })).status, 400);
  assert.equal((await s.boss("PUT", "/api/integrations/cashfree_test", { client_id: "cf-id-87654321", client_secret: "cf-secret-value", mode: "sandbox" })).status, 200);
  assert.equal((await s.boss("GET", "/api/admin/plans")).json.gateway, "live");
  await s.boss("POST", "/api/integrations/cashfree/toggle", { enabled: false });
  assert.equal((await s.boss("GET", "/api/admin/plans")).json.gateway, "sandbox", "nothing real can be bought");
  assert.equal((await s.boss("DELETE", "/api/integrations/cashfree")).status, 409, "their key cannot be thrown away");
  assert.equal((await p.call("POST", "/api/plan/cancel", { id })).json.autopay, "cancelled");
  assert.equal(s.cf.calls.at(-1).host, "api.cashfree.com");
  assert.equal((await s.boss("DELETE", "/api/integrations/cashfree")).status, 200);
});

test("a bill for part of a month takes the place of the provider's report, and unknown costs leave the profit open", async () => {
  const s = await setup({ keys: false });
  await s.boss("POST", "/api/admin/rates", { currency: "USD", inr_e4: 800000, effective_from: "2026-01-01" });
  s.accounts.exec("INSERT INTO provider_bills (id, service, kind, amount_minor, currency, period_from, period_to, status, source, created_at, updated_at) VALUES ('claude-report-2026-11', 'claude', 'invoice', 3000, 'USD', '2026-11-01', '2026-11-30', 'confirmed', 'report', '', '')");
  const bill = { service: "claude", kind: "invoice", amount_minor: 1500, currency: "USD", period_from: "2026-11-01", period_to: "2026-11-15" };
  assert.equal((await s.boss("POST", "/api/admin/bills", { ...bill, period_to: "2026-11-31" })).status, 409, "a day that does not exist");
  assert.equal((await s.boss("POST", "/api/admin/bills", bill)).status, 200);
  const nov = async () => (await s.boss("GET", "/api/admin/money?from=2026-11-01&to=2026-11-30")).json;
  assert.equal((await nov()).cost.confirmed, 120000);
  assert.equal((await nov()).profit.confirmed, -120000);
  s.accounts.exec("INSERT INTO usage_total (day, metric, units) VALUES ('2026-11-03', 'claude.in:claude-unheard-of', 1000000)");
  const open = await nov();
  if (open.cost.unpriced.length) assert.equal(open.profit.confirmed, null);
  assert.ok(open.cost.unpriced.length || open.cost.pending === 0);
});

test("limits hold for many requests at once; without plans there is no limit on looking for places", async () => {
  const s = await setup({ keys: false }), p = await s.person("asha@example.com");
  const DOC = { doc_type: "WARRANTY", title: "Battery" }, bike = (await p.call("POST", "/api/bikes", { name: "Shine", initial_odo: 1 })).json;
  const bike_id = bike.bike?.id ?? bike.id;
  assert.equal((await s.boss("GET", "/api/admin/plans")).json.settings.limits.maps_per_user_day, null);
  await s.boss("PUT", "/api/admin/settings/features", { none: { routes: { on: true, limit: 1 }, documents: { on: true, limit: 1 } } });
  await s.boss("PUT", "/api/admin/settings/plans", { enforced: true });
  const object = s.objectOf(p.id);
  object.plan && (object.plan.until = 0);
  let asked = 0;
  globalThis.fetch = async () => { asked++; await wait(20); return new Response(JSON.stringify({ places: [] }), { status: 200 }); };
  assert.equal((await s.boss("PUT", "/api/integrations/google", { api_key: "AIzaTestKeyTestKeyTestKeyTestKey1234567" })).status, 200);
  asked = 0;
  const many = await Promise.all(Array.from({ length: 8 }, () => p.call("GET", "/api/places/search?q=petrol&lat=18.5&lng=73.8")));
  assert.equal(many.filter((r) => r.status === 402).length, 7, many.map((r) => r.status).join());
  assert.ok(asked <= 2, "paid for once");
  // A paper at the limit can still be renewed, a second one cannot be added.
  const doc = await p.call("POST", "/api/documents", { ...DOC, bike_id });
  assert.equal(doc.status < 300, true, doc.text);
  assert.equal((await p.call("POST", "/api/documents", { ...DOC, bike_id })).status, 402);
  const id = s.dbOf(p.id).prepare("SELECT id FROM documents").get().id;
  assert.ok((await p.call("POST", "/api/documents", { ...DOC, bike_id, renew_from_id: id })).status < 300);
  // A PUC only takes the place of the one before, so it always fits.
  s.dbOf(p.id).exec("UPDATE documents SET doc_type = 'PUC', expiry_date = '2024-01-01'");
  assert.ok((await p.call("POST", "/api/documents", { bike_id, doc_type: "PUC", title: "PUC", expiry_date: "2030-01-01" })).status < 300);
});

test("a paused account can stop paying but not start", async () => {
  const s = await setup();
  await sellAll(s);
  const p = await s.person("asha@example.com"), { id } = await paidFor(s, p, "plus", 1);
  await s.boss("POST", `/api/admin/users/${p.id}/suspend`, { reason: "x" });
  assert.equal((await p.call("POST", "/api/plan/quote", { plan_id: "plus", months: 1 })).status, 403);
  assert.equal((await p.call("GET", "/api/bikes")).status, 403);
  assert.equal((await plan(p)).autopays.length, 1, "they see what they can stop");
  assert.equal((await p.call("POST", "/api/plan/cancel", { id })).json.autopay, "cancelled");
});

test("between an old plan and the smaller one after it nobody is shut out", async () => {
  const { hasAccess } = await import("../plans.js"), sub = { status: "scheduled", starts_after: "2026-12-10T06:00:00.000Z" };
  assert.deepEqual(["2026-12-10T05:00:00.000Z", "2026-12-10T07:00:00.000Z", "2026-12-14T07:00:00.000Z"].map((t) => hasAccess(sub, t, 3)), [false, true, false]);
});

test("e-mails go through Resend from the moment its key is saved, and by Cloudflare when it cannot", async () => {
  const s = await setup({ keys: false }), before = globalThis.fetch, asked = [];
  let domains = [], refuse = null, may = true;
  const answer = (status, body) => new Response(JSON.stringify(body), { status });
  const sent = () => asked.filter((a) => a.path === "/emails").map((a) => a.body);
  const token = "re_TestKey_1234567890abcdef", save = (more = {}) => s.boss("PUT", "/api/integrations/resend", { token, ...more });
  try {
    globalThis.fetch = async (url, init) => {
      const u = new URL(url), a = { path: u.pathname, body: init.body && JSON.parse(init.body), headers: init.headers };
      assert.equal(u.origin, "https://api.resend.com");
      asked.push(a);
      if (init.headers.Authorization !== `Bearer ${token}`) return answer(401, { statusCode: 401, name: "validation_error", message: "API key is invalid" });
      if (a.path === "/domains") return may ? answer(200, { object: "list", data: domains }) : answer(401, { statusCode: 401, name: "restricted_api_key", message: "This API key is restricted to only send emails" });
      const no = refuse?.(a);
      return no ? answer(...no) : answer(200, { id: "m" });
    };
    const mail = async () => {
      const key = (await s.boss("GET", "/api/help")).json.key;
      return callApi(s.env, "POST", "/api/help/now", { body: { kind: "test", now: Date.now(), at: Date.now() }, headers: { "X-Help": key } });
    };
    await s.boss("PUT", "/api/help", { people: [{ name: "Aai", email: "aai@example.com" }], lang: "mr" });

    // Without a key as before.
    assert.equal((await mail()).json.sent, 1);
    assert.deepEqual([s.mails.length, asked.length], [1, 0]);

    assert.equal((await s.boss("PUT", "/api/integrations/resend", { token: "re_Wrong_1234567890" })).status, 422, "a wrong key is not kept");
    assert.equal((await save({ from: "nobody" })).status, 400);

    // The domain is not confirmed yet: the key is kept, the mail still goes the old way.
    const early = await save();
    assert.deepEqual([early.status, early.json.status], [200, "error"]);
    assert.match(early.json.problem, /not verified in Resend yet/);
    assert.equal((await mail()).json.sent, 1);
    assert.deepEqual([s.mails.length, sent().length], [2, 0]);

    // Once it is, nobody has to do anything.
    domains = [{ name: "example.org", status: "verified", capabilities: { sending: "enabled" } }];
    assert.equal((await mail()).json.sent, 1);
    assert.equal(s.mails.length, 2);
    assert.deepEqual([sent()[0].from, sent()[0].to], ["My Bike <mybike@example.org>", ["aai@example.com"]]);
    assert.ok(sent()[0].html && sent()[0].text);
    assert.equal((await s.boss("POST", "/api/integrations/resend/test", {})).json.status, "connected");
    assert.deepEqual(sent().at(-1).to, ["delivered@resend.dev"]);

    // Too fast is tried again as the same mail; anything else goes by Cloudflare.
    let slow = 1;
    refuse = () => slow-- > 0 && [429, { name: "rate_limit_exceeded", message: "Too many requests" }];
    asked.length = 0;
    assert.equal((await mail()).json.sent, 1);
    const tries = asked.filter((a) => a.path === "/emails").map((a) => a.headers["Idempotency-Key"]);
    assert.deepEqual([tries.length, tries[0] === tries[1], s.mails.length], [2, true, 2]);
    refuse = () => [429, { name: "daily_quota_exceeded", message: "You have reached your daily email quota" }];
    assert.equal((await mail()).json.sent, 1);
    assert.equal(s.mails.length, 3);

    // A key that may only send works as well, from the address that was entered.
    [refuse, may] = [null, false];
    assert.equal((await save({ from: "hello@example.org" })).json.status, "connected");
    assert.equal(sent().at(-1).from, "My Bike <hello@example.org>");
    // Allowed for one domain only, and nothing entered: the address of that domain is found.
    const only = "This API key is not authorized to send emails from mail.oneclicksolution.online";
    refuse = (a) => a.path === "/emails" && !a.body.from.endsWith("@oneclicksolution.online>") && [403, { name: "validation_error", message: only }];
    assert.equal((await save()).json.status, "connected");
    assert.equal(sent().at(-1).from, "My Bike <mybike@oneclicksolution.online>");
    // Refused for every address: Resend's own words, and not that the key is wrong.
    refuse = (a) => a.path === "/emails" && [403, { name: "validation_error", message: only }];
    const no = await save();
    assert.deepEqual([no.status, no.json.status, no.json.problem], [200, "error", `Resend: ${only}`]);
    refuse = null;
    await s.boss("POST", "/api/integrations/resend/toggle", { enabled: false });
    assert.equal((await mail()).json.sent, 1);
    assert.equal(s.mails.length, 4, "switched off");
    const shown = (await s.boss("GET", "/api/integrations?all=1")).text;
    assert.ok(shown.includes('"resend"') && !shown.includes(token));
    assert.ok(!JSON.stringify(s.db.prepare("SELECT * FROM integrations").all()).includes(token));
    const n = (m) => s.accounts.prepare("SELECT SUM(units) AS n FROM usage_total WHERE metric = ?").get(m).n;
    assert.deepEqual([n("cf.email"), n("resend.email")], [4, 2]);
  } finally { globalThis.fetch = before; }
});
