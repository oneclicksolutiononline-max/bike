import test from "node:test";
import assert from "node:assert/strict";
import { setupEnv, callApi, authCookie, newPerson } from "./support.mjs";

const HOME = [18.5, 73.8], MARKET = [18.53, 73.85];
const ago = (min) => new Date(Date.now() - min * 6e4).toISOString();

async function person() {
  const made = await setupEnv(), { env, db } = made, cookie = await authCookie(env);
  const call = (method, path, body, by = cookie) => callApi(env, method, path, { cookie: by, body });
  const bike = (await call("POST", "/api/bikes", { name: "Shine", initial_odo_km: 100, tank_capacity_l: 10, expected_mileage_kmpl: 50, default_fuel_price: 100 })).json;
  const bikeId = bike.bike?.id ?? bike.id;
  // The bike came before everything that is told below.
  db.prepare("UPDATE readings SET reading_at = ?").run(ago(9000));
  const home = async () => (await call("GET", `/api/dashboard?bike_id=${bikeId}`)).json;
  const go = (id, from, to, start, end, o = {}) => call("POST", "/api/journeys", {
    client_id: id, bike_id: bikeId, start_at: ago(start), end_at: ago(end), start_lat: from[0], start_lng: from[1], end_lat: to[0], end_lng: to[1],
    start_place: "Home", end_place: "Market", distance_km: 6.2, moving_sec: 900, ...o,
  });
  const list = async () => (await call("GET", "/api/journeys")).json;
  return { made, env, db, call, bikeId, home, go, list };
}

test("an auto beside the bike: asked first, then only a fare and never the bike's kilometres", async () => {
  const { call, home, go, list, made } = await person(), before = await home();
  const r = await go("j1", HOME, MARKET, 40, 15);
  assert.equal(r.status, 201, r.text);
  assert.equal(r.json.journey.mode, "ask");
  assert.equal((await go("j1", HOME, MARKET, 40, 15)).json.journey.id, r.json.journey.id, "sent twice it is one");
  let h = await home();
  assert.deepEqual(h.ask.map((x) => [x.client_id, x.distance_m]), [["j1", 6200]]);
  assert.equal(h.current_odo_m, before.current_odo_m, "nothing changes until it is answered");

  // Answered by the id the phone gave it, before it knows the server's.
  const said = await call("PUT", "/api/journeys/j1", { mode: "auto", fare: 80 });
  assert.deepEqual([said.json.journey.mode, said.json.journey.fare_paise], ["auto", 8000]);
  h = await home();
  assert.equal(h.ask.length, 0);
  assert.equal(h.current_odo_m, before.current_odo_m);
  assert.equal(h.month_summary.other_paise, before.month_summary.other_paise, "the fare is no cost of the bike");
  assert.deepEqual((await list()).totals.auto, { n: 1, distance_m: 6200, paid_paise: 8000 });
  for (const wrong of [{ mode: "rocket" }, { fare: -1 }, { fare: "x" }, { distance_km: 0 }]) assert.equal((await call("PUT", "/api/journeys/j1", wrong)).status, 400);
  const other = (await newPerson(made, "x@example.com")).cookie;
  assert.equal((await call("PUT", "/api/journeys/j1", { mode: "bus" }, other)).status, 404);
  assert.equal((await call("GET", "/api/journeys", undefined, other)).json.list.length, 0);
});

test("said to be the bike it is a trip with petrol, and it can be changed and deleted again", async () => {
  const { call, home, go, list } = await person(), before = await home();
  await go("j1", HOME, MARKET, 40, 15);
  await call("PUT", "/api/journeys/j1", { mode: "bike" });
  let h = await home();
  assert.equal(h.current_odo_m, before.current_odo_m + 6200);
  assert.deepEqual([h.parked.lat, h.parked.lng, h.parked.place], [...MARKET, "Market"]);
  let l = (await list()).list;
  assert.deepEqual(l.map((x) => [x.kind, x.mode, x.distance_m]), [["ride", "bike", 6200]], "it stands there once");
  assert.ok(l[0].est_fuel_cost_paise > 0);
  // No, it was a bus.
  const bus = await call("PUT", "/api/journeys/j1", { mode: "bus", fare: "20" });
  assert.equal(bus.json.journey.ride_id, null);
  h = await home();
  assert.equal(h.current_odo_m, before.current_odo_m);
  assert.deepEqual((await list()).list.map((x) => [x.kind, x.mode, x.fare_paise]), [["journey", "bus", 2000]]);
  await call("DELETE", "/api/journeys/j1");
  assert.equal((await list()).list.length, 0);
  assert.equal((await call("DELETE", "/api/journeys/j1")).json.ok, true, "twice is fine");
});

test("the next trip from the old place proves that the journey before was not the bike", async () => {
  const { home, go, list, call } = await person();
  await go("a", MARKET, HOME, 300, 280, { mode: "bike" });
  await go("b", HOME, MARKET, 200, 180);
  assert.equal((await home()).ask.length, 1);
  await go("c", HOME, MARKET, 60, 40, { mode: "bike" });
  assert.equal((await home()).ask.length, 0);
  assert.equal((await list()).list.find((x) => x.client_id === "b").mode, "other");

  // Away and back again could both have been the bike, so that is asked.
  await go("d", MARKET, HOME, 38, 30);
  await go("e", HOME, MARKET, 28, 20);
  await go("f", MARKET, HOME, 10, 5, { mode: "bike" });
  assert.deepEqual((await home()).ask.map((x) => x.client_id).sort(), ["d", "e"]);
  await call("DELETE", `/api/journeys?date=${(await list()).list.find((x) => x.client_id === "d").business_date}`);
  const kept = (await list()).list;
  assert.ok(kept.length && kept.every((x) => x.kind === "ride"), "trips of the bike stay");
});

test("after 60 days the way is gone and a line stays", async () => {
  const { go, call, home } = await person();
  await go("old", HOME, MARKET, 70 * 1440, 70 * 1440 - 30, { mode: "auto", fare: 90, track_polyline: "abc" });
  await go("unsaid", HOME, MARKET, 65 * 1440, 65 * 1440 - 30);
  await go("new", HOME, MARKET, 40, 20, { mode: "auto", fare: 50, track_polyline: "abc" });
  await home();
  const of = async (id) => (await call("GET", `/api/journeys/${id}`)).json.journey;
  const old = await of("old");
  assert.deepEqual([old.start_lat, old.end_lng, old.track_polyline], [null, null, null]);
  assert.deepEqual([old.mode, old.fare_paise, old.distance_m, old.start_place, old.end_place], ["auto", 9000, 6200, "Home", "Market"]);
  assert.equal((await of("unsaid")).mode, "other");
  assert.equal((await of("new")).track_polyline, "abc");
});

test("times that cannot be are refused", async () => {
  const { go } = await person();
  assert.equal((await go("x", HOME, MARKET, 10, 40)).status, 400);
  assert.equal((await go("y", HOME, MARKET, -60, -90)).status, 400);
  assert.equal((await go("z", HOME, MARKET, 5000, 10)).status, 400);
  assert.equal((await go("w", HOME, MARKET, 40, 10, { distance_km: "" })).status, 400);
});
