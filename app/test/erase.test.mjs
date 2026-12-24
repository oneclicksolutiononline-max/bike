// Deleting one's own records and account, taking it back, and what the admin may do.
import assert from "node:assert/strict";
import test from "node:test";
import { authCookie, callApi, newPerson, setupEnv } from "./support.mjs";

const DAY = 864e5;
async function someone(t, email = "asha@example.com") {
  const { cookie, id } = await newPerson(t, email);
  const api = (m, p, body) => callApi(t.env, m, p, { cookie, body });
  const bike = (await api("POST", "/api/bikes", { name: "Shine 125", initial_odo_km: 1000, initial_fuel_l: 5, tank_capacity_l: 10, expected_mileage: 50, default_fuel_price: 100 })).json;
  const bike_id = bike.bike?.id ?? bike.id;
  assert.ok(bike_id, JSON.stringify(bike));
  const ride = await api("POST", "/api/rides/add", { bike_id, distance_km: 40, client_ride_id: `c-${email}` });
  assert.ok(ride.status < 300, ride.text);
  for (const [p, b] of [["/api/fuel", { bike_id, amount: 500, rate: 100, pump_name: "City", client_id: "f1" }], ["/api/income", { bike_id, amount: 300, source: "other" }], ["/api/expenses", { bike_id, amount: 20, category: "parking" }],
    ["/api/maintenance", { bike_id, vendor_name: "Sample Garage", items: [{ item_name: "Chain", qty: 1, unit_rate: 700 }] }], ["/api/services", { bike_id, title: "Oil", due_date: "2030-01-01" }]]) {
    const r = await api("POST", p, b);
    assert.ok(r.status < 300, `${p} ${r.text}`);
  }
  const db = t.dbOf(id), now = new Date().toISOString();
  const photo = async (key) => { db.prepare("INSERT INTO media_files VALUES (?, ?, 'x', 'image/webp', 3, ?)").run(key, bike_id, now); await t.env.MEDIA.put(`u/${id}/${key}`, new Uint8Array([1, 2, 3])); };
  for (const k of ["rc/front.webp", "bill/one.webp", "profile/me.webp"]) await photo(k);
  t.accounts.prepare("UPDATE users SET photo_key = 'profile/me.webp' WHERE id = ?").run(id);
  db.prepare("INSERT INTO documents (id, bike_id, doc_type, title, file_key, created_at, updated_at) VALUES ('doc1', ?, 'rc', 'RC', 'rc/front.webp', ?, ?)").run(bike_id, now, now);
  const person = await api("POST", "/api/people", { bike_id, name: "Ravi" });
  assert.ok(person.status < 300, person.text);
  return { cookie, id, api, bike_id, db, email };
}
const all = (db, q, ...a) => db.prepare(q).all(...a);
const files = (t, id) => t.env.MEDIA._keys().filter((k) => k.startsWith(`u/${id}/`)).sort();
/** The night after [days]. */
async function later(t, days) {
  t.accounts.prepare("UPDATE deletions SET erase_at = strftime('%Y-%m-%dT%H:%M:%fZ', erase_at, ?)").run(`-${days} days`);
  const { sweep } = await import("../erase.js");
  return sweep(t.env);
}
const signIn = async (t, email) => {
  await callApi(t.env, "POST", "/api/auth/code", { body: { email }, headers: { "CF-Connecting-IP": `${email}${Math.random()}` } });
  return callApi(t.env, "POST", "/api/auth/code/verify", { body: { email, code: t.mails.at(-1).subject.slice(0, 6) } });
};
const paying = (t, id) => t.accounts.prepare("INSERT INTO subscriptions (id, user_id, plan_id, provider, mode, status, autopay, months, amount_paise, period_start, period_end, created_at, updated_at) VALUES (?, ?, 'plus', 'cashfree', 'live', 'active', 'cancelled', 1, 9900, ?, ?, ?, ?)")
  .run(`sub-${id}`, id, new Date().toISOString(), new Date(Date.now() + 20 * DAY).toISOString(), new Date().toISOString(), new Date().toISOString());
