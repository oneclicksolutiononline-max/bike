// Money and trips: saved once, priced completely, and the same total on every page.
import test from "node:test";
import assert from "node:assert/strict";
import { authCookie, callApi, setupEnv } from "./support.mjs";

const DAY_MS = 864e5;
const iso = (ms) => new Date(ms).toISOString();
const START = Date.parse("2026-03-01T03:00:00.000Z");

async function ready() {
  const ctx = await setupEnv();
  const cookie = await authCookie(ctx.env);
  const call = (method, path, body, headers) => callApi(ctx.env, method, path, { cookie, body, headers });
  const bike = (await call("POST", "/api/bikes", { name: "Shine", distance_mode: "gps_only", expected_mileage_kmpl: 50, tank_capacity_l: 12 })).json.id;
  await call("GET", "/api/dashboard");
  return { ...ctx, call, bike };
}

/** [n] closed trips of 10 km at ₹100 a litre and 50 km/L, so ₹20 each. */
function addTrips(db, bike, n, { from = START, step = 60000, prefix = "t", date } = {}) {
  const put = db.prepare(`INSERT INTO rides (id, bike_id, business_date, start_at, end_at, distance_m, status, distance_source,
    mileage_used_kmpl, fuel_price_used_paise, est_fuel_ml, est_fuel_cost_paise, created_at, updated_at)
    VALUES (?, ?, ?, ?, ?, 10000, 'closed', 'gps', 50, 10000, 200, 2000, ?, ?)`);
  db.exec("BEGIN");
  for (let i = 0; i < n; i++) {
    const at = iso(from + i * step);
    put.run(`${prefix}${String(i).padStart(6, "0")}`, bike, date ?? iso(from + i * step + 19800000).slice(0, 10), at, at, at, at);
  }
  db.exec("COMMIT");
}
const cost = (db) => db.prepare("SELECT SUM(est_fuel_cost_paise) AS p FROM rides").get().p;
const count = (db, table) => db.prepare(`SELECT COUNT(*) AS n FROM ${table}`).get().n;

// 01, 02, 10
test("an entry sent again after a lost answer is saved once, whatever key the phone uses", async () => {
  const { call, bike, db } = await ready();
  const cases = [
    ["/api/maintenance", { items: [{ item_name: "Chain", qty: 1, unit_rate: 500 }] }, "maintenance_bills", "total_paise"],
    ["/api/fuel", { amount: 500, rate: 100 }, "fuel_logs", "amount_paise"],
    ["/api/expenses", { amount: 500, category: "Parking" }, "ride_expenses", "amount_paise"],
    ["/api/income", { amount: 500, source: "Rapido" }, "income_entries", "amount_paise"],
  ];
  for (const [path, entry, table, amount] of cases) {
    const id = `entry-${table}`;
    const body = { ...entry, bike_id: bike, client_id: id, business_date: "2026-03-02" };
    const first = await call("POST", path, body, { "X-Idempotency-Key": id });
    assert.equal(first.status, 201, first.text);
    const again = await call("POST", path, body, { "X-Idempotency-Key": id });
    // What app versions up to 3.7 send from their queue: a new key, the same entry.
    const queued = await call("POST", path, body, { "X-Idempotency-Key": "mut_another-key" });
    // And one that sends no key at all.
    const bare = await call("POST", path, body);
    for (const r of [again, queued, bare]) {
      assert.equal(r.status, 200, r.text);
      assert.equal(r.json.idempotent_replay, true);
      assert.equal(r.json.id, first.json.id);
    }
    assert.deepEqual({ ...db.prepare(`SELECT COUNT(*) AS n, SUM(${amount}) AS p FROM ${table}`).get() }, { n: 1, p: 50000 }, path);
    db.exec("DELETE FROM idempotency_keys");
    // Even without the note of the finished request the entry itself is known.
    assert.equal((await call("POST", path, body)).json.id, first.json.id);
    assert.equal(count(db, table), 1);
  }
});

