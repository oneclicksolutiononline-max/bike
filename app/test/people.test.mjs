// People who use a vehicle again and again, each with a link and an account of their own; and help after a crash.
import test from "node:test";
import assert from "node:assert/strict";
import { callApi, newPerson, setupEnv } from "./support.mjs";
import { helpMail } from "../help.js";

const KEY = "a".repeat(32), OTHER = "b".repeat(32), LAT = 18.52, LNG = 73.85;
const way = (from, n, kmh, start = LAT) => Array.from({ length: n }, (_, i) => [from + i * 2000, start + (i * 2 * kmh) / 3.6 / 111195, LNG, kmh / 3.6, 8]);

async function home(bikeMore = {}) {
  const ctx = await setupEnv(), p = await newPerson(ctx, "meera@example.com", "Meera"), call = (m, path, b) => callApi(ctx.env, m, path, { cookie: p.cookie, body: b });
  await call("POST", "/api/bikes", { name: "Splendor", expected_mileage_kmpl: 50, tank_capacity_l: 10, distance_mode: "gps_only", ...bikeMore });
  const bike = (await call("GET", "/api/bikes")).json.bikes[0].id;
  const rider = (token, m, path, b, key = KEY) => callApi(ctx.env, m, `/api/ride${path}`, { body: b && { key, now: Date.now(), ...b }, headers: { "X-Ride": token, "X-Ride-Phone": key } });
  const add = async (name) => { const r = await call("POST", "/api/people", { bike_id: bike, name }); assert.equal(r.status, 201, r.text); return { ...r.json.person, token: r.json.person.url.split("#")[1] }; };
  return { ctx, p, call, bike, rider, add, list: async () => (await call("GET", `/api/people?bike_id=${bike}`)).json };
}

