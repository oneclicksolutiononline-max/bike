// The meter read at the start and the end of a day.
import test from "node:test";
import assert from "node:assert/strict";
import { callApi, newPerson, setupEnv } from "./support.mjs";

const at = (day, hm) => new Date(`${day}T${hm}:00+05:30`).toISOString();
async function home(t, more = {}) {
  t.mock.timers.enable({ apis: ["Date"], now: Date.parse(at("2026-12-20", "09:00")) });
  const ctx = await setupEnv(), p = await newPerson(ctx, "meera@example.com", "Meera");
  const call = async (m, path, body) => callApi(ctx.env, m, path, { cookie: p.cookie, body });
  const ok = async (m, path, body) => { const r = await call(m, path, body); assert.ok(r.status < 300, `${path} ${r.text}`); return r.json; };
  await ok("POST", "/api/bikes", { name: "Splendor", expected_mileage_kmpl: 50, tank_capacity_l: 10, ...more });
  const bike = (await ok("GET", "/api/bikes")).bikes[0].id;
  return {
    ctx, call, ok, bike,
    set: (day, hm) => t.mock.timers.setTime(Date.parse(at(day, hm))),
    trip: (km, day, hm) => ok("POST", "/api/rides/add", { bike_id: bike, distance_km: km, at: at(day, hm) }),
    read: (kind, odo_km, b = {}) => call("POST", "/api/meter", { bike_id: bike, kind, odo_km, ...b }),
    dash: () => ok("GET", `/api/dashboard?bike_id=${bike}`),
    book: async () => (await ok("GET", `/api/meter?bike_id=${bike}&month=2026-12`)).readings,
  };
}
const petrol = (d) => d.fuel_analytics.estimated_fuel_ml;

test("the first reading moves the scale and nothing else", async (t) => {
  const h = await home(t);
  assert.deepEqual((await h.dash()).meter, { used: false, offer: true });
  await h.ok("POST", "/api/fuel", { bike_id: h.bike, qty_l: 10, rate: 100, is_full_tank: true, filled_at: at("2026-12-20", "09:00") });
  await h.ok("POST", "/api/services", { bike_id: h.bike, title: "Oil", due_odo_km: 500 });
  await h.ok("POST", "/api/services", { bike_id: h.bike, title: "Chain", due_odo_km: 47000 });
  h.set("2026-12-21", "10:00");
  await h.trip(50, "2026-12-20", "18:00");
  const was = await h.dash();
  assert.equal(petrol(was), 9000);
  const r = await h.read("start", "45000");
  assert.equal(r.status, 201, r.text);
  assert.deepEqual([r.json.reading.from_here, r.json.reading.odo_m, r.json.reading.meter_m], [true, 45000e3, undefined]);
  const d = await h.dash();
  assert.deepEqual([d.current_odo_m, petrol(d), d.month_summary.distance_m, d.lifetime.distance_m], [45000e3, 9000, was.month_summary.distance_m, was.lifetime.distance_m]);
  const due = (await h.ok("GET", `/api/services?bike_id=${h.bike}`)).services;
  assert.deepEqual(due.map((s) => [s.title, s.due_odo_m]).sort(), [["Chain", 47000e3], ["Oil", 45450e3]], "450 km are still left; a number off the meter stays");

  // Typed wrong and put right: still nothing was ridden.
  assert.equal((await h.read("start", 45100)).status, 200);
  const e = await h.dash();
  assert.deepEqual([e.current_odo_m, petrol(e), (await h.book()).length], [45100e3, 9000, 1]);
});