test("an entry that arrives twice at the same moment, or from two phones, is saved once", async () => {
  const { call, bike, db } = await ready();
  const body = { bike_id: bike, client_id: "same", items: [{ item_name: "Oil", qty: 1, unit_rate: 500 }] };
  const all = await Promise.all(Array.from({ length: 6 }, (_, i) => call("POST", "/api/maintenance", body, { "X-Idempotency-Key": `k${i % 2}` })));
  assert.equal(all.filter((r) => r.status === 201).length, 1);
  assert.equal(new Set(all.map((r) => r.json.id)).size, 1);
  assert.equal(count(db, "maintenance_bills"), 1);
  assert.equal(count(db, "maintenance_items"), 1);
  assert.equal(db.prepare("SELECT use_count FROM items").get().use_count, 1);
});

test("a change is saved completely or not at all, and a refused one can be sent again", async () => {
  const { call, bike, db } = await ready();
  addTrips(db, bike, 3);
  db.exec("CREATE TRIGGER broken BEFORE UPDATE ON rides WHEN NEW.id = 't000002' BEGIN SELECT RAISE(ABORT, 'broken'); END");
  const body = { bike_id: bike, client_id: "f1", amount: 450, rate: 150, pump_name: "New pump", filled_at: iso(START - 1000), business_date: "2026-03-01" };
  assert.equal((await call("POST", "/api/fuel", body, { "X-Idempotency-Key": "f1" })).status, 500);
  // Neither the fill, the pump, some of the trips, nor the note that it was done.
  assert.equal(count(db, "fuel_logs") + count(db, "vendors") + count(db, "idempotency_keys WHERE key = 'f1'"), 0);
  assert.equal(cost(db), 6000);
  db.exec("DROP TRIGGER broken");
  assert.equal((await call("POST", "/api/fuel", body, { "X-Idempotency-Key": "f1" })).status, 201);
  assert.equal(cost(db), 9000);

  const wrong = await call("POST", "/api/maintenance", { bike_id: bike, client_id: "m1", vendor_name: "Garage", items: [] }, { "X-Idempotency-Key": "m1" });
  assert.equal(wrong.status, 400);
  const right = await call("POST", "/api/maintenance", { bike_id: bike, client_id: "m1", vendor_name: "Garage", labour: 200 }, { "X-Idempotency-Key": "m1" });
  assert.equal(right.status, 201, right.text);
  // One key cannot stand for two different things.
  assert.equal((await call("POST", "/api/income", { bike_id: bike, amount: 5, source: "x" }, { "X-Idempotency-Key": "m1" })).status, 409);
});

// 03, 04, 20, 24
for (const n of [401, 1000, 10000]) {
  test(`a petrol fill from the past prices all ${n} trips after it, and its removal takes that back`, async () => {
    const { call, bike, db } = await ready();
    addTrips(db, bike, n);
    assert.equal(cost(db), n * 2000);
    const body = { bike_id: bike, client_id: "late", amount: 450, rate: 150, filled_at: iso(START - 1000), business_date: "2026-03-01" };
    const t = performance.now();
    const fill = await call("POST", "/api/fuel", body);
    assert.equal(fill.status, 201, fill.text);
    assert.equal(cost(db), n * 3000);
    assert.ok(performance.now() - t < 8000);
    const month = (await call("GET", `/api/history?bike_id=${bike}&month=2026-03&page=1`)).json.totals;
    const report = (await call("GET", `/api/reports?bike_id=${bike}&period=monthly&month=2026-03`)).json.summary;
    assert.equal(month.fuel_cost_paise, report.est_fuel_used_paise);
    assert.equal(month.trips, report.total_rides);
    // Without any fill the trips have no price to go by, as before the first one.
    await call("DELETE", `/api/fuel/${fill.json.id}`);
    assert.equal(db.prepare("SELECT COUNT(*) AS n FROM rides WHERE est_fuel_cost_paise IS NOT NULL").get().n, 0);
  });
}

