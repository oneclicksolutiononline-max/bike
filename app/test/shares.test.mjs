// Lending a vehicle with a link, and the petrol that is left after every trip.
import test from "node:test";
import assert from "node:assert/strict";
import { callApi, newPerson, setupEnv } from "./support.mjs";
import { encodeLine, statsOf, take } from "../shares.js";

const KEY = "a".repeat(32), OTHER = "b".repeat(32), LAT = 18.52, LNG = 73.85;
/** A way north at [kmh], a position every two seconds. */
const way = (from, n, kmh, start = LAT) => Array.from({ length: n }, (_, i) => [from + i * 2000, start + (i * 2 * kmh) / 3.6 / 111195, LNG, kmh / 3.6, 8]);

async function lent({ body = {} } = {}) {
  const ctx = await setupEnv(), p = await newPerson(ctx, "meera@example.com", "Meera"), call = (m, path, b) => callApi(ctx.env, m, path, { cookie: p.cookie, body: b });
  const bike = (await call("POST", "/api/bikes", { name: "Splendor", reg_number: "MH12AB1234", expected_mileage_kmpl: 50, tank_capacity_l: 10, distance_mode: "gps_only" })).json.bike_id
    ?? (await call("GET", "/api/bikes")).json.bikes[0].id;
  const made = await call("POST", "/api/shares", { bike_id: bike, ...body });
  assert.equal(made.status, 201, made.text);
  const token = made.json.share.url.split("#")[1];
  const rider = (m, path, b, key = KEY, t = token) => callApi(ctx.env, m, `/api/ride${path}`, { body: b && { key, now: Date.now(), ...b }, headers: { "X-Ride": t, "X-Ride-Phone": key } });
  return { ctx, p, call, bike, token, made: made.json.share, rider, dash: async () => (await call("GET", `/api/dashboard?bike_id=${bike}`)).json };
}