test("everyone has their own trips, petrol and account on one vehicle", async (t) => {
  t.mock.timers.enable({ apis: ["Date"], now: Date.parse("2026-12-24T06:00:00Z") });
  const h = await home(), tick = (ms) => t.mock.timers.tick(ms);
  await h.call("POST", "/api/fuel", { bike_id: h.bike, qty_l: 5, rate: 100 });
  const ravi = await h.add("Ravi"), asha = await h.add("Asha");
  assert.equal((await h.call("POST", "/api/people", { bike_id: h.bike, name: "ravi" })).status, 409, "one name only once");
  assert.equal((await h.call("POST", "/api/people", { bike_id: h.bike, name: " " })).status, 400);

  let see = (await h.rider(ravi.token, "GET", "")).json;
  assert.deepEqual([see.status, see.owner, see.vehicle, see.person.name, see.busy], ["waiting", "Meera", "Splendor", "Ravi", false]);

  const ride = async (who, n) => {
    const began = await h.rider(who.token, "POST", "/start", { name: "Somebody", fixes: way(Date.now(), 1, 0) });
    assert.deepEqual([began.status, began.json.mine], [200, true], began.text);
    const path = way(Date.now() + 2000, n * 30, 36);
    for (let i = 0; i < path.length; i += 30) { tick(60000); assert.equal((await h.rider(who.token, "POST", "/fixes", { fixes: path.slice(i, i + 30) })).status, 200); }
  };
  await ride(ravi, 10);
  assert.equal((await h.call("GET", `/api/dashboard?bike_id=${h.bike}`)).json.open_ride.rider_name, "Ravi", "never another name");
  assert.equal((await h.rider(asha.token, "GET", "")).json.busy, true);
  assert.equal((await h.rider(asha.token, "POST", "/start", { fixes: way(Date.now(), 1, 0) })).status, 409);
  assert.equal((await h.call("DELETE", `/api/people/${ravi.id}`)).status, 409, "not during a trip");
  // Only the phone that rides can end it, and Asha's link not at all.
  assert.equal((await h.rider(ravi.token, "POST", "/end", {}, OTHER)).json.other, true);
  assert.equal((await h.rider(asha.token, "POST", "/end", {})).json.status, "waiting");
  assert.equal((await h.call("GET", `/api/shares/live?bike_id=${h.bike}`)).json.share.own, true, "ending it does not end the link");
  const end = await h.rider(ravi.token, "POST", "/end", { place: "Office" });
  assert.equal(end.status, 200, end.text);
  assert.ok(Math.abs(end.json.ride.distance_m - 5980) < 30, String(end.json.ride.distance_m));
  assert.deepEqual([end.json.status, end.json.person.month_trips, end.json.person.entries[0].end_place], ["waiting", 1, "Office"]);
  // 6 km at 50 km/l and 100 rupees a litre.
  assert.ok(Math.abs(end.json.person.month_cost_paise - 1196) < 12, String(end.json.person.month_cost_paise));
  assert.equal((await h.rider(ravi.token, "POST", "/end", {})).json.person.trips, 1, "twice is once");
  const late = await h.rider(ravi.token, "POST", "/fixes", { fixes: [] });
  assert.deepEqual([late.status, late.json.gone, late.json.person], [410, true, true]);

  // The same link again.
  tick(3600e3);
  await ride(ravi, 5);
  // The owner can end it as well.
  const open = (await h.call("GET", `/api/dashboard?bike_id=${h.bike}`)).json.open_ride;
  assert.equal((await h.call("POST", `/api/rides/${open.id}/close`, {})).status, 200);
  see = (await h.rider(ravi.token, "GET", "")).json;
  assert.deepEqual([see.status, see.person.trips], ["waiting", 2]);

  // Petrol that Ravi paid for goes into the tank of the vehicle and onto Ravi's account, once.
  for (let i = 0; i < 2; i++) assert.equal((await h.rider(ravi.token, "POST", "/fuel", { amount: "200", id: "tap-1" })).status, 200);
  const logs = (await h.call("GET", `/api/fuel?bike_id=${h.bike}`)).json.fuel_logs;
  assert.deepEqual([logs.length, logs.filter((f) => f.paid_by === ravi.id).map((f) => [f.amount_paise, f.qty_ml])], [2, [[20000, 2000]]]);

  const money = await h.call("POST", `/api/people/${ravi.id}/money`, { kind: "got", amount: 50, id: "11111111-aaaa", note: "cash" });
  assert.equal(money.status, 201, money.text);
  await h.call("POST", `/api/people/${ravi.id}/money`, { kind: "got", amount: 50, id: "11111111-aaaa" });
  const l = await h.list(), r = l.people.find((x) => x.name === "Ravi");
  assert.equal(r.balance_paise, 20000 - 5000 - r.cost_paise);
  assert.deepEqual([l.people.find((x) => x.name === "Asha").trips, l.me.month_trips, l.me.month_petrol_paise], [0, 0, 50000]);
  const one = (await h.call("GET", `/api/people/${ravi.id}`)).json;
  assert.deepEqual(one.entries.map((e) => e.kind).sort(), ["got", "petrol", "trip", "trip"]);
  await h.call("DELETE", `/api/people/${ravi.id}/money/11111111-aaaa`);
  assert.equal((await h.call("GET", `/api/people/${ravi.id}`)).json.person.money_paise, 0);

  // A new link makes the old one useless; the account stays.
  const url = (await h.call("POST", `/api/people/${ravi.id}/link`, {})).json.url;
  tick(61000);
  assert.equal((await h.rider(ravi.token, "GET", "")).status, 410);
  assert.equal((await h.rider(url.split("#")[1], "GET", "")).json.person.trips, 2);
  const dump = await h.call("GET", "/api/backup/export");
  assert.ok(!dump.text.includes(url.split("#")[1]) && dump.json.data.people.length === 2, "no link in a backup");
  assert.equal((await h.call("DELETE", `/api/people/${ravi.id}`)).status, 200);
  tick(61000);
  assert.equal((await h.rider(url.split("#")[1], "GET", "")).status, 410);
  assert.deepEqual((await h.list()).people.map((x) => x.name), ["Asha"]);
  assert.equal(h.ctx.accounts.prepare("SELECT COUNT(*) AS n FROM vehicle_links").get().n, 1);
});