test("a fill changes only the trips up to the next fill", async () => {
  const { call, bike, db } = await ready();
  const fill = (id, rate, at) => call("POST", "/api/fuel", { bike_id: bike, client_id: id, amount: rate * 2, rate, filled_at: iso(at), business_date: iso(at).slice(0, 10) });
  addTrips(db, bike, 30, { step: DAY_MS });
  await fill("a", 100, START - 1000);
  await fill("c", 120, START + 20 * DAY_MS - 1000);
  const price = () => db.prepare("SELECT fuel_price_used_paise AS p FROM rides ORDER BY start_at").all().map((r) => r.p / 100);
  assert.deepEqual(price(), [...Array(20).fill(100), ...Array(10).fill(120)]);
  // A trip someone priced by hand stays, because the fill in between does not reach it.
  db.exec("UPDATE rides SET fuel_price_used_paise = 7700 WHERE id = 't000025'");
  const b = await fill("b", 110, START + 10 * DAY_MS - 1000);
  assert.deepEqual(price(), [...Array(10).fill(100), ...Array(10).fill(110), ...Array(5).fill(120), 77, ...Array(4).fill(120)]);
  await call("DELETE", `/api/fuel/${b.json.id}`);
  assert.deepEqual(price().slice(0, 21), [...Array(20).fill(100), 120]);
  // The mileage a trip was calculated with never changes afterwards.
  assert.equal(db.prepare("SELECT COUNT(*) AS n FROM rides WHERE mileage_used_kmpl = 50").get().n, 30);
});

// 05, 06
for (const n of [601, 10000]) {
  test(`all ${n} trips of a month are counted and can be paged through once each`, async () => {
    const { call, bike, db } = await ready();
    // Many begin in the same minute, so the place of a trip needs more than its time.
    addTrips(db, bike, n, { step: n === 601 ? 0 : 240000 });
    const seen = [];
    let after = "", totals, pages = 0;
    do {
      const r = (await call("GET", `/api/history?bike_id=${bike}&month=2026-03&page=250&after=${encodeURIComponent(after ?? "")}`)).json;
      totals ??= r.totals;
      assert.deepEqual(r.totals, totals);
      for (const g of r.groups) for (const t of g.items) seen.push([g.date, t.trip_no, t.id]);
      after = r.next;
      pages++;
    } while (after);
    assert.equal(pages, Math.ceil(n / 250));
    assert.equal(seen.length, n);
    assert.equal(new Set(seen.map((x) => x[2])).size, n);
    assert.equal(new Set(seen.map((x) => `${x[0]}#${x[1]}`)).size, n);
    assert.equal(seen.at(-1)[1], 1);
    assert.equal(totals.trips, n);
    assert.equal(totals.distance_m, n * 10000);
    // Earlier app versions add up the list themselves.
    const old = (await call("GET", `/api/history?bike_id=${bike}&month=2026-03`)).json;
    assert.equal(old.groups.reduce((s, g) => s + g.items.length, 0), n);
    assert.equal(old.groups.reduce((s, g) => s + g.total_distance_m, 0), n * 10000);
  });
}