test("a lent vehicle: one trip, started by whoever has it and ended only by the owner", async (t) => {
  t.mock.timers.enable({ apis: ["Date"], now: Date.parse("2026-12-23T10:00:00Z") });
  const l = await lent(), tick = (ms) => t.mock.timers.tick(ms);
  assert.match(l.made.url, /^https:\/\/bike-api\.test\/ride#[A-Za-z0-9_-]{22}$/);
  assert.equal((await l.dash()).share.status, "waiting");
  // The shared database knows only a hash of the link.
  assert.equal(l.ctx.accounts.prepare("SELECT COUNT(*) AS n FROM vehicle_links WHERE hash = ?").get(l.token).n, 0);
  assert.equal(l.ctx.accounts.prepare("SELECT COUNT(*) AS n FROM vehicle_links").get().n, 1);

  const see = (await l.rider("GET", "")).json;
  assert.deepEqual([see.status, see.owner, see.vehicle, see.number, see.busy], ["waiting", "Meera", "Splendor", "MH12AB1234", false]);
  assert.equal((await l.rider("POST", "/start", { name: "Ravi", fixes: [] })).status, 422, "not without a position");
  assert.equal((await l.rider("POST", "/fixes", { fixes: way(Date.now(), 1, 30) })).status, 409, "not started yet");
  const began = await l.rider("POST", "/start", { name: "  Ravi <b>  ", fixes: way(Date.now(), 1, 0) });
  assert.deepEqual([began.status, began.json.status, began.json.mine], [200, "riding", true]);
  // Tapped twice, or the answer was lost.
  assert.equal((await l.rider("POST", "/start", { name: "Ravi", fixes: way(Date.now(), 1, 0) })).json.mine, true);
  assert.equal(l.ctx.dbOf(l.p.id).prepare("SELECT COUNT(*) AS n FROM rides").get().n, 1);

  // Nobody else can start or send meanwhile, with the same link or in the app.
  assert.equal((await l.rider("POST", "/start", { fixes: way(Date.now(), 1, 0) }, OTHER)).json.other, true);
  assert.equal((await l.rider("POST", "/fixes", { fixes: [] }, OTHER)).json.other, true);
  assert.equal((await l.rider("GET", "", undefined, OTHER)).json.mine, false);
  assert.equal((await l.rider("GET", "", undefined, OTHER)).json.distance_m, undefined);
  for (const mode of ["auto", "rollover", "keep_open"]) {
    const r = await l.call("POST", "/api/rides/start", { bike_id: l.bike, mode, distance_mode: "gps_only" });
    assert.deepEqual([r.status, r.json.error], [409, "Ravi b has this vehicle now. End that trip first."], mode);
  }
  assert.equal((await l.call("POST", "/api/shares", { bike_id: l.bike })).status, 409);
  assert.equal((await l.call("POST", `/api/shares/${l.made.id}/cancel`, {})).status, 409);

  // Ten minutes at 36 km/h, the positions of a minute at a time and one packet twice.
  const path = way(Date.now() + 2000, 300, 36);
  for (let i = 0; i < 300; i += 30) {
    tick(60000);
    await l.rider("POST", "/fixes", { fixes: path.slice(i, i + 30) });
    if (i === 60) await l.rider("POST", "/fixes", { fixes: path.slice(i, i + 30) });
  }
  let live = (await l.call("GET", `/api/shares/live?bike_id=${l.bike}`)).json;
  assert.ok(Math.abs(live.share.distance_m - 5980) < 25, String(live.share.distance_m));
  assert.deepEqual([live.share.signal, live.share.rider_name, live.whole], ["ok", "Ravi b", true]);
  const have = live.points.length;
  // Only what is new from then on.
  tick(4000);
  await l.rider("POST", "/fixes", { fixes: way(Date.now() - 2000, 2, 36, path.at(-1)[1] + 0.0002) });
  live = (await l.call("GET", `/api/shares/live?bike_id=${l.bike}&share=${live.share.id}&after=${live.after}`)).json;
  assert.deepEqual([live.whole, live.points.length < 5, have > 250], [false, true, true]);

  // Location switched off: the owner's open app is told, once.
  const sent = [];
  l.ctx.objectOf(l.p.id).state.getWebSockets = () => [{ deserializeAttachment: () => ({ v: 2 }), send: (x) => sent.push(JSON.parse(x)), close() {} }];
  await l.rider("POST", "/fixes", { fixes: [], signal: "off" });
  await l.rider("POST", "/fixes", { fixes: [], signal: "off" });
  assert.equal(sent.length, 1);
  assert.ok(sent[0].changed.some((c) => c.includes("|shares|")));
  assert.equal((await l.dash()).share.signal, "off");

  // The browser has no way to end it.
  for (const x of ["/end", "/close", "/stop", "/cancel"]) assert.equal((await l.rider("POST", x, {})).status, 404);
  assert.equal((await l.rider("POST", `/../rides/${live.share.ride_id}/close`, {})).status, 401);

  const before = (await l.dash()).fuel_analytics;
  tick(60000);
  const end = await l.call("POST", `/api/rides/${live.share.ride_id}/close`, { at: new Date().toISOString(), gps_distance_m: 5, track_polyline: "x", place: "Home" });
  assert.equal(end.status, 200, end.text);
  const r = end.json.ride;
  assert.ok(Math.abs(r.distance_m - 6000) < 40, `${r.distance_m}: what was recorded there, not what this phone says`);
  assert.deepEqual([r.rider_name, r.status, r.close_method, r.end_place, r.elapsed_sec, r.stats.max_kmh], ["Ravi b", "closed", "owner_ended", "Home", 664, 36]);
  assert.ok(r.track_polyline.length > 8 && r.est_fuel_ml > 100);
  void before;

  // Over: for the phone, for the link and for its positions.
  assert.deepEqual([(await l.rider("POST", "/fixes", { fixes: path.slice(0, 5) })).json.gone, (await l.rider("GET", "")).status], [true, 410]);
  assert.equal(l.ctx.accounts.prepare("SELECT COUNT(*) AS n FROM vehicle_links").get().n, 0);
  assert.equal(l.ctx.dbOf(l.p.id).prepare("SELECT COUNT(*) AS n FROM share_points").get().n, 0);
  assert.equal((await l.dash()).share, null);
  // And the vehicle can be used and lent again.
  assert.equal((await l.call("POST", "/api/shares", { bike_id: l.bike })).status, 201);
});

test("holes in what the browser saw are counted straight and said", async (t) => {
  t.mock.timers.enable({ apis: ["Date"], now: Date.parse("2026-12-23T10:00:00Z") });
  const l = await lent({ body: { rider_name: "Ravi" } }), tick = (ms) => t.mock.timers.tick(ms);
  // This phone's clock is two hours behind.
  const wrong = 2 * 3600e3, body = (fixes, more) => ({ now: Date.now() - wrong, fixes: fixes.map(([a, ...b]) => [a - wrong, ...b]), ...more });
  await l.rider("POST", "/start", body(way(Date.now(), 1, 0)));
  tick(120000);
  await l.rider("POST", "/fixes", body(way(Date.now() - 118000, 60, 36)));
  await l.rider("POST", "/fixes", body([], { signal: "closed" }));
  tick(600000);
  await l.rider("POST", "/fixes", body(way(Date.now() - 20000, 10, 36, LAT + 0.05)));
  const s = (await l.call("GET", `/api/shares/live?bike_id=${l.bike}`)).json.share;
  assert.ok(Math.abs(s.hole_m - 4380) < 40 && Math.abs(s.distance_m - 5740) < 60, JSON.stringify(s));
  assert.equal(s.signal, "ok");
  const r = (await l.call("POST", `/api/rides/${s.ride_id}/close`, {})).json.ride;
  assert.deepEqual([r.gap_count, r.gap_m, r.track_quality, r.track_polyline.split(" ").length, r.rider_name], [1, s.hole_m, "gaps", 2, "Ravi"]);
  // The owner may know better from the meter.
  const again = await lent();
  await again.rider("POST", "/start", { fixes: way(Date.now(), 1, 0) });
  const id = (await again.dash()).open_ride.id;
  const e = (await again.call("POST", `/api/rides/${id}/close`, { distance_source: "manual_review", manual_distance_km: 12.5 })).json.ride;
  assert.deepEqual([e.distance_m, e.distance_source, e.rider_name], [12500, "manual_review", "Someone else"]);
});

test("a link ends when it is taken back, after a day, with the vehicle in use, and for others", async (t) => {
  t.mock.timers.enable({ apis: ["Date"], now: Date.parse("2026-12-23T10:00:00Z") });
  const l = await lent(), tick = (ms) => t.mock.timers.tick(ms);
  // Asked for again it is the same link, so the first message still works.
  assert.equal((await l.call("POST", "/api/shares", { bike_id: l.bike, rider_name: "Asha" })).json.share.url, l.made.url);
  // The owner rides first.
  const own = await l.call("POST", "/api/rides/start", { bike_id: l.bike, distance_mode: "gps_only" });
  assert.equal(own.status, 201);
  assert.equal((await l.rider("GET", "")).json.busy, true);
  assert.equal((await l.rider("POST", "/start", { fixes: way(Date.now(), 1, 0) })).json.busy, true);
  await l.call("POST", `/api/rides/${own.json.ride.id}/close`, { gps_distance_m: 1000 });
  assert.equal((await l.rider("GET", "")).json.busy, false);
  assert.equal((await l.call("POST", `/api/shares/${l.made.id}/cancel`, {})).status, 200);
  assert.equal((await l.rider("POST", "/start", { fixes: way(Date.now(), 1, 0) })).status, 410);

  const second = (await l.call("POST", "/api/shares", { bike_id: l.bike })).json.share, token = second.url.split("#")[1];
  assert.notEqual(second.url, l.made.url);
  tick(24 * 3600e3 + 1000);
  assert.equal((await l.rider("GET", "", undefined, KEY, token)).status, 410);
  assert.equal((await l.dash()).share, null);
  const third = (await l.call("POST", "/api/shares", { bike_id: l.bike })).json.share;
  assert.notEqual(third.url, second.url);
  // Guessing gets nowhere, and not often.
  for (const x of ["", "short", "A".repeat(22), "../../x"]) assert.equal((await l.rider("GET", "", undefined, KEY, x)).status, 410);
  let last;
  for (let i = 0; i < 70; i++) last = await l.rider("GET", "", undefined, KEY, "B".repeat(22));
  assert.equal(last.status, 429);
  // Someone else's vehicle cannot be lent, looked at or taken back.
  const b = await newPerson(l.ctx, "b@example.com");
  const by = (m, path, body) => callApi(l.ctx.env, m, path, { cookie: b.cookie, body });
  assert.equal((await by("POST", "/api/shares", { bike_id: l.bike })).status, 404);
  assert.equal((await by("GET", `/api/shares/live?bike_id=${l.bike}`)).json.share, null);
  assert.equal((await by("POST", `/api/shares/${third.id}/cancel`, {})).status, 404);
  assert.equal((await callApi(l.ctx.env, "POST", "/api/shares", { body: { bike_id: l.bike } })).status, 401);
  // A phone that died: after two quiet minutes another one goes on with the same trip.
  const t3 = third.url.split("#")[1];
  await l.rider("POST", "/start", { fixes: way(Date.now(), 1, 0) }, KEY, t3);
  tick(60000);
  assert.equal((await l.rider("POST", "/start", { fixes: way(Date.now(), 1, 0) }, OTHER, t3)).status, 409);
  tick(90000);
  assert.equal((await l.rider("POST", "/start", { fixes: way(Date.now(), 1, 0) }, OTHER, t3)).status, 200);
  assert.equal((await l.rider("POST", "/fixes", { fixes: [] }, KEY, t3)).json.other, true);
  // Deleting the running trip ends the link too.
  await l.call("DELETE", `/api/rides/${(await l.dash()).open_ride.id}`);
  assert.equal((await l.rider("GET", "", undefined, OTHER, t3)).status, 410);
});

test("the figures of a lent trip follow the rules of the app", () => {
  const w = {}, t0 = 1e12;
  assert.equal(take(w, [[t0, LAT, LNG, 0, 80]]).length, 0, "too weak");
  take(w, [[t0, LAT, LNG, 0, 8], [t0 + 2000, LAT + 1, LNG, 0, 8], [t0 + 3000, LAT + 0.00001, LNG, 0.1, 8], [t0 + 20000, LAT + 0.00001, LNG, 0.1, 8]]);
  assert.deepEqual([w.m, w.idle], [0, 20000], "no jump, and standing is counted once");
  take(w, [[t0 + 22000, LAT + 0.0002, LNG, 10, 8]]);
  assert.deepEqual([Math.round(w.m), w.moving], [22, 2000]);
  // The example of Google's own description of the format.
  assert.equal(encodeLine([[0, 38.5, -120.2], [0, 40.7, -120.95], [0, 43.252, -126.453]]), "_p~iF~ps|U_ulLnnqC_mqNvxq`@");
  assert.deepEqual(statsOf([]), { max_kmh: null, slow_kmh: null, stops: 0, profile: [] });
});

test("the petrol left goes down with every trip, also after a fill on a tank that was nearly full", async (t) => {
  t.mock.timers.enable({ apis: ["Date"], now: Date.parse("2026-12-23T04:00:00Z") });
  const l = await lent(), left = async () => { const f = (await l.dash()).fuel_analytics; return [f.estimated_fuel_ml, f.estimated_range_km]; };
  const trip = async (m) => { t.mock.timers.tick(60000); const r = await l.call("POST", "/api/rides/start", { bike_id: l.bike, distance_mode: "gps_only" }); t.mock.timers.tick(60000); return (await l.call("POST", `/api/rides/${r.json.ride.id}/close`, { gps_distance_m: m, distance_source: "gps" })).json.ride; };
  const fill = async (qty_l, is_full_tank) => { t.mock.timers.tick(60000); const r = await l.call("POST", "/api/fuel", { bike_id: l.bike, qty_l, rate: 105, is_full_tank }); assert.equal(r.status, 201, r.text); };
  // Part fills only, as with the first two fills of a new bike.
  await fill(4.55, false);
  await fill(1.96, false);
  assert.deepEqual(await left(), [6510, 326]);
  assert.equal((await trip(10897)).est_fuel_ml, 218);
  assert.deepEqual(await left(), [6292, 315]);
  await trip(3501);
  assert.deepEqual(await left(), [6222, 311]);
  // Filled up, a little ridden, topped up again: more than the tank holds never counts.
  await fill(4, true);
  await trip(25000);
  assert.deepEqual(await left(), [9500, 475]);
  await fill(3, false);
  assert.deepEqual(await left(), [10000, 500]);
  await trip(10000);
  assert.deepEqual(await left(), [9800, 490], "it used to stay full for the next hundred kilometres");
});

test("the app takes a trip over from the page, and the closed page is no news then", async (t) => {
  t.mock.timers.enable({ apis: ["Date"], now: Date.parse("2026-12-23T10:00:00Z") });
  const l = await lent(), signal = async () => (await l.dash()).share.signal, tick = (ms) => t.mock.timers.tick(ms);
  await l.rider("POST", "/start", { fixes: way(Date.now(), 1, 0) });
  tick(10000);
  assert.equal((await l.rider("POST", "/fixes", { fixes: way(Date.now() - 6000, 3, 36) })).json.in_app, false);
  await l.rider("POST", "/fixes", { fixes: [], signal: "closed" });
  assert.equal(await signal(), "closed");
  tick(4000);
  // The same key: the page has given it to the app.
  const a = await l.rider("POST", "/fixes", { app: true, fixes: way(Date.now() - 2000, 2, 36, LAT + 0.0009) });
  assert.deepEqual([a.json.in_app, await signal()], [false, "ok"]);
  assert.equal((await l.rider("POST", "/fixes", { fixes: [], signal: "closed" })).json.in_app, true);
  assert.equal(await signal(), "ok");
  await l.rider("POST", "/fixes", { app: true, fixes: [], signal: "off" });
  await l.rider("POST", "/fixes", { fixes: [], signal: "ok" });
  assert.equal(await signal(), "off", "what the app says counts");
  assert.equal((await l.call("GET", `/api/shares/live?bike_id=${l.bike}`)).json.share.in_app, true);
  // The app went quiet: the page counts again.
  tick(61000);
  assert.equal((await l.rider("POST", "/fixes", { fixes: [], signal: "ok" })).json.in_app, false);
  assert.equal(await signal(), "ok");
});