async function boss(t) {
  const { cookie, id } = await newPerson(t, "boss@example.com", "Boss");
  t.accounts.prepare("UPDATE users SET google_sub = 'g-boss' WHERE id = ?").run(id);
  t.accounts.prepare("INSERT INTO super_admin (one, user_id, google_sub, bound_at) VALUES (1, ?, 'g-boss', '')").run(id);
  const { signToken } = await import("../user_api.js");
  const proof = await signToken({ scope: "credentials_write", by: "google", uid: id, exp: Math.floor(Date.now() / 1000) + 300 }, t.env.SESSION_SECRET);
  return { id, cookie, api: (m, p, body, sure = true) => callApi(t.env, m, `/api/admin/${p}`, { cookie, body, headers: sure ? { "X-Step-Up-Token": proof } : {} }) };
}

test("starting afresh: the records go, the vehicle stays with its papers, and all can come back", async () => {
  const t = await setupEnv(), p = await someone(t);
  const before = (await p.api("GET", "/api/erase")).json;
  assert.deepEqual([before.counts.trips, before.counts.petrol, before.counts.bills, before.counts.photos, before.counts.vehicles, before.days, before.can_close], [1, 1, 1, 3, 1, 7, true]);
  const home = (await p.api("GET", `/api/dashboard?bike_id=${p.bike_id}`)).json;
  assert.equal((await p.api("POST", "/api/erase", {})).status, 400, "not without the word");
  const r = await p.api("POST", "/api/erase", { confirm: "DELETE" });
  assert.equal(r.status, 200, r.text);
  assert.equal(r.json.waiting.trips, 1);
  const left = (await p.api("GET", "/api/erase")).json.counts;
  assert.deepEqual([left.trips, left.petrol, left.bills, left.expenses, left.income, left.services, left.vehicles, left.documents, left.people, left.photos], [0, 0, 0, 0, 0, 0, 1, 1, 1, 2]);
  const fresh = (await p.api("GET", `/api/dashboard?bike_id=${p.bike_id}`)).json;
  assert.equal(fresh.current_odo_m, home.current_odo_m, "the meter goes on");
  assert.equal(all(p.db, "SELECT * FROM audit_logs").length + all(p.db, "SELECT * FROM idempotency_keys").length, 0);
  assert.equal(files(t, p.id).length, 3, "the files wait too");
  // Something new, at the same garage, and then everything back.
  assert.ok((await p.api("POST", "/api/rides/add", { bike_id: p.bike_id, distance_km: 5, client_ride_id: "new" })).status < 300);
  assert.ok((await p.api("POST", "/api/maintenance", { bike_id: p.bike_id, vendor_name: "sample garage", items: [{ item_name: "Chain", qty: 1, unit_rate: 800 }] })).status < 300);
  assert.equal((await p.api("POST", "/api/erase/undo", {})).status, 200);
  const back = (await p.api("GET", "/api/erase")).json;
  assert.deepEqual([back.counts.trips, back.counts.petrol, back.counts.bills, back.counts.photos, back.waiting], [2, 1, 2, 3, null]);
  assert.equal(all(p.db, "SELECT DISTINCT vendor_id FROM maintenance_bills").length, 1, "one garage, not two");
  assert.equal(all(p.db, "SELECT * FROM maintenance_bills WHERE vendor_id NOT IN (SELECT id FROM vendors)").length, 0);
  assert.equal((await p.api("GET", `/api/dashboard?bike_id=${p.bike_id}`)).json.current_odo_m, home.current_odo_m + 5000);
  assert.equal(all(p.db, "SELECT name FROM sqlite_master WHERE name LIKE 'gone_%'").length, 0);
  assert.equal(all(t.accounts, "SELECT * FROM deletions").length, 0);
  assert.equal((await p.api("POST", "/api/erase/undo", {})).status, 410);
});