test("a day: what the meter says, what the trips say and what is missing", async (t) => {
  const h = await home(t);
  await h.ok("POST", "/api/fuel", { bike_id: h.bike, qty_l: 10, rate: 100, is_full_tank: true });
  h.set("2026-12-21", "08:00");
  await h.read("start", 45000);
  h.set("2026-12-21", "20:00");
  await h.trip(35, "2026-12-21", "11:00");
  assert.equal(petrol(await h.dash()), 9300);
  const c = await h.read("close", 45042);
  assert.equal(c.status, 201, c.text);
  assert.deepEqual([c.json.reading.meter_m, c.json.reading.trips_m, c.json.reading.missing_m], [42000, 35000, 7000]);
  let d = await h.dash();
  assert.deepEqual([d.current_odo_m, petrol(d), d.meter.missing.missing_m, d.meter.start.odo_m, d.meter.close.odo_m], [45042e3, 9160, 7000, 45000e3, 45042e3]);

  // One tap: they become a trip, which costs no petrol a second time.
  const add = await h.call("POST", `/api/meter/${c.json.reading.id}/missing`, { note: "Shop" });
  assert.equal(add.status, 201, add.text);
  assert.deepEqual([add.json.distance_m, add.json.ride.business_date], [7000, "2026-12-21"]);
  d = await h.dash();
  assert.deepEqual([d.current_odo_m, petrol(d), d.meter.missing, d.today_completed_m], [45042e3, 9160, null, 42000]);
  assert.equal((await h.call("POST", `/api/meter/${c.json.reading.id}/missing`, {})).status, 422, "only once");

  // The next morning says the same number.
  h.set("2026-12-22", "08:00");
  const s = await h.read("start", 45042);
  assert.deepEqual([s.json.reading.meter_m, s.json.reading.missing_m, s.json.reading.over_m], [0, 0, 0]);
  assert.equal((await h.dash()).current_odo_m, 45042e3);
});

test("a trip added by hand after closing is one the meter had already counted", async (t) => {
  const h = await home(t);
  await h.read("start", 45000);
  h.set("2026-12-20", "20:00");
  const c = await h.read("close", 45020);
  assert.equal(c.json.reading.missing_m, 20000);
  h.set("2026-12-20", "20:05");
  await h.trip(20, "2026-12-20", "20:05");
  const d = await h.dash();
  assert.deepEqual([d.current_odo_m, d.meter.missing], [45020e3, null]);
  // One that the meter does not know comes on top.
  await h.trip(5, "2026-12-20", "20:05");
  assert.equal((await h.dash()).current_odo_m, 45025e3);
  // Closed again after riding on: the same day ends later.
  h.set("2026-12-20", "22:00");
  const again = await h.read("close", 45025);
  assert.deepEqual([again.status, again.json.reading.meter_m, again.json.reading.trips_m], [200, 25000, 25000]);
  assert.equal((await h.book()).length, 2);
  assert.equal((await h.dash()).current_odo_m, 45025e3);
});

test("the number of the morning, entered after the first trip", async (t) => {
  const h = await home(t);
  await h.read("close", 45000);
  h.set("2026-12-21", "13:00");
  await h.trip(12, "2026-12-21", "09:30");
  const s = await h.read("start", 45000);
  assert.equal(s.json.reading.at < at("2026-12-21", "09:30"), true, s.text);
  assert.equal((await h.dash()).current_odo_m, 45012e3, "the trip still counts");
  h.set("2026-12-21", "21:00");
  assert.deepEqual([(await h.read("close", 45012)).json.reading.missing_m, (await h.dash()).current_odo_m], [0, 45012e3]);
});