test("a month with more than 200 entries of each kind is complete everywhere", async () => {
  const { call, bike, db } = await ready();
  const month = iso(Date.now() + 19800000).slice(0, 7);
  db.exec("BEGIN");
  for (let i = 0; i < 260; i++) {
    const d = `${month}-01`, t = `${d}T05:00:00.${String(i).padStart(3, "0")}Z`;
    db.prepare("INSERT INTO fuel_logs (id, bike_id, business_date, filled_at, qty_ml, rate_paise, computed_amount_paise, amount_paise, created_at, updated_at) VALUES (?, ?, ?, ?, 1000, 10000, 10000, 10000, ?, ?)").run(`f${i}`, bike, d, t, t, t);
    db.prepare("INSERT INTO maintenance_bills (id, bike_id, business_date, total_paise, created_at, updated_at) VALUES (?, ?, ?, 20000, ?, ?)").run(`b${i}`, bike, d, t, t);
    db.prepare("INSERT INTO maintenance_items (id, bill_id, bike_id, item_name, line_total_paise, business_date, created_at) VALUES (?, ?, ?, 'x', 20000, ?, ?)").run(`i${i}`, `b${i}`, bike, d, t);
    db.prepare("INSERT INTO ride_expenses (id, bike_id, category, amount_paise, business_date, created_at, updated_at) VALUES (?, ?, 'Toll', 3000, ?, ?, ?)").run(`e${i}`, bike, d, t, t);
  }
  db.exec("COMMIT");
  // A paper that was replaced, one without a date of issue, and the toll of a paid job.
  await call("POST", "/api/documents", { bike_id: bike, doc_type: "PUC", title: "PUC", cost: 60, issue_date: `${month}-01`, expiry_date: "2030-01-01" });
  db.prepare("UPDATE documents SET is_current = 0").run();
  await call("POST", "/api/documents", { bike_id: bike, doc_type: "PUC", title: "PUC", cost: 70, expiry_date: "2031-01-01" });
  addTrips(db, bike, 1, { from: Date.parse(`${month}-01T06:00:00Z`) });
  await call("POST", "/api/rides/t000000/jobs", { platform: "rapido", gross_fare: 100, tolls: 40, client_id: "j1" });

  const spent = 260 * (10000 + 20000 + 3000) + 6000 + 7000 + 4000;
  const money = (await call("GET", `/api/transactions?bike_id=${bike}&month=${month}`)).json;
  const report = (await call("GET", `/api/reports?bike_id=${bike}&period=monthly&month=${month}`)).json.summary;
  const home = (await call("GET", `/api/dashboard?bike_id=${bike}`)).json;
  const m = home.month_summary;
  assert.equal(money.totals.spent_paise, spent);
  assert.equal(report.total_spend_paise, spent);
  assert.equal(report.total_fuel_paise + report.total_maint_paise + report.total_ride_exp_paise + report.total_doc_paise, spent);
  assert.equal(m.fuel_paise + m.maint_paise + m.other_paise, spent);
  assert.equal(home.lifetime.fuel_paise + home.lifetime.maint_paise + home.lifetime.other_paise, spent);
  assert.equal(money.totals.income_paise, report.total_income_paise);
  assert.equal(money.totals.income_paise, m.income_paise);
  const bills = (await call("GET", `/api/maintenance?month=${month}`)).json.bills;
  assert.equal(bills.length, 260);
  assert.ok(bills.every((b) => b.items.length === 1));
  assert.equal((await call("GET", `/api/fuel?month=${month}`)).json.fuel_logs.length, 260);
});

test("entries that look the same are shown, and nothing is removed", async () => {
  const { call, bike, db } = await ready();
  const bill = (id, date) => call("POST", "/api/maintenance", { bike_id: bike, client_id: id, vendor_name: "Garage", labour: 500, business_date: date });
  await bill("a", "2026-03-02");
  await bill("b", "2026-03-02");
  await bill("c", "2026-03-05");
  await call("POST", "/api/expenses", { bike_id: bike, client_id: "t1", category: "Toll", amount: 40, business_date: "2026-03-02" });
  await call("POST", "/api/expenses", { bike_id: bike, client_id: "t2", category: "toll", amount: 40, business_date: "2026-03-02" });
  db.exec("UPDATE ride_expenses SET created_at = '2026-03-02T01:00:00.000Z' WHERE client_id = 't1'");
  const { groups } = (await call("GET", `/api/duplicates?bike_id=${bike}`)).json;
  assert.deepEqual(groups.map((g) => [g.kind, g.likely, g.extra_paise, g.entries.length]), [["maintenance", true, 50000, 2], ["expense", false, 4000, 2]]);
  assert.equal(count(db, "maintenance_bills"), 3);
});