test("after seven days the records are gone for good, files too; twice in that time is one", async () => {
  const t = await setupEnv(), p = await someone(t);
  await p.api("POST", "/api/erase", { confirm: "DELETE" });
  await p.api("POST", "/api/rides/add", { bike_id: p.bike_id, distance_km: 7, client_ride_id: "second" });
  assert.equal((await p.api("POST", "/api/erase", { confirm: "DELETE", keep_vehicles: false })).json.waiting.trips, 2);
  assert.equal((await p.api("GET", "/api/erase")).json.counts.vehicles, 0);
  assert.deepEqual(await later(t, 6.9), { done: 0, left: 0 });
  assert.equal(files(t, p.id).length, 3);
  assert.deepEqual(await later(t, 0.2), { done: 1, left: 0 });
  assert.deepEqual(files(t, p.id), [`u/${p.id}/profile/me.webp`], "their own photo is part of the account");
  assert.equal(all(p.db, "SELECT name FROM sqlite_master WHERE name LIKE 'gone_%'").length, 0);
  assert.equal(all(t.accounts, "SELECT * FROM vehicle_links").length, 0);
  assert.equal((await p.api("GET", "/api/profile")).status, 200, "still signed in");
});

test("at once means at once, and a trip under way comes first", async () => {
  const t = await setupEnv(), p = await someone(t);
  p.db.prepare("UPDATE rides SET status = 'open'").run();
  assert.equal((await p.api("POST", "/api/erase", { confirm: "DELETE" })).json.riding, true);
  assert.equal((await p.api("POST", "/api/account/close", { confirm: "DELETE" })).json.riding, true);
  p.db.prepare("UPDATE rides SET status = 'closed'").run();
  const r = await p.api("POST", "/api/erase", { confirm: "DELETE", now: true });
  assert.equal(r.json.waiting, null, r.text);
  assert.deepEqual(files(t, p.id), [`u/${p.id}/profile/me.webp`, `u/${p.id}/rc/front.webp`]);
  assert.equal((await p.api("POST", "/api/erase/undo", {})).status, 410);
});

test("a deleted account is closed at once and comes back by signing in", async () => {
  const t = await setupEnv(), p = await someone(t), other = await someone(t, "other@example.com");
  const link = all(p.db, "SELECT token FROM people")[0].token;
  const r = await p.api("POST", "/api/account/close", { confirm: "DELETE" });
  assert.equal(r.status, 200, r.text);
  assert.equal(Math.round((Date.parse(r.json.erase_at) - Date.now()) / DAY), 7);
  assert.equal((await p.api("GET", "/api/dashboard")).status, 401);
  assert.equal((await p.api("GET", "/api/profile")).status, 401);
  assert.equal((await callApi(t.env, "GET", "/api/ride", { headers: { "X-Ride": link, "X-Ride-Phone": "a".repeat(24) } })).status, 410, "its links are over");
  const again = await signIn(t, p.email);
  assert.equal(again.status, 403);
  assert.ok(again.json.closed.token);
  assert.equal(again.setCookie, null);
  const back = await callApi(t.env, "POST", "/api/auth/reopen", { body: { token: again.json.closed.token, what: "back" } });
  assert.equal(back.status, 200, back.text);
  const seen = await callApi(t.env, "GET", "/api/erase", { cookie: back.setCookie.split(";")[0] });
  assert.equal(seen.json.counts.trips, 1);
  assert.equal((await callApi(t.env, "POST", "/api/auth/reopen", { body: { token: again.json.closed.token, what: "new" } })).status, 401, "an old answer cannot delete it");
  assert.equal((await other.api("GET", "/api/erase")).json.counts.trips, 1);
});

