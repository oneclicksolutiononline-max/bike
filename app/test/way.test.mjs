import test from "node:test";
import assert from "node:assert/strict";
import { decodeLine, encode, mend, onlyHoles, stoodOf } from "../way.js";
import { callApi, setupEnv } from "./support.mjs";
import { newPerson } from "./support.mjs";

// A road that bends: north, then east, then north again; a point every 40 m.
const at = (n, e) => [18.5 + n / 110540, 73.8 + e / (111320 * Math.cos((18.5 * Math.PI) / 180))];
const road = [];
for (let n = 0; n < 1000; n += 40) road.push(at(n, 0));
for (let e = 0; e < 1000; e += 40) road.push(at(1000, e));
for (let n = 1000; n <= 2000; n += 40) road.push(at(n, 1000));
const part = (a, b) => encode(road.slice(a, b)), long = (l) => decodeLine(l).slice(1).reduce((s, p, i) => { const q = decodeLine(l)[i]; return s + Math.hypot((p[0] - q[0]) * 110540, (p[1] - q[1]) * 111320 * Math.cos((18.5 * Math.PI) / 180)); }, 0);

test("a hole is closed with the road of an earlier trip, in either direction", () => {
  const broken = `${part(0, 15)} ${part(40, 76)}`;
  for (const earlier of [encode(road), encode([...road].reverse())]) {
    const w = mend(broken, [earlier], true);
    assert.deepEqual([w.lines.length, w.guesses.length, w.guess_m], [1, 0, 0]);
    assert.ok(Math.abs(long(w.lines[0]) - 3000) < 30, `${long(w.lines[0])}`);
    assert.ok(w.longer_m > 200 && Math.abs(w.longer_m + w.holes_m - 1040) < 30, JSON.stringify(w));
  }
});

test("a long step inside the line follows the road too; a straight road stays as it is", () => {
  const w = mend(encode([...road.slice(0, 15), ...road.slice(40)]), [encode(road)], false);
  assert.equal(w.lines.length, 1);
  assert.ok(Math.abs(long(w.lines[0]) - 3000) < 30 && w.holes_m === 0 && w.longer_m > 200);
  const straight = encode([at(0, 0), at(900, 0)]), same = mend(straight, [straight], false);
  assert.deepEqual([same.lines, same.longer_m], [[straight], 0]);
});

test("what no trip knows is a straight guess, a pause stays open, a detour is not the road", () => {
  const broken = `${part(0, 15)} ${part(40, 76)}`;
  const none = mend(broken, [], true);
  assert.deepEqual([none.lines.length, none.guesses.length, none.longer_m], [2, 1, 0]);
  assert.equal(none.guess_m, none.holes_m);
  const paused = mend(broken, [encode(road)], false);
  assert.deepEqual([paused.lines.length, paused.guesses.length, paused.longer_m, paused.holes_m], [2, 0, 0, 0]);
  const round = encode([at(0, 0), at(0, 3000), at(400, 3000), at(400, 0)]);
  assert.equal(mend(encode([at(0, 0), at(400, 0)]), [round], false).longer_m, 0);
  assert.deepEqual([onlyHoles(broken, 1), onlyHoles(broken, 0), onlyHoles(part(0, 9), 3), onlyHoles(null, 1)], [true, false, false, false]);
  for (const bad of ["", "???", "~~~~~~~~ ~", null]) assert.doesNotThrow(() => mend(bad, [bad, encode(road)], true));
});

test("a trip with a hole gets its real length and petrol, and is drawn whole", async () => {
  const t = await setupEnv(), { cookie } = await newPerson(t, "asha@example.com"), api = (m, p, body) => callApi(t.env, m, p, { cookie, body });
  const bike = (await api("POST", "/api/bikes", { name: "Bike", initial_odo_km: 100, tank_capacity_l: 10, claimed_mileage_kmpl: 50, distance_mode: "gps_only" })).json;
  const bike_id = bike.bike?.id ?? bike.id;
  const trip = async (n, body) => {
    const id = (await api("POST", "/api/rides/start", { bike_id, client_ride_id: `trip-${n}`, start_at: `2026-12-2${n}T05:00:00Z` })).json.ride.id;
    const r = await api("POST", `/api/rides/${id}/close`, { distance_source: "gps", at: `2026-12-2${n}T05:10:00Z`, elapsed_sec: 600, moving_sec: 400, idle_sec: 100, ...body });
    assert.equal(r.status, 200, r.text);
    return (await api("GET", `/api/rides/${id}`)).json.ride;
  };
  const whole = await trip(1, { gps_distance_m: 3000, track_polyline: encode(road), gap_count: 0 });
  assert.deepEqual([whole.distance_m, whole.idle_sec, whole.way.lines.length], [3000, 100, 1]);
  const broken = `${part(0, 15)} ${part(40, 76)}`, had = 1960, straight = mend(broken, [], true).holes_m;
  const old = await trip(2, { gps_distance_m: had, track_polyline: broken, gap_count: 1, idle_sec: 25369 });
  assert.ok(Math.abs(old.distance_m - 3000) < 40, `${old.distance_m}`);
  assert.deepEqual([old.idle_sec, old.way.lines.length, old.way.guesses.length, old.gap_m], [200, 1, 0, null]);
  assert.equal(old.track_polyline, broken, "what was recorded stays as it was");
  const now = await trip(3, { gps_distance_m: had + straight, holes_counted: true, track_polyline: broken, gap_count: 1 });
  assert.equal(now.distance_m, old.distance_m, "counted once");
});