test("a person's database from version 3.7 gets the new columns and keeps every record", async () => {
  const { UserData } = await import("../worker.js");
  const { USER_SCHEMA } = await import("../user_schema.js");
  const { createObjectStorage } = await import("./support.mjs");
  const storage = createObjectStorage();
  for (const s of USER_SCHEMA) {
    if (s.includes("idx_bills_client_id")) continue;
    storage.db.exec(s.replace(" note TEXT, client_id TEXT, created_at TEXT NOT NULL, updated_at TEXT NOT NULL, FOREIGN KEY (bike_id) REFERENCES bikes(id) ON DELETE CASCADE )", s.includes("maintenance_bills") ? " note TEXT, created_at TEXT NOT NULL, updated_at TEXT NOT NULL )" : "$&").replace(", path TEXT )", " )"));
  }
  storage.db.exec("INSERT INTO maintenance_bills (id, bike_id, business_date, total_paise, created_at, updated_at) VALUES ('old', 'b', '2026-01-01', 7, '', '')");
  assert.ok(!storage.db.prepare("PRAGMA table_info(maintenance_bills)").all().some((c) => c.name === "client_id"));
  const object = new UserData({ storage, blockConcurrencyWhile: (f) => f() }, {});
  await object.prepare(false);
  assert.equal(storage.db.prepare("SELECT total_paise FROM maintenance_bills WHERE client_id IS NULL").get().total_paise, 7);
  assert.ok(storage.db.prepare("PRAGMA index_list(maintenance_bills)").all().some((c) => c.name === "idx_bills_client_id" && c.unique));
  assert.ok(storage.db.prepare("PRAGMA table_info(idempotency_keys)").all().some((c) => c.name === "path"));
});

test("what the rider saw in the tank counts from there, until it is filled to the top", async () => {
  const { call, bike } = await ready();
  const left = async () => (await call("GET", "/api/dashboard")).json.fuel_analytics;
  const day = (n) => iso(Date.now() - n * DAY_MS);
  const fill = (l, at, full = false) => call("POST", "/api/fuel", { bike_id: bike, qty_l: l, rate: 100, filled_at: at, is_full_tank: full });
  const ride = (id, km, at) => call("POST", "/api/rides/add", { bike_id: bike, distance_km: km, client_id: id, at });
  assert.equal((await fill(9, day(6), true)).status, 201);
  assert.equal((await left()).estimated_fuel_ml, 12000);
  // It went to reserve, long before the sum said so.
  assert.equal((await call("PUT", `/api/bikes/${bike}/fuel`, { litres: 1.1, at: day(3) })).status, 200);
  let f = await left();
  assert.deepEqual([f.estimated_fuel_ml, f.estimated_basis, f.estimated_range_km], [1100, "seen_by_rider", 55]);
  // A trip from before that is entered now took nothing out of what was seen; one after it does.
  assert.equal((await ride("before", 20, day(4))).status, 201);
  assert.equal((await left()).estimated_fuel_ml, 1100);
  assert.equal((await ride("after", 5, day(2.5))).status, 201);
  assert.equal((await left()).estimated_fuel_ml, 1000);
  // A part fill comes on top of it, and not on top of the old sum.
  await fill(2, day(2));
  assert.equal((await left()).estimated_fuel_ml, 3000);
  // Filled to the top: the tank itself is known again.
  await fill(8, day(1), true);
  f = await left();
  assert.deepEqual([f.estimated_fuel_ml, f.estimated_basis === "seen_by_rider"], [12000, false]);
  for (const litres of [null, -1, "x"]) assert.equal((await call("PUT", `/api/bikes/${bike}/fuel`, { litres })).status, 400);
  assert.equal((await call("PUT", `/api/bikes/${bike}/fuel`, { litres: 30 })).status, 422);
  assert.equal((await call("PUT", "/api/bikes/none/fuel", { litres: 1 })).status, 404);
});