test("after the days nothing is left of the account, but the used trial and the payments", async () => {
  const t = await setupEnv(), p = await someone(t), other = await someone(t, "other@example.com");
  t.accounts.prepare("INSERT INTO trials (user_id, subscription_id, started_at) VALUES (?, 's1', '2026-01-01')").run(p.id);
  t.accounts.prepare("INSERT INTO usage_user (month, user_id, metric, units) VALUES ('2026-12', ?, 'ai.sufi', 3)").run(p.id);
  for (const s of ["s1", "s2"]) t.accounts.prepare("INSERT INTO subscriptions (id, user_id, plan_id, provider, mode, status, created_at, updated_at) VALUES (?, ?, 'plus', 'cashfree', 'live', 'ended', '', '')").run(s, p.id);
  t.accounts.prepare("INSERT INTO payments (id, subscription_id, user_id, mode, kind, amount_paise, status, created_at, updated_at) VALUES ('pay', 's1', ?, 'live', 'charge', 9900, 'paid', '', '')").run(p.id);
  await p.api("POST", "/api/account/close", { confirm: "DELETE" });
  assert.deepEqual(await later(t, 7.1), { done: 1, left: 0 });
  assert.deepEqual(files(t, p.id), []);
  assert.equal(all(p.db, "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%'").length, 0);
  for (const { name } of all(t.accounts, "SELECT name FROM sqlite_master WHERE type = 'table'")) {
    // In these tests the address also stands for the network it is asked from.
    const rows = JSON.stringify(all(t.accounts, `SELECT * FROM ${name}`).filter((r) => !String(r.bucket_key).includes(":ip:")));
    assert.ok(!rows.includes(p.email), `${name} still has the address`);
    if (!["payments", "subscriptions"].includes(name)) assert.ok(!rows.includes(p.id), `${name} still names them`);
  }
  assert.deepEqual(all(t.accounts, "SELECT id FROM subscriptions ORDER BY id").map((s) => s.id), ["s1"]);
  assert.equal(files(t, other.id).length, 3);
  const anew = await newPerson(t, p.email);
  assert.notEqual(anew.id, p.id);
  assert.equal(all(t.accounts, "SELECT started_at FROM trials WHERE user_id = ?", anew.id)[0].started_at, "2026-01-01", "one free trial for one person");
});

test("signing in to a closed account can also begin a new one at once", async () => {
  const t = await setupEnv(), p = await someone(t);
  await p.api("POST", "/api/account/close", { confirm: "DELETE" });
  const { closed } = (await signIn(t, p.email)).json;
  const r = await callApi(t.env, "POST", "/api/auth/reopen", { body: { token: closed.token, what: "new" } });
  assert.equal(r.json.new_user, true, r.text);
  assert.deepEqual(files(t, p.id), []);
  assert.equal(all(t.accounts, "SELECT * FROM users WHERE email = ?", p.email).length, 0);
});

test("the first account can start afresh but not be deleted, and its old copy goes too", async () => {
  const t = await setupEnv(), cookie = await authCookie(t.env), api = (m, p, body) => callApi(t.env, m, p, { cookie, body }), now = new Date().toISOString();
  t.accounts.prepare("INSERT INTO bikes (id, name, initial_odo_m, created_at, updated_at) VALUES ('old', 'Old', 0, ?, ?)").run(now, now);
  t.accounts.prepare("INSERT INTO integrations (id, updated_at) VALUES ('claude', ?)").run(now);
  t.db.prepare("DELETE FROM app_config").run();
  t.objectOf("usr_owner").ready = false;
  assert.equal((await api("GET", "/api/erase")).json.counts.vehicles, 1, "copied from before");
  assert.equal((await api("GET", "/api/erase")).json.can_close, false);
  assert.equal((await api("POST", "/api/account/close", { confirm: "DELETE" })).status, 409);
  const r = await api("POST", "/api/erase", { confirm: "DELETE", keep_vehicles: false, now: true });
  assert.equal(r.status, 200, r.text);
  assert.equal(all(t.accounts, "SELECT * FROM bikes").length, 0);
  assert.equal(all(t.accounts, "SELECT * FROM integrations").length, 1);
  assert.equal(all(t.db, "SELECT * FROM integrations WHERE id = 'claude'").length, 1, "the keys stay");
  t.objectOf("usr_owner").ready = false;
  assert.equal((await api("GET", "/api/erase")).json.counts.vehicles, 0, "and it is not copied again");
});