test("a link for one trip and people beside each other; nobody sees another account", async () => {
  const h = await home(), ravi = await h.add("Ravi");
  const token = (await h.call("POST", "/api/shares", { bike_id: h.bike })).json.share.url.split("#")[1];
  // The vehicle has been promised to someone.
  assert.equal((await h.rider(ravi.token, "POST", "/start", { fixes: way(Date.now(), 1, 0) })).json.busy, true);
  assert.equal((await h.rider(token, "GET", "")).json.person, undefined);
  assert.equal((await h.rider(token, "POST", "/fuel", { amount: 100 })).status, 404, "only with a link of one's own");
  assert.equal((await h.rider(token, "POST", "/start", { name: "Guest", fixes: way(Date.now(), 1, 0) })).status, 200);
  assert.equal((await h.rider(token, "POST", "/end", {})).status, 404, "a lent vehicle is ended by its owner");
  const thief = await newPerson(h.ctx, "other@example.com", "Other"), ask = (m, path, body) => callApi(h.ctx.env, m, path, { cookie: thief.cookie, body });
  for (const [m, path] of [["GET", ""], ["DELETE", ""], ["POST", "/link"], ["POST", "/money"]]) assert.equal((await ask(m, `/api/people/${ravi.id}${path}`, m === "POST" ? {} : undefined)).status, 404);
  assert.equal((await ask("POST", "/api/people", { bike_id: h.bike, name: "X" })).status, 404);
  assert.equal((await h.rider(ravi.token, "POST", "/fuel", { amount: 100 })).status, 422, "no price known yet");
});

test("after a crash the family is written to, with the place, and nobody else can do it", async () => {
  const h = await home(), sent = [];
  h.ctx.env.EMAIL = { send: async (m) => { if (m.to === "bad@example.com") throw Object.assign(new Error("no"), { code: "E_X" }); sent.push(m); } };
  const now = (key, body) => callApi(h.ctx.env, "POST", "/api/help/now", { body: { now: Date.now(), at: Date.now() - 60000, ...body }, headers: { "X-Help": key } });
  const put = (people) => h.call("PUT", "/api/help", { people, lang: "mr" });
  for (const bad of [{ name: "Aai" }, { phone: "9876543210" }, { name: "Aai", phone: "12" }, { name: "Aai", email: "x@y" }]) assert.equal((await put([bad])).status, 400, JSON.stringify(bad));
  const saved = await put([{ name: "Aai", phone: "98765 43210", email: "Aai@Example.com" }, { name: "Baba", email: "bad@example.com" }, {}]);
  assert.deepEqual([saved.status, saved.json.people], [200, [{ name: "Aai", phone: "9876543210", email: "aai@example.com" }, { name: "Baba", phone: null, email: "bad@example.com" }]]);
  const { key } = saved.json;
  assert.equal((await put(saved.json.people)).json.key, key, "the phone keeps its key");

  const r = await now(key, { kind: "crash", lat: 18.5204, lng: 73.8567 });
  assert.deepEqual([r.status, r.json.sent, r.json.failed], [200, 1, 1]);
  assert.equal(sent[0].to, "aai@example.com");
  assert.match(sent[0].subject, /Meera यांचा अपघात/);
  for (const part of [sent[0].text, sent[0].html]) assert.ok(part.includes("query=18.520400,73.856700") && part.includes("may have had an accident"));
  await now(key, { kind: "fine" });
  assert.ok(sent[1].subject.includes("ठीक") && !sent[1].text.includes("maps"));

  assert.equal((await now("A".repeat(22), { kind: "crash" })).status, 404);
  assert.equal((await now(key, { kind: "advert" })).status, 400);
  assert.equal((await h.rider(key, "GET", "")).status, 410, "this key opens no vehicle");
  let last;
  for (let i = 0; i < 8; i++) last = await now(key, { kind: "test" });
  assert.equal(last.status, 429, "not a way to send any number of mails");
  assert.equal((await put([])).json.key, null);
  assert.ok(!helpMail("crash", "<b>x</b>", "en", null, 0).html.includes("<b>"));
});