test("wrong numbers are asked about, and a changed meter counts from there", async (t) => {
  const h = await home(t);
  await h.ok("POST", "/api/fuel", { bike_id: h.bike, qty_l: 10, rate: 100, is_full_tank: true });
  h.set("2026-12-21", "08:00");
  await h.read("start", 45000);
  h.set("2026-12-21", "20:00");
  const low = await h.read("close", 44990), much = await h.read("close", 54010);
  assert.deepEqual([low.status, low.json.ask, low.json.last_m, much.status, much.json.ask], [422, "lower", 45000e3, 422, "much"]);
  assert.equal((await h.read("close", "")).status, 400);
  assert.equal((await h.read("close", 45010, { date: "2027-01-01" })).status, 400);
  const before = petrol(await h.dash());
  const fresh = await h.read("close", 3, { from_here: true });
  assert.equal(fresh.status, 201, fresh.text);
  let d = await h.dash();
  assert.deepEqual([d.current_odo_m, petrol(d)], [3000, before]);
  // A long way is possible when the person says so.
  h.set("2026-12-22", "20:00");
  assert.equal((await h.read("close", 403)).json.ask, "much");
  const far = await h.read("close", 403, { sure: true });
  assert.equal(far.json.reading.missing_m, 400e3);
  // Taken away again.
  assert.equal((await h.call("DELETE", `/api/meter/${far.json.reading.id}`)).status, 200);
  d = await h.dash();
  assert.deepEqual([d.current_odo_m, petrol(d), d.meter.last.odo_m], [3000, before, 3000]);
});

test("not during a trip; yesterday can be said later; waiting journeys are told", async (t) => {
  const h = await home(t);
  await h.read("start", 45000);
  await h.ok("POST", "/api/rides/start", { bike_id: h.bike, client_ride_id: "r1", distance_mode: "gps_only", start_at: at("2026-12-20", "09:10") });
  h.set("2026-12-20", "09:20");
  assert.equal((await h.read("close", 45004)).json.trip_open, true);
  const open = (await h.dash()).open_ride;
  await h.ok("POST", `/api/rides/${open.id}/close`, { gps_distance_m: 4000, distance_source: "gps" });
  h.set("2026-12-20", "16:00");
  await h.ok("POST", "/api/journeys", { bike_id: h.bike, start_at: at("2026-12-20", "15:00"), end_at: at("2026-12-20", "15:30"), distance_km: 6, mode: "ask", client_id: "j1" });
  h.set("2026-12-21", "08:00");
  const y = await h.read("close", 45010, { date: "2026-12-20" });
  assert.deepEqual([y.json.reading.date, y.json.reading.missing_m, y.json.reading.waiting_m], ["2026-12-20", 6000, 6000], y.text);
  // After midnight the day before has only just ended.
  h.set("2026-12-22", "00:30");
  const n = await h.read("close", 45010, { date: "2026-12-21" });
  assert.deepEqual([n.json.reading.date, n.json.reading.at], ["2026-12-21", at("2026-12-22", "00:30")]);
});

test("a big number typed with petrol on a bike without a meter is where it stands", async (t) => {
  const h = await home(t);
  await h.ok("POST", "/api/fuel", { bike_id: h.bike, qty_l: 10, rate: 100, is_full_tank: true });
  h.set("2026-12-21", "12:00");
  await h.trip(50, "2026-12-21", "10:00");
  await h.ok("POST", "/api/fuel", { bike_id: h.bike, qty_l: 1, rate: 100, is_full_tank: true, odo_km: 45000 });
  const d = await h.dash();
  assert.deepEqual([d.current_odo_m, petrol(d), d.fuel_analytics.active_mileage_kmpl], [45000e3, 10000, 50]);
  assert.equal(d.meter.used, false);
});

test("nobody sees or changes the meter of another person", async (t) => {
  const h = await home(t), id = (await h.read("start", 45000)).json.reading.id;
  const b = await newPerson(h.ctx, "ravi@example.com", "Ravi"), other = (m, p, body) => callApi(h.ctx.env, m, p, { cookie: b.cookie, body });
  assert.deepEqual((await other("GET", `/api/meter?bike_id=${h.bike}`)).json.readings, []);
  assert.equal((await other("POST", "/api/meter", { bike_id: h.bike, kind: "close", odo_km: 1 })).status, 404);
  assert.equal((await other("DELETE", `/api/meter/${id}`)).status, 404);
  assert.equal((await h.book()).length, 1);
});