test("whoever pays has 90 days, and AutoPay is stopped first", async () => {
  const t = await setupEnv(), p = await someone(t);
  paying(t, p.id);
  t.objectOf(p.id).plan = null;
  const s = (await p.api("GET", "/api/erase")).json;
  assert.deepEqual([s.days, s.paying], [90, true]);
  t.accounts.prepare("UPDATE subscriptions SET autopay = 'active'").run();
  assert.equal((await p.api("POST", "/api/account/close", { confirm: "DELETE" })).json.autopay, true);
  t.accounts.prepare("UPDATE subscriptions SET autopay = 'cancelled'").run();
  const r = await p.api("POST", "/api/account/close", { confirm: "DELETE" });
  assert.equal(Math.round((Date.parse(r.json.erase_at) - Date.now()) / DAY), 90);
});

test("the admin deletes for someone, never for who pays, and it is written down", async () => {
  const t = await setupEnv(), b = await boss(t), p = await someone(t), rich = await someone(t, "rich@example.com");
  paying(t, rich.id);
  const say = { what: "account", reason: "Asked by letter" };
  assert.equal((await p.api("POST", `/api/admin/users/${p.id}/delete`, say)).status, 404, "only the admin");
  assert.equal((await b.api("POST", `users/${p.id}/delete`, say, false)).json.needs_step_up, true);
  assert.equal((await b.api("POST", `users/${p.id}/delete`, { what: "account" })).status, 400, "not without a reason");
  assert.equal((await b.api("POST", `users/${rich.id}/delete`, say)).status, 409);
  assert.equal((await b.api("POST", `users/${rich.id}/delete`, { ...say, what: "records" })).status, 409);
  assert.equal((await b.api("POST", `users/${b.id}/delete`, say)).status, 409, "not their own");
  // Only the records.
  const some = await b.api("POST", `users/${p.id}/delete`, { ...say, what: "records" });
  assert.equal(some.status, 200, some.text);
  assert.deepEqual(some.json.user.deleting.map((d) => [d.kind, d.by]), [["records", "admin"]]);
  assert.equal((await p.api("GET", "/api/erase")).json.counts.trips, 0);
  assert.equal((await b.api("POST", `users/${p.id}/bring-back`, { reason: "A mistake" })).status, 200);
  assert.equal((await p.api("GET", "/api/erase")).json.counts.trips, 1);
  // The account: closed, and only the admin opens it again.
  const shut = await b.api("POST", `users/${p.id}/delete`, say);
  assert.ok(shut.json.user.closed_at, shut.text);
  assert.equal((await p.api("GET", "/api/profile")).status, 401);
  const no = await signIn(t, p.email);
  assert.deepEqual([no.status, no.json.closed.token], [403, null]);
  assert.equal((await b.api("POST", `users/${p.id}/bring-back`, { reason: "A mistake" })).json.user.closed_at, null);
  assert.equal((await signIn(t, p.email)).status, 200);
  const gone = await b.api("POST", `users/${p.id}/delete`, { ...say, now: true });
  assert.equal(gone.json.gone, true, gone.text);
  assert.deepEqual(files(t, p.id), []);
  assert.equal((await b.api("GET", `users/${p.id}`)).status, 404);
  assert.deepEqual(all(t.accounts, "SELECT action FROM admin_audit ORDER BY rowid").map((a) => a.action), ["records_deleted", "brought_back", "account_deleted", "brought_back", "account_deleted"]);
});
