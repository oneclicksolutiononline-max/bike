import test from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { DatabaseSync } from "node:sqlite";
import worker, { UserData } from "../worker.js";
import { hashPin } from "../user_api.js";
import { USER_SCHEMA } from "../user_schema.js";
import { render } from "../scripts/build-user-schema.mjs";

const APP_DIR = path.resolve(import.meta.dirname, "..");

function createD1Shim(db) {
  const wrapStmt = (sql, params = []) => ({
    bind(...args) {
      return wrapStmt(sql, args);
    },
    async first() {
      const stmt = db.prepare(sql);
      const row = stmt.get(...params);
      return row ?? null;
    },
    async all() {
      const stmt = db.prepare(sql);
      const results = stmt.all(...params);
      return { results, success: true };
    },
    async run() {
      const stmt = db.prepare(sql);
      const info = stmt.run(...params);
      return { success: true, meta: { changes: Number(info.changes || 0), last_row_id: Number(info.lastInsertRowid || 0) } };
    },
  });
  return {
    prepare: (sql) => wrapStmt(sql),
    async batch(stmts) {
      db.exec("BEGIN");
      try {
        const out = [];
        for (const s of stmts) out.push(await s.run());
        db.exec("COMMIT");
        return out;
      } catch (e) {
        db.exec("ROLLBACK");
        throw e;
      }
    },
  };
}

function createMediaShim() {
  const map = new Map();
  return {
    async put(key, buf, opts = {}) {
      map.set(key, { bytes: new Uint8Array(buf), contentType: opts.httpMetadata?.contentType || "application/octet-stream" });
    },
    async get(key) {
      const item = map.get(key);
      if (!item) return null;
      return {
        body: item.bytes,
        httpMetadata: { contentType: item.contentType },
        writeHttpMetadata(h) { h.set("Content-Type", item.contentType); },
        async arrayBuffer() { return item.bytes.buffer.slice(item.bytes.byteOffset, item.bytes.byteOffset + item.bytes.byteLength); },
      };
    },
    async delete(key) {
      map.delete(key);
    },
    _keys: () => Array.from(map.keys()),
  };
}

/** The storage a Durable Object gets, on a private in-memory database. */
function createObjectStorage() {
  const db = new DatabaseSync(":memory:");
  let inTransaction = false;
  return {
    db,
    sql: {
      exec(query, ...params) {
        const rows = db.prepare(query).all(...params);
        return { toArray: () => rows };
      },
    },
    transactionSync(run) {
      if (inTransaction) return run();
      inTransaction = true;
      db.exec("BEGIN");
      try {
        const out = run();
        db.exec("COMMIT");
        return out;
      } catch (e) {
        db.exec("ROLLBACK");
        throw e;
      } finally {
        inTransaction = false;
      }
    },
  };
}

const MIGRATIONS = fs.readdirSync(path.join(APP_DIR, "migrations")).sort();
const readMigration = (f) => fs.readFileSync(path.join(APP_DIR, "migrations", f), "utf8");

/**
 * `accounts` is the shared D1 database, `db` the owner's private one, and
 * `dbOf(id)` anyone else's.
 */
async function setupEnv({ seedV1 = "" } = {}) {
  const accounts = new DatabaseSync(":memory:");
  accounts.exec(readMigration(MIGRATIONS[0]));
  if (seedV1) accounts.exec(seedV1);
  for (const f of MIGRATIONS.slice(1)) accounts.exec(readMigration(f));
  accounts.exec(`INSERT INTO users (id, email, legacy, created_at, updated_at) VALUES ('usr_owner', 'owner@example.com', 1, '', '')`);
  const objects = new Map();
  const mails = [];
  const env = {
    DB: createD1Shim(accounts),
    MEDIA: createMediaShim(),
    SESSION_SECRET: "test-secret-key-at-least-32-chars-long-012345",
    CREDENTIALS_MASTER_KEY: "0123456789abcdef0123456789abcdef",
    EMAIL: { send: async (m) => { mails.push(m); return { messageId: "m" }; } },
  };
  const open = (id) => {
    if (!objects.has(id)) {
      const storage = createObjectStorage();
      for (const q of USER_SCHEMA) storage.db.exec(q);
      objects.set(id, { storage, object: new UserData({ storage, blockConcurrencyWhile: (f) => f() }, env) });
    }
    return objects.get(id);
  };
  env.USERS = { idFromName: (id) => id, get: (id) => ({ fetch: (r) => open(id).object.fetch(r) }) };
  return { accounts, db: open("usr_owner").storage.db, dbOf: (id) => open(id).storage.db, env, mails };
}

async function callApi(env, method, urlPath, { body, cookie, headers = {} } = {}) {
  const h = { ...headers };
  if (body !== undefined) h["Content-Type"] = "application/json";
  if (cookie) h["Cookie"] = cookie;
  const req = new Request(`https://bike-api.test${urlPath}`, {
    method,
    headers: h,
    body: body !== undefined ? JSON.stringify(body) : undefined,
  });
  const res = await worker.fetch(req, env, {});
  const text = await res.text();
  let json = null;
  try { json = JSON.parse(text); } catch { /* non-json */ }
  const setCookie = res.headers.get("Set-Cookie");
  return { status: res.status, json, text, setCookie };
}

async function authCookie(env) {
  const salt = "00112233445566778899aabbccddeeff";
  for (const [k, v] of [["pin_salt", salt], ["pin_hash", await hashPin("1234", salt)]]) {
    await env.DB.prepare("INSERT OR REPLACE INTO app_config (key, value, updated_at) VALUES (?, ?, '')").bind(k, v).run();
  }
  const r = await callApi(env, "POST", "/api/auth/login", { body: { pin: "1234" } });
  assert.equal(r.status, 200, r.text);
  return r.setCookie.split(";")[0];
}

/** Signs a new person up by email and returns their cookie and id. */
async function newPerson({ env, mails }, email, name = "Asha") {
  await callApi(env, "POST", "/api/auth/code", { body: { email }, headers: { "CF-Connecting-IP": email } });
  const v = await callApi(env, "POST", "/api/auth/code/verify", { body: { email, code: mails.at(-1).subject.slice(0, 6) } });
  assert.equal(v.json.new_user, true, v.text);
  const s = await callApi(env, "POST", "/api/auth/signup", {
    body: { signup_token: v.json.signup_token, first_name: name, surname: "Test", birth_date: "1995-04-03", country: "India", phone: "+91 9000000000" },
  });
  assert.equal(s.status, 200, s.text);
  return { cookie: s.setCookie.split(";")[0], id: s.json.user.id, user: s.json.user };
}

test("v1 populated database migrates cleanly to v2 preserving all data and constraints", async () => {
  const seedV1 = `
    INSERT INTO bikes (id, name, reg_number, tank_capacity_ml, initial_odo_m, expected_mileage_kmpl, is_active, created_at, updated_at)
    VALUES ('bike_v1', 'Commuter 125', 'MH00XX0001', 12000, 1000000, 50, 1, '2026-12-01T00:00:00Z', '2026-12-01T00:00:00Z');
    INSERT INTO readings (id, bike_id, odo_m, reading_at, business_date, source, created_at, updated_at)
    VALUES ('rdg_1', 'bike_v1', 1000000, '2026-12-01T08:00:00Z', '2026-12-01', 'initial', '2026-12-01T08:00:00Z', '2026-12-01T08:00:00Z'),
           ('rdg_2', 'bike_v1', 1012000, '2026-12-01T09:00:00Z', '2026-12-01', 'manual', '2026-12-01T09:00:00Z', '2026-12-01T09:00:00Z');
    INSERT INTO rides (id, bike_id, business_date, start_reading_id, start_odo_m, start_at, end_reading_id, end_odo_m, end_at, distance_m, status, created_at, updated_at)
    VALUES ('ride_v1_closed', 'bike_v1', '2026-12-01', 'rdg_1', 1000000, '2026-12-01T08:00:00Z', 'rdg_2', 1012000, '2026-12-01T09:00:00Z', 12000, 'closed', '2026-12-01T08:00:00Z', '2026-12-01T09:00:00Z'),
           ('ride_v1_open', 'bike_v1', '2026-12-02', 'rdg_2', 1012000, '2026-12-02T08:00:00Z', NULL, NULL, NULL, NULL, 'open', '2026-12-02T08:00:00Z', '2026-12-02T08:00:00Z');
    INSERT INTO fuel_logs (id, bike_id, odo_m, business_date, filled_at, qty_ml, rate_paise, computed_amount_paise, amount_paise, is_full_tank, created_at, updated_at)
    VALUES ('fuel_v1', 'bike_v1', 1000000, '2026-12-01', '2026-12-01T08:05:00Z', 2500, 10540, 26350, 26350, 1, '2026-12-01T08:05:00Z', '2026-12-01T08:05:00Z');
  `;
  const { accounts, db, env } = await setupEnv({ seedV1 });


  // Existing rows preserved verbatim
  const ride = accounts.prepare("SELECT * FROM rides WHERE id = 'ride_v1_closed'").get();
  assert.equal(ride.distance_m, 12000);
  assert.equal(ride.odo_distance_m, 12000);
  assert.equal(ride.distance_source, "odo");
  assert.equal(ride.start_reading_id, "rdg_1");

  const fuel = accounts.prepare("SELECT * FROM fuel_logs WHERE id = 'fuel_v1'").get();
  assert.equal(fuel.amount_paise, 26350);
  assert.equal(fuel.odo_m, 1000000);

  // One-open-ride unique index still enforced
  assert.throws(() => {
    accounts.exec(`INSERT INTO rides (id, bike_id, business_date, start_at, status, created_at, updated_at)
             VALUES ('ride_dup_open', 'bike_v1', '2026-12-03', '2026-12-03T08:00:00Z', 'open', '2026-12-03T08:00:00Z', '2026-12-03T08:00:00Z')`);
  });

  // Nullable odometer works for GPS-only ride after migration
  const cookie = await authCookie(env);
  const roll = await callApi(env, "POST", "/api/rides/start", {
    cookie,
    body: { bike_id: "bike_v1", distance_mode: "gps_only", mode: "rollover", ride_purpose: "rapido" },
  });
  assert.equal(roll.status, 201);
  assert.equal(roll.json.ride.start_odo_m, null);
  assert.equal(roll.json.ride.start_reading_id, null);
  assert.equal(roll.json.closed_ride.id, "ride_v1_open");

  // The owner's old rows now live in their own database, copied once.
  assert.equal(db.prepare("SELECT distance_m FROM rides WHERE id = 'ride_v1_closed'").get().distance_m, 12000);
  assert.equal(db.prepare("SELECT COUNT(*) AS n FROM bikes").get().n, 1);
});

test("GPS-only bike setup, idempotent ride start, fuel without reading, and dashboard null-safety", async () => {
  const { db, env } = await setupEnv();
  const cookie = await authCookie(env);

  const bRes = await callApi(env, "POST", "/api/bikes", {
    cookie,
    body: { name: "GPS Test Bike", distance_mode: "gps_only", expected_mileage_kmpl: 60, default_fuel_price: 105 },
  });
  assert.equal(bRes.status, 201);
  const bikeId = bRes.json.id;

  // Must NOT fabricate a fake initial reading row
  const rdgCount = db.prepare("SELECT COUNT(*) AS cnt FROM readings WHERE bike_id = ?").get(bikeId).cnt;
  assert.equal(rdgCount, 0);

  // Start GPS-only ride with client_ride_id (simulate double tap)
  const s1 = await callApi(env, "POST", "/api/rides/start", {
    cookie,
    body: { bike_id: bikeId, distance_mode: "gps_only", client_ride_id: "cli-ride-1", ride_purpose: "personal" },
  });
  assert.equal(s1.status, 201);
  assert.equal(s1.json.ride.start_odo_m, null);

  const s2 = await callApi(env, "POST", "/api/rides/start", {
    cookie,
    body: { bike_id: bikeId, distance_mode: "gps_only", client_ride_id: "cli-ride-1" },
  });
  assert.equal(s2.status, 200);
  assert.equal(s2.json.idempotent_replay, true);
  assert.equal(s2.json.ride.id, s1.json.ride.id);

  // Refuel without odometer keeps ride open
  const fRes = await callApi(env, "POST", "/api/fuel", {
    cookie,
    body: { bike_id: bikeId, qty_l: "2.5", rate: "105.40", is_full_tank: false, client_id: "fuel-cli-1" },
  });
  assert.equal(fRes.status, 201);
  assert.equal(fRes.json.ride_kept_open, true);
  assert.equal(fRes.json.fuel_log.odo_m, null);
  assert.equal(fRes.json.fuel_log.amount_paise, 26350);

  // Close with 10.19 km GPS -> 0.170 L, ₹17.83
  const cRes = await callApi(env, "POST", `/api/rides/${s1.json.ride.id}/close`, {
    cookie,
    body: { gps_distance_m: 10190, distance_source: "gps", elapsed_sec: 1500, moving_sec: 1200 },
  });
  assert.equal(cRes.status, 200);
  assert.equal(cRes.json.distance_m, 10190);
  assert.equal(cRes.json.ride.est_fuel_ml, 170);
  assert.equal(cRes.json.ride.est_fuel_cost_paise, 1783); // round((10.19/60) * 10500) = ₹17.83

  const dash = await callApi(env, "GET", `/api/dashboard?bike_id=${bikeId}`, { cookie });
  assert.equal(dash.status, 200);
  assert.equal(dash.json.latest_odo_m, null);
  assert.equal(dash.json.today_completed_m, 10190);
});

test("Both mode ride keeps both distances and reports authoritative only once", async () => {
  const { env } = await setupEnv();
  const cookie = await authCookie(env);
  const bRes = await callApi(env, "POST", "/api/bikes", {
    cookie,
    body: { name: "Both Mode Bike", distance_mode: "both", initial_odo_km: "100", expected_mileage_kmpl: 50, default_fuel_price: 105 },
  });
  const bikeId = bRes.json.id;

  const s = await callApi(env, "POST", "/api/rides/start", {
    cookie,
    body: { bike_id: bikeId, distance_mode: "both", odo_km: "100.00" },
  });
  assert.equal(s.status, 201);

  const c = await callApi(env, "POST", `/api/rides/${s.json.ride.id}/close`, {
    cookie,
    body: { odo_km: "110.00", gps_distance_m: 10190 },
  });
  assert.equal(c.status, 200);
  assert.equal(c.json.ride.odo_distance_m, 10000);
  assert.equal(c.json.ride.gps_distance_m, 10190);
  assert.equal(c.json.ride.distance_m, 10000); // default verified odo in Both mode
  assert.equal(c.json.ride.distance_source, "odo");

  const rep = await callApi(env, "GET", `/api/reports?bike_id=${bikeId}&period=monthly`, { cookie });
  assert.equal(rep.status, 200);
  assert.equal(rep.json.summary.total_distance_m, 10000); // summed once!
});

test("Full-to-full mileage (300 km / (2 + 4) L = 50 km/L) and paid ride profit (₹205 / ₹195 -> ₹127)", async () => {
  const { env } = await setupEnv();
  const cookie = await authCookie(env);
  const bRes = await callApi(env, "POST", "/api/bikes", {
    cookie,
    body: { name: "Work Bike", distance_mode: "both", initial_odo_km: "1000", tank_capacity_l: "12", default_fuel_price: 105 },
  });
  const bikeId = bRes.json.id;

  // Full-to-full: 1000 full, 1100 2L intermediate, 1300 4L closing full
  await callApi(env, "POST", "/api/fuel", { cookie, body: { bike_id: bikeId, odo_km: "1000", qty_l: "5", rate: "105", is_full_tank: true } });
  await callApi(env, "POST", "/api/fuel", { cookie, body: { bike_id: bikeId, odo_km: "1100", qty_l: "2", rate: "105", is_full_tank: false } });
  await callApi(env, "POST", "/api/fuel", { cookie, body: { bike_id: bikeId, odo_km: "1300", qty_l: "4", rate: "105", is_full_tank: true } });

  const fRes = await callApi(env, "GET", `/api/fuel?bike_id=${bikeId}`, { cookie });
  assert.equal(fRes.json.analytics.measured_mileage_kmpl, 50);

  // Paid ride job — Gross ₹205, 3+25+2=30 km, 50 km/L, ₹105/L, ₹10 fee, ₹5 parking -> 0.60 L, ₹63 fuel, ₹127 net
  const rStart = await callApi(env, "POST", "/api/rides/start", {
    cookie,
    body: { bike_id: bikeId, distance_mode: "gps_only", ride_purpose: "rapido" },
  });
  const jGross = await callApi(env, "POST", `/api/rides/${rStart.json.ride.id}/jobs`, {
    cookie,
    body: {
      platform: "rapido",
      gross_fare: "205",
      deductions: "10",
      parking: "5",
      pickup_km: "3",
      paid_km: "25",
      empty_return_km: "2",
      duration_sec: 3600,
    },
  });
  assert.equal(jGross.status, 201);
  assert.equal(jGross.json.economics.work_m, 30000);
  assert.equal(jGross.json.economics.est_fuel_ml, 600);
  assert.equal(jGross.json.economics.est_fuel_cost_paise, 6300);
  assert.equal(jGross.json.economics.net_receipts_paise, 19500);
  assert.equal(jGross.json.economics.net_earnings_paise, 12700);

  // Net payout ₹195 with same costs -> exact same ₹127 net
  const jNet = await callApi(env, "POST", `/api/rides/${rStart.json.ride.id}/jobs`, {
    cookie,
    body: {
      platform: "rapido",
      gross_fare: "195",
      is_net_payout: true,
      parking: "5",
      pickup_km: "3",
      paid_km: "25",
      empty_return_km: "2",
      duration_sec: 3600,
    },
  });
  assert.equal(jNet.status, 201);
  assert.equal(jNet.json.economics.net_earnings_paise, 12700);
});

test("Routes proxy handles missing key cleanly, optimistic conflict logs, trace deletion preserves finance, backup/restore works", async () => {
  const { env } = await setupEnv({ routesKey: "" });
  const cookie = await authCookie(env);

  // Missing GOOGLE_ROUTES_API_KEY -> 503 with honest flag
  const rt = await callApi(env, "POST", "/api/routes/compute", {
    cookie,
    body: { origin: { lat: 19.0, lng: 72.8 }, destination: { lat: 19.1, lng: 72.9 } },
  });
  assert.equal(rt.status, 503);
  assert.equal(rt.json.needs_routes_key, true);

  // Optimistic locking conflict & trace delete
  const bRes = await callApi(env, "POST", "/api/bikes", { cookie, body: { name: "Sync Bike", distance_mode: "gps_only" } });
  const rStart = await callApi(env, "POST", "/api/rides/start", { cookie, body: { bike_id: bRes.json.id, distance_mode: "gps_only" } });
  const rideId = rStart.json.ride.id;

  const upd1 = await callApi(env, "POST", `/api/rides/${rideId}/sync-summary`, {
    cookie,
    body: { expected_version: 1, gps_distance_m: 4000 },
  });
  assert.equal(upd1.status, 200);
  const conflict = await callApi(env, "POST", `/api/rides/${rideId}/sync-summary`, {
    cookie,
    body: { expected_version: 1, gps_distance_m: 5000 },
  });
  assert.equal(conflict.status, 409);
  assert.equal(conflict.json.conflict, true);

  const cList = await callApi(env, "GET", "/api/sync/conflicts", { cookie });
  assert.equal(cList.json.conflicts.length, 1);

  // Upload encrypted trace chunk & delete trace independently of ride/financial records
  const ch = await callApi(env, "POST", `/api/rides/${rideId}/trace-chunk`, {
    cookie,
    body: { chunk_index: 0, point_count: 10, ciphertext_base64: Buffer.from("encrypted-bytes").toString("base64") },
  });
  assert.equal(ch.status, 201);
  assert.equal(env.MEDIA._keys().length, 1);
  const del = await callApi(env, "DELETE", `/api/rides/${rideId}/trace`, { cookie });
  assert.equal(del.status, 200);
  assert.equal(del.json.deleted_chunks, 1);
  assert.equal(env.MEDIA._keys().length, 0);

  // Ride still intact
  const still = await callApi(env, "GET", `/api/rides/${rideId}`, { cookie });
  assert.equal(still.status, 200);
  assert.equal(still.json.ride.gps_distance_m, 4000);

  // Backup v2 export + restore dry-run
  const exp = await callApi(env, "GET", "/api/backup/export", { cookie });
  assert.equal(exp.status, 200);
  assert.equal(exp.json.version, 2);
  assert.equal(exp.json.media_bytes_included, false);
  const dry = await callApi(env, "POST", "/api/backup/restore", { cookie, body: { dry_run: true, data: exp.json.data } });
  assert.equal(dry.status, 200);
  assert.equal(dry.json.summary.bikes.incoming, 1);
});

test("Routes proxy with mocked Google Routes API marks shortest/fastest separately and calls via without alternatives", async () => {
  const { env } = await setupEnv();
  const cookie = await authCookie(env);
  await saveGoogleKey(env, cookie);
  const calls = [];
  const origFetch = globalThis.fetch;
  globalThis.fetch = async (url, init) => {
    calls.push({ url, body: JSON.parse(init.body), headers: init.headers });
    if (calls.length === 1) {
      return new Response(JSON.stringify({
        routes: [
          { distanceMeters: 9500, duration: "1680s", staticDuration: "1500s", polyline: { encodedPolyline: "aaaa_short_route_polyline_123456" }, description: "Short route" },
          { distanceMeters: 12000, duration: "1500s", staticDuration: "1400s", polyline: { encodedPolyline: "bbbb_fast_route_polyline_654321" }, description: "Fast route" },
        ],
      }), { status: 200 });
    }
    return new Response(JSON.stringify({
      routes: [
        { distanceMeters: 11000, duration: "1600s", staticDuration: "1550s", polyline: { encodedPolyline: "cccc_via_route_polyline_987654" }, description: "Via bypass" },
      ],
    }), { status: 200 });
  };
  try {
    const rt = await callApi(env, "POST", "/api/routes/compute", {
      cookie,
      body: {
        origin: { lat: 19.0, lng: 72.8 },
        destination: { lat: 19.1, lng: 72.9 },
        intermediates: [{ lat: 19.05, lng: 72.85 }],
      },
    });
    assert.equal(rt.status, 200);
    assert.equal(calls.length, 2);
    assert.equal(calls[0].body.travelMode, "TWO_WHEELER");
    assert.equal(calls[0].body.computeAlternativeRoutes, true);
    assert.equal(calls[1].body.computeAlternativeRoutes, false);
    assert.equal(calls[1].body.intermediates[0].via, true);
    assert.ok(calls[0].headers["X-Goog-FieldMask"].includes("routes.routeToken"));
    assert.ok(!calls[1].headers["X-Goog-FieldMask"].includes("routes.routeToken"));
    const shortest = rt.json.routes.find((r) => r.distance_m === 9500);
    const fastest = rt.json.routes.find((r) => r.duration_sec === 1500);
    assert.ok(shortest.badges.includes("shortest"));
    assert.ok(!shortest.badges.includes("fastest"));
    assert.ok(fastest.badges.includes("fastest"));
    assert.ok(!fastest.badges.includes("shortest"));
  } finally {
    globalThis.fetch = origFetch;
  }
});

test("API integrations vault enforces step-up PIN, encrypts keys with AES-256-GCM, preserves valid key on bad replacement, and never leaks in backups", async () => {
  const { db, env } = await setupEnv();
  env.CREDENTIALS_MASTER_KEY = "super-secret-master-key-for-aes-gcm-tests-32b";
  const cookie = await authCookie(env);

  // Without step-up PIN -> 403
  const noStep = await callApi(env, "PUT", "/api/integrations/anthropic", {
    cookie,
    body: { api_key: "sk-ant-valid-1234567890" },
  });
  assert.equal(noStep.status, 403);
  assert.equal(noStep.json.needs_step_up, true);

  // Verify PIN -> obtain step-up token
  const vBad = await callApi(env, "POST", "/api/auth/verify-pin", { cookie, body: { pin: "9999" } });
  assert.equal(vBad.status, 401);
  const vOk = await callApi(env, "POST", "/api/auth/verify-pin", { cookie, body: { pin: "1234" } });
  assert.equal(vOk.status, 200);
  const stepToken = vOk.json.step_up_token;

  const origFetch = globalThis.fetch;
  try {
    // 1. Add valid Anthropic key -> encrypted in D1, masked in response
    globalThis.fetch = async () => new Response(JSON.stringify({ stop_reason: "end_turn", content: [{ type: "text", text: "OK" }] }), { status: 200 });
    const rawKey = "sk-ant-api03-TESTSECRETKEYVALUE9876";
    const addOk = await callApi(env, "PUT", "/api/integrations/anthropic", {
      cookie,
      headers: { "X-Step-Up-Token": stepToken },
      body: { api_key: rawKey, model_id: "claude-sonnet-5-6" },
    });
    assert.equal(addOk.status, 200);
    assert.equal(addOk.json.masked_key, "sk-ant••••9876");
    assert.ok(!addOk.text.includes(rawKey));

    // Confirm raw key NEVER appears in D1 ciphertext row
    const d1Row = db.prepare("SELECT * FROM integrations WHERE id = 'anthropic'").get();
    assert.ok(!JSON.stringify(d1Row).includes(rawKey));

    // 2. Replace with invalid key -> HTTP 422, existing working key preserved!
    globalThis.fetch = async () => new Response("Unauthorized", { status: 401 });
    const badRepl = await callApi(env, "PUT", "/api/integrations/anthropic", {
      cookie,
      headers: { "X-Step-Up-Token": stepToken },
      body: { api_key: "sk-ant-bad-replacement-0000" },
    });
    assert.equal(badRepl.status, 422);
    assert.equal(badRepl.json.validation_failed, true);

    const list = await callApi(env, "GET", "/api/integrations", { cookie });
    const ant = list.json.integrations.find((x) => x.id === "anthropic");
    assert.equal(ant.masked_key, "sk-ant••••9876");
    assert.ok(!list.text.includes(rawKey));

    // 4. Backup export MUST exclude integrations secrets completely
    const bkp = await callApi(env, "GET", "/api/backup/export", { cookie });
    assert.equal(bkp.json.data.integrations, undefined);
    assert.ok(!bkp.text.includes(rawKey));

    // 5. Claude AI Marathi analysis works dynamically using decrypted vault key
    globalThis.fetch = async () => new Response(JSON.stringify({ stop_reason: "end_turn", content: [{ type: "text", text: "• या महिन्यात इंधन खर्च नियंत्रणात आहे." }] }), { status: 200 });
    const an = await callApi(env, "POST", "/api/ai/analyze", { cookie, body: { topic: "expenses", lang: "mr" } });
    assert.equal(an.status, 200);
    assert.equal(an.json.lang, "mr");
    assert.ok(an.json.analysis.includes("इंधन खर्च"));

    // 6. Toggle off disables AI; remove deletes key
    const tog = await callApi(env, "POST", "/api/integrations/anthropic/toggle", {
      cookie,
      headers: { "X-Step-Up-Token": stepToken },
      body: { enabled: false },
    });
    assert.equal(tog.json.enabled, false);
    const del = await callApi(env, "DELETE", "/api/integrations/anthropic", {
      cookie,
      headers: { "X-Step-Up-Token": stepToken },
    });
    assert.equal(del.status, 200);
  } finally {
    globalThis.fetch = origFetch;
  }
});

test("API integrations test failures, Google Places/Geocoding keys, AI English analysis, and monthly quota enforcement", async () => {
  const { db, env } = await setupEnv();
  env.CREDENTIALS_MASTER_KEY = "another-secret-master-key-for-tests-32bytes!!";
  const cookie = await authCookie(env);
  const vOk = await callApi(env, "POST", "/api/auth/verify-pin", { cookie, body: { pin: "1234" } });
  const stepToken = vOk.json.step_up_token;

  const origFetch = globalThis.fetch;
  try {
    // 1. Add Google Places & Geocoding keys cleanly
    globalThis.fetch = async (url) => {
      if (String(url).includes("places.googleapis.com")) {
        return new Response(JSON.stringify({ places: [{ displayName: { text: "HP Pump" } }] }), { status: 200 });
      }
      if (String(url).includes("geocode/json")) {
        return new Response(JSON.stringify({ status: "OK", results: [] }), { status: 200 });
      }
      return new Response(JSON.stringify({ stop_reason: "end_turn", content: [{ type: "text", text: "• Spend is steady." }] }), { status: 200 });
    };

    const pAdd = await callApi(env, "PUT", "/api/integrations/google_places", {
      cookie,
      headers: { "X-Step-Up-Token": stepToken },
      body: { api_key: "AIzaSyPlacesTestKey1234567890" },
    });
    assert.equal(pAdd.status, 200);
    assert.equal(pAdd.json.status, "connected");

    const gAdd = await callApi(env, "PUT", "/api/integrations/google_geocoding", {
      cookie,
      headers: { "X-Step-Up-Token": stepToken },
      body: { api_key: "AIzaSyGeocodingTestKey1234567890" },
    });
    assert.equal(gAdd.status, 200);
    assert.equal(gAdd.json.status, "connected");

    // 2. Test connection failure updates status to error without leaking secret
    globalThis.fetch = async () => { throw new Error("Network unreachable"); };
    const pTestFail = await callApi(env, "POST", "/api/integrations/google_places/test", { cookie });
    assert.equal(pTestFail.status, 422);
    assert.equal(pTestFail.json.status, "error");
    assert.ok(!pTestFail.text.includes("AIzaSyPlacesTestKey1234567890"));

    // 3. Add Anthropic key with monthly_limit = 1, test English analysis succeeds once then hits 429
    globalThis.fetch = async () => new Response(JSON.stringify({ stop_reason: "end_turn", content: [{ type: "text", text: "• Fuel spend is on track." }] }), { status: 200 });
    const aAdd = await callApi(env, "PUT", "/api/integrations/anthropic", {
      cookie,
      headers: { "X-Step-Up-Token": stepToken },
      body: { api_key: "sk-ant-api03-QUOTATESTKEY123456", monthly_limit: 10 },
    });
    assert.equal(aAdd.status, 200);
    // Simulate monthly limit reached after 10 calls
    db.prepare("UPDATE integrations SET used_this_month = 10, monthly_limit = 10 WHERE id = 'anthropic'").run();
    const blocked = await callApi(env, "POST", "/api/ai/analyze", { cookie, body: { topic: "mileage", lang: "en" } });
    assert.equal(blocked.status, 429);

    // Raise limit via /api/ai/settings and verify English analysis works
    const setRes = await callApi(env, "PUT", "/api/ai/settings", {
      cookie,
      body: { monthly_limit: 20, model_id: "claude-sonnet-5-6", enabled: true },
    });
    assert.equal(setRes.status, 200);
    const okEn = await callApi(env, "POST", "/api/ai/analyze", { cookie, body: { topic: "profitability", lang: "en" } });
    assert.equal(okEn.status, 200);
    assert.equal(okEn.json.lang, "en");
    assert.ok(okEn.json.analysis.includes("Fuel spend"));

    // 4. Disabling AI blocks /api/ai/analyze with 503
    await callApi(env, "PUT", "/api/ai/settings", { cookie, body: { enabled: false } });
    const disRes = await callApi(env, "POST", "/api/ai/analyze", { cookie, body: { topic: "maintenance", lang: "mr" } });
    assert.equal(disRes.status, 503);
  } finally {
    globalThis.fetch = origFetch;
  }
});


async function bikeWith(env, cookie, extra = {}) {
  const r = await callApi(env, "POST", "/api/bikes", {
    cookie,
    body: { name: "Test Bike", distance_mode: "both", initial_odo_km: 0, tank_capacity_l: 13, expected_mileage_kmpl: 50, ...extra },
  });
  assert.equal(r.status, 201, r.text);
  return r.json.id;
}

async function trip(env, cookie, bikeId, start, km, extra = {}) {
  const s = await callApi(env, "POST", "/api/rides/start", {
    cookie, body: { bike_id: bikeId, distance_mode: "both", at: start },
  });
  assert.equal(s.status, 201, s.text);
  const c = await callApi(env, "POST", `/api/rides/${s.json.ride.id}/close`, {
    cookie, body: { gps_distance_m: km * 1000, distance_source: "gps", at: start.replace("T0", "T1"), ...extra },
  });
  assert.equal(c.status, 200, c.text);
  return c.json;
}

test("trips are numbered per day, use the petrol rate of that time, and move the running odometer", async () => {
  const { env } = await setupEnv();
  const cookie = await authCookie(env);
  const bikeId = await bikeWith(env, cookie);
  const fill = (filled_at, rate, extra = {}) => callApi(env, "POST", "/api/fuel", {
    cookie, body: { bike_id: bikeId, qty_l: 5, rate, filled_at, ...extra },
  });
  assert.equal((await fill("2027-01-01T01:00:00.000Z", 100)).status, 201);

  const t1 = await trip(env, cookie, bikeId, "2027-01-02T03:00:00.000Z", 50, { start_place: "Baner", place: "Wakad", ride_purpose: "rapido", track_polyline: "_p~iF~ps|U_ulLnnqC" });
  assert.equal(t1.ride.trip_no, 1);
  assert.equal(t1.ride.ride_purpose, "rapido");
  assert.equal(t1.ride.start_place, "Baner");
  assert.equal(t1.ride.track_polyline, "_p~iF~ps|U_ulLnnqC");
  assert.equal(t1.ride.est_fuel_cost_paise, 10000); // 1 L at Rs 100
  const t2 = await trip(env, cookie, bikeId, "2027-01-02T05:00:00.000Z", 25);
  assert.equal(t2.ride.trip_no, 2);
  const t3 = await trip(env, cookie, bikeId, "2027-01-05T03:00:00.000Z", 50);
  assert.equal(t3.ride.trip_no, 1);

  // A fill entered late changes only the trips after it.
  assert.equal((await fill("2027-01-04T01:00:00.000Z", 110)).status, 201);
  const cost = async (id) => (await callApi(env, "GET", `/api/rides/${id}`, { cookie })).json.ride.est_fuel_cost_paise;
  assert.equal(await cost(t1.ride.id), 10000);
  assert.equal(await cost(t3.ride.id), 11000);

  const h = await callApi(env, "GET", `/api/history?bike_id=${bikeId}&month=2027-01`, { cookie });
  const day = h.json.groups.find((g) => g.date === "2027-01-02");
  assert.deepEqual(day.items.map((r) => r.trip_no), [2, 1]);
  assert.equal(day.items[0].track_polyline, undefined);
  const months = await callApi(env, "GET", `/api/trips/months?bike_id=${bikeId}`, { cookie });
  assert.deepEqual({ ...months.json.months[0] }, { month: "2027-01", trips: 3, days: 2, distance_m: 125000, fuel_cost_paise: 26000 });

  const d = await callApi(env, "GET", `/api/dashboard?bike_id=${bikeId}`, { cookie });
  assert.equal(d.json.lifetime.distance_m, 125000);

  const del = await callApi(env, "DELETE", `/api/rides/${t1.ride.id}`, { cookie });
  assert.equal(del.status, 200);
  assert.equal((await callApi(env, "GET", `/api/rides/${t1.ride.id}`, { cookie })).status, 404);
});

test("range falls as trips are tracked, without any meter reading", async () => {
  const { env } = await setupEnv();
  const cookie = await authCookie(env);
  const bikeId = await bikeWith(env, cookie);
  const later = (ms) => new Date(Date.now() + ms).toISOString();
  await callApi(env, "POST", "/api/fuel", { cookie, body: { bike_id: bikeId, qty_l: 10, rate: 100, is_full_tank: true, filled_at: later(1000) } });
  const fuel = async () => (await callApi(env, "GET", `/api/dashboard?bike_id=${bikeId}`, { cookie })).json;
  assert.equal((await fuel()).fuel_analytics.estimated_fuel_ml, 13000);
  const s = await callApi(env, "POST", "/api/rides/start", { cookie, body: { bike_id: bikeId, distance_mode: "gps_only", at: later(2000) } });
  await callApi(env, "POST", `/api/rides/${s.json.ride.id}/close`, { cookie, body: { gps_distance_m: 100000, distance_source: "gps", at: later(3000) } });
  const after = await fuel();
  assert.equal(after.current_odo_m, 100000);
  assert.equal(after.fuel_analytics.estimated_fuel_ml, 11000);
});

test("transactions list money in and out with photos, items and lifetime totals", async () => {
  const { env } = await setupEnv();
  const cookie = await authCookie(env);
  const bikeId = await bikeWith(env, cookie);
  const post = async (p, body) => {
    const r = await callApi(env, "POST", p, { cookie, body: { bike_id: bikeId, ...body } });
    assert.equal(r.status, 201, r.text);
    return r.json.id;
  };
  const fuelId = await post("/api/fuel", { qty_l: 2, rate: 105.5, odo_km: 10, filled_at: "2027-02-01T04:00:00.000Z", receipt_photo_key: "receipt/a.jpg" });
  const billId = await post("/api/maintenance", {
    business_date: "2027-02-02", vendor_name: "Garage", labour: 100, bill_photo_key: "bill/b.jpg",
    items: [{ item_name: "Engine oil", qty: 1, unit_rate: 420 }, { item_name: "Oil filter", qty: 2, unit_rate: 90 }],
  });
  await post("/api/expenses", { category: "Washing", amount: 80, business_date: "2027-02-03" });
  const inc = { source: "Rapido", amount: "1,250.50", business_date: "2027-02-03", client_id: "inc-1" };
  const incId = await post("/api/income", inc);
  const again = await callApi(env, "POST", "/api/income", { cookie, body: { bike_id: bikeId, ...inc } });
  assert.equal(again.json.id, incId);
  assert.equal((await callApi(env, "POST", "/api/income", { cookie, body: { bike_id: bikeId, source: "", amount: 5 } })).status, 400);

  const t = (await callApi(env, "GET", `/api/transactions?bike_id=${bikeId}&month=2027-02`, { cookie })).json;
  assert.equal(t.entries.length, 4);
  assert.deepEqual(t.totals, { fuel_paise: 21100, maint_paise: 70000, other_paise: 8000, income_paise: 125050, spent_paise: 99100 });
  const bill = t.entries.find((e) => e.kind === "maintenance");
  assert.deepEqual(bill.items.map((i) => [i.name, i.qty, i.total_paise]), [["Engine oil", 1, 42000], ["Oil filter", 2, 18000]]);
  assert.deepEqual(bill.photos, ["bill/b.jpg"]);
  assert.deepEqual((await callApi(env, "GET", `/api/transactions?bike_id=${bikeId}&month=2027-03`, { cookie })).json.entries, []);

  const items = (await callApi(env, "GET", "/api/items", { cookie })).json.items.map((i) => i.name).sort();
  assert.deepEqual(items, ["Engine oil", "Oil filter"]);

  const life = (await callApi(env, "GET", `/api/dashboard?bike_id=${bikeId}`, { cookie })).json.lifetime;
  assert.equal(life.spent_paise, 99100);
  assert.equal(life.income_paise, 125050);
  assert.equal(life.since, "2027-02-01");

  // Deleting a fill also removes its odometer reading.
  for (const p of [`/api/fuel/${fuelId}`, `/api/maintenance/${billId}`, `/api/income/${incId}`]) {
    assert.equal((await callApi(env, "DELETE", p, { cookie })).status, 200);
  }
  const d = (await callApi(env, "GET", `/api/dashboard?bike_id=${bikeId}`, { cookie })).json;
  assert.equal(d.lifetime.spent_paise, 8000);
  assert.equal(d.latest_odo_m, 0);
});

test("one Google key is tested on every service and kept where it works", async () => {
  const { db, env } = await setupEnv();
  env.CREDENTIALS_MASTER_KEY = "0123456789abcdef0123456789abcdef";
  const cookie = await authCookie(env);
  const step = (await callApi(env, "POST", "/api/auth/verify-pin", { cookie, body: { pin: "1234" } })).json.step_up_token;
  const headers = { "X-Step-Up-Token": step };
  const body = { api_key: "AIzaSyOneKeyForEverything1234567" };
  const orig = globalThis.fetch;
  try {
    globalThis.fetch = async (u) => String(u).includes("places.") ? new Response("{}", { status: 403 }) : new Response(JSON.stringify({ status: "OK" }), { status: 200 });
    assert.equal((await callApi(env, "PUT", "/api/integrations/google", { cookie, body })).status, 403);
    const r = await callApi(env, "PUT", "/api/integrations/google", { cookie, headers, body });
    assert.equal(r.status, 200, r.text);
    assert.deepEqual(r.json.services.map((s) => [s.id, s.ok]), [["google_routes", true], ["google_places", false], ["google_geocoding", true]]);
    assert.ok(!JSON.stringify(db.prepare("SELECT * FROM integrations").all()).includes(body.api_key));
    globalThis.fetch = async () => new Response("{}", { status: 403 });
    const bad = await callApi(env, "PUT", "/api/integrations/google", { cookie, headers, body: { api_key: "AIzaSyAnotherKeyThatIsWrong12345" } });
    assert.equal(bad.status, 422);
    const list = (await callApi(env, "GET", "/api/integrations", { cookie })).json.integrations;
    assert.equal(list.find((i) => i.id === "google_routes").status, "connected");
  } finally {
    globalThis.fetch = orig;
  }
});

test("photo reading asks for schema output and explains a failure", async () => {
  const { env } = await setupEnv();
  const cookie = await authCookie(env);
  await saveClaudeKey(env, cookie);
  const orig = globalThis.fetch;
  let sent;
  const ocr = () => callApi(env, "POST", "/api/ai/ocr", { cookie, body: { task: "any_bill", mime_type: "image/jpeg", data_base64: "AAAA" } });
  const reply = (status, body) => { globalThis.fetch = async (_u, init) => { sent = JSON.parse(init.body); return new Response(JSON.stringify(body), { status }); }; };
  try {
    const bill = { kind: "maintenance", vendor_name: "Garage", date: null, bill_number: null, qty_l: null, rate: null, amount: 500, labour: 80, discount: null, items: [{ item_name: "Brake shoe", qty: 1, unit_rate: 420 }] };
    reply(200, { stop_reason: "end_turn", content: [{ type: "thinking", thinking: "" }, { type: "text", text: JSON.stringify(bill) }] });
    const ok = await ocr();
    assert.equal(ok.status, 200, ok.text);
    assert.deepEqual(ok.json.data, bill);
    assert.equal(sent.output_config.format.type, "json_schema");
    assert.equal(sent.output_config.format.schema.additionalProperties, false);
    reply(200, { stop_reason: "max_tokens", content: [{ type: "text", text: "{}" }] });
    assert.equal((await ocr()).status, 422);
    reply(400, { error: { message: "Your credit balance is too low" } });
    const low = await ocr();
    assert.equal(low.status, 502);
    assert.match(low.json.error, /credit balance/);
  } finally {
    globalThis.fetch = orig;
  }
});

test("profile saves, and search finds records from one letter", async () => {
  const { env } = await setupEnv();
  const cookie = await authCookie(env);
  const bikeId = await bikeWith(env, cookie);
  await callApi(env, "PUT", "/api/profile", { cookie, body: { first_name: " Asha ", city: "Pune", email: "x@y.z", legacy: 1 } });
  await callApi(env, "PUT", "/api/profile", { cookie, body: { phone: "9000000000" } });
  const prof = (await callApi(env, "GET", "/api/profile", { cookie })).json.profile;
  assert.deepEqual([prof.first_name, prof.city, prof.phone, prof.email], ["Asha", "Pune", "9000000000", "owner@example.com"]);
  assert.equal(prof.completion, 33); // email and 3 of 11 other items
  assert.equal((await callApi(env, "PUT", "/api/profile", { cookie, body: { birth_date: "3000-01-01" } })).status, 400);
  await trip(env, cookie, bikeId, "2027-01-02T03:00:00.000Z", 5, { start_place: "Baner", place: "Wakad" });
  await callApi(env, "POST", "/api/maintenance", { cookie, body: { bike_id: bikeId, vendor_name: "City Garage", items: [{ item_name: "Brake shoe", qty: 1, unit_rate: 300 }] } });
  await callApi(env, "POST", "/api/income", { cookie, body: { bike_id: bikeId, source: "Rapido", amount: 50 } });
  const search = async (q) => (await callApi(env, "GET", `/api/search?bike_id=${bikeId}&q=${encodeURIComponent(q)}`, { cookie })).json.results;
  assert.deepEqual((await search("b")).map((r) => r.kind).sort(), ["maintenance", "ride"]);
  assert.deepEqual((await search("rapido")).map((r) => r.title), ["Rapido"]);
  assert.equal((await search("wak"))[0].trip_no, 1);
  assert.deepEqual(await search("%"), []);
});

async function stepUpToken(env, cookie) {
  const r = await callApi(env, "POST", "/api/auth/verify-pin", { cookie, body: { pin: "1234" } });
  return r.json.step_up_token;
}

async function saveGoogleKey(env, cookie) {
  const orig = globalThis.fetch;
  globalThis.fetch = async () => new Response(JSON.stringify({ status: "OK" }), { status: 200 });
  try {
    const r = await callApi(env, "PUT", "/api/integrations/google", {
      cookie, headers: { "X-Step-Up-Token": await stepUpToken(env, cookie) }, body: { api_key: "AIzaSyRoutesTestKey1234567890" },
    });
    assert.equal(r.status, 200, r.text);
  } finally {
    globalThis.fetch = orig;
  }
}

async function saveClaudeKey(env, cookie) {
  const orig = globalThis.fetch;
  globalThis.fetch = async () => new Response(JSON.stringify({ stop_reason: "end_turn", content: [] }), { status: 200 });
  try {
    const r = await callApi(env, "PUT", "/api/integrations/anthropic", {
      cookie, headers: { "X-Step-Up-Token": await stepUpToken(env, cookie) }, body: { api_key: "sk-ant-test-key-0000" },
    });
    assert.equal(r.status, 200, r.text);
  } finally {
    globalThis.fetch = orig;
  }
}

test("two people never see each other's data, files, keys or codes", async () => {
  const ctx = await setupEnv();
  const { env, accounts, dbOf } = ctx;
  const a = await newPerson(ctx, "a@example.com", "Asha");
  const b = await newPerson(ctx, "b@example.com", "Bala");
  const bikeA = await bikeWith(env, a.cookie, { name: "Asha's bike" });
  const t = await trip(env, a.cookie, bikeA, "2027-01-02T03:00:00.000Z", 5, { start_place: "Baner" });
  const up = await callApi(env, "POST", "/api/media/upload", { cookie: a.cookie, body: { data_base64: "aGVsbG8=", mime_type: "image/png", category: "bill" } });
  assert.equal((await callApi(env, "GET", `/api/media/${encodeURIComponent(up.json.key)}`, { cookie: a.cookie })).status, 200);

  const asB = (method, p, body, headers) => callApi(env, method, p, { cookie: b.cookie, body, headers });
  assert.deepEqual((await asB("GET", "/api/dashboard")).json.bikes, []);
  assert.equal((await asB("GET", `/api/rides/${t.ride.id}`)).status, 404);
  assert.equal((await asB("GET", `/api/dashboard?bike_id=${bikeA}`)).json.selected_bike, null);
  assert.deepEqual((await asB("GET", `/api/search?bike_id=${bikeA}&q=b`)).json.results, []);
  assert.equal((await asB("GET", `/api/media/${encodeURIComponent(up.json.key)}`)).status, 404);
  assert.equal((await asB("GET", `/api/media/${encodeURIComponent(`u/${a.id}/${up.json.key}`)}`)).status, 404);
  assert.equal((await asB("POST", "/api/income", { bike_id: bikeA, source: "x", amount: 1 })).status, 404);
  assert.equal((await asB("GET", "/api/backup/export")).json.counts.bikes, 0);
  await asB("DELETE", `/api/rides/${t.ride.id}`);
  assert.equal((await callApi(env, "GET", `/api/rides/${t.ride.id}`, { cookie: a.cookie })).status, 200);

  // Headers that only the worker may set are ignored from outside.
  const forged = { "X-Internal-User": a.id, "X-Internal-Legacy": "1", "X-Internal-Step-Up": "1" };
  assert.deepEqual((await asB("GET", "/api/dashboard", undefined, forged)).json.bikes, []);
  assert.equal((await asB("PUT", "/api/integrations/google", { api_key: "AIzaSyOneKeyForEverything1234567" }, forged)).status, 403);

  // A confirmation given to one person does not work for the other.
  await callApi(env, "POST", "/api/auth/step-up/code", { cookie: a.cookie, body: {} });
  const code = ctx.mails.at(-1).subject.slice(0, 6);
  assert.equal((await asB("POST", "/api/auth/step-up/verify", { code })).status, 401);
  const tok = (await callApi(env, "POST", "/api/auth/step-up/verify", { cookie: a.cookie, body: { code } })).json.step_up_token;
  assert.ok(tok);
  assert.equal((await asB("DELETE", "/api/integrations/anthropic", undefined, { "X-Step-Up-Token": tok })).status, 403);

  assert.equal(accounts.prepare("SELECT COUNT(*) AS n FROM bikes").get().n, 0);
  assert.equal(dbOf(a.id).prepare("SELECT COUNT(*) AS n FROM bikes").get().n, 1);
  assert.equal(dbOf(b.id).prepare("SELECT COUNT(*) AS n FROM bikes").get().n, 0);
});

test("email codes: single use, limited tries, and the old PIN ends once email has worked", async () => {
  const { env, accounts, mails } = await setupEnv();
  const oldCookie = await authCookie(env);
  const post = (p, body, ip = "1.1.1.1", cookie) => callApi(env, "POST", p, { body, cookie, headers: { "CF-Connecting-IP": ip } });
  const code = () => mails.at(-1).subject.slice(0, 6);
  const wrong = () => (code() === "000000" ? "111111" : "000000");
  assert.equal((await post("/api/auth/code", { email: "not an email" })).status, 400);
  assert.equal((await post("/api/auth/code", { email: " Owner@Example.com " })).status, 200);
  assert.equal(mails[0].to, "owner@example.com");
  assert.ok(!JSON.stringify(accounts.prepare("SELECT * FROM login_codes").all()).includes(code()));
  assert.equal((await post("/api/auth/login", { pin: "1234" })).status, 200);
  assert.equal((await post("/api/auth/code/verify", { email: "owner@example.com", code: wrong() })).status, 401);
  assert.equal((await post("/api/auth/code/verify", { email: "else@example.com", code: code() })).status, 401);
  const ok = await post("/api/auth/code/verify", { email: "owner@example.com", code: code() });
  assert.equal(ok.json.user.id, "usr_owner");
  assert.equal((await post("/api/auth/code/verify", { email: "owner@example.com", code: code() })).status, 401);
  assert.equal((await post("/api/auth/login", { pin: "1234" })).status, 403);
  // A phone that is already signed in stays signed in.
  assert.equal((await callApi(env, "GET", "/api/dashboard", { cookie: oldCookie })).status, 200);

  await post("/api/auth/code", { email: "owner@example.com" }, "2.2.2.2");
  for (let i = 0; i < 5; i++) await post("/api/auth/code/verify", { email: "owner@example.com", code: wrong() }, "2.2.2.2");
  assert.equal((await post("/api/auth/code/verify", { email: "owner@example.com", code: code() }, "3.3.3.3")).status, 401);
  for (let i = 0; i < 9; i++) await post("/api/auth/code/verify", { email: "x@example.com", code: "123456" }, "4.4.4.4");
  assert.equal((await post("/api/auth/code/verify", { email: "x@example.com", code: "123456" }, "4.4.4.4")).status, 429);

  // Signing out everywhere ends other sessions.
  const session = ok.setCookie.split(";")[0];
  await post("/api/auth/sign-out-everywhere", {}, "5.5.5.5", session);
  assert.equal((await callApi(env, "GET", "/api/dashboard", { cookie: session })).status, 401);

  env.EMAIL.send = async () => { throw Object.assign(new Error("no"), { code: "E_RECIPIENT_PLAN_RESTRICTED" }); };
  assert.equal((await post("/api/auth/code", { email: "new@example.com" }, "6.6.6.6")).json.mail_restricted, true);
});

test("sign-up needs every field and a token that was really issued", async () => {
  const ctx = await setupEnv();
  const { env, mails } = ctx;
  await callApi(env, "POST", "/api/auth/code", { body: { email: "n@example.com" } });
  const v = await callApi(env, "POST", "/api/auth/code/verify", { body: { email: "n@example.com", code: mails.at(-1).subject.slice(0, 6) } });
  const full = { signup_token: v.json.signup_token, first_name: "N", surname: "S", birth_date: "2000-01-01", country: "India", phone: "9000000000" };
  const signup = (over) => callApi(env, "POST", "/api/auth/signup", { body: { ...full, ...over } });
  for (const f of ["first_name", "surname", "birth_date", "country", "phone"]) assert.equal((await signup({ [f]: "" })).status, 400, f);
  assert.equal((await signup({ signup_token: full.signup_token.slice(0, -2) + "xx" })).status, 401);
  assert.equal((await callApi(env, "GET", "/api/profile")).status, 401);
  const ok = await signup({});
  assert.equal(ok.json.user.email, "n@example.com");
  // Sending the form twice gives the same account.
  assert.equal((await signup({})).json.user.id, ok.json.user.id);
});

test("Google sign-in accepts only a token signed by Google for this app", async () => {
  const { env, accounts } = await setupEnv();
  env.GOOGLE_CLIENT_ID = "app.apps.googleusercontent.com";
  const alg = { name: "RSASSA-PKCS1-v1_5", modulusLength: 2048, publicExponent: new Uint8Array([1, 0, 1]), hash: "SHA-256" };
  const google = await crypto.subtle.generateKey(alg, true, ["sign", "verify"]);
  const other = await crypto.subtle.generateKey(alg, true, ["sign", "verify"]);
  const enc = (o) => Buffer.from(typeof o === "string" ? o : JSON.stringify(o)).toString("base64url");
  const claims = { iss: "https://accounts.google.com", aud: env.GOOGLE_CLIENT_ID, sub: "g1", email: "g@example.com", email_verified: true, given_name: "Gita", exp: Math.floor(Date.now() / 1000) + 600 };
  const token = async (c = {}, key = google) => {
    const data = `${enc({ alg: "RS256", kid: "k1" })}.${enc({ ...claims, ...c })}`;
    return `${data}.${Buffer.from(await crypto.subtle.sign("RSASSA-PKCS1-v1_5", key.privateKey, Buffer.from(data))).toString("base64url")}`;
  };
  const orig = globalThis.fetch;
  const jwk = { ...(await crypto.subtle.exportKey("jwk", google.publicKey)), kid: "k1" };
  globalThis.fetch = async () => new Response(JSON.stringify({ keys: [jwk] }));
  try {
    const go = async (t) => callApi(env, "POST", "/api/auth/google", { body: { id_token: await t } });
    const ok = await go(token());
    assert.equal(ok.json.new_user, true, ok.text);
    assert.equal(ok.json.first_name, "Gita");
    for (const bad of [token({ aud: "someone-else" }), token({ exp: 1 }), token({ email_verified: false }), token({ iss: "evil" }), token({}, other), Promise.resolve("a.b.c")]) {
      assert.equal((await go(bad)).status, 401);
    }
    const owner = await go(token({ sub: "g2", email: "owner@example.com" }));
    assert.equal(owner.json.user.id, "usr_owner");
    assert.equal(accounts.prepare("SELECT google_sub FROM users WHERE legacy = 1").get().google_sub, "g2");
    // The same Google account confirms a change of keys; another one does not.
    const cookie = owner.setCookie.split(";")[0];
    const confirm = async (t) => callApi(env, "POST", "/api/auth/step-up/verify", { cookie, body: { id_token: await t } });
    assert.equal((await confirm(token({ sub: "g9", email: "x@example.com" }))).status, 401);
    assert.equal((await confirm("nonsense")).status, 401);
    assert.ok((await confirm(token({ sub: "g2", email: "owner@example.com" }))).json.step_up_token);
  } finally {
    globalThis.fetch = orig;
  }
});

test("a person's database matches schema.sql and the migrated tables", async () => {
  assert.equal(fs.readFileSync(path.join(APP_DIR, "user_schema.js"), "utf8"), render(fs.readFileSync(path.join(APP_DIR, "schema.sql"), "utf8")));
  const { accounts, db } = await setupEnv();
  const cols = (d, t) => d.prepare(`PRAGMA table_info(${t})`).all().map((c) => c.name).sort();
  for (const { name } of db.prepare("SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%'").all()) {
    assert.deepEqual(cols(accounts, name), cols(db, name), name);
  }
});

test("the email button opens the app with the code, and only the app reads it", async () => {
  const { env, mails } = await setupEnv();
  await callApi(env, "POST", "/api/auth/code", { body: { email: "o+1@example.com" } });
  const code = mails[0].subject.slice(0, 6);
  const link = new URL(mails[0].html.match(/href="([^"]+)"/)[1]);
  assert.equal(link.pathname, "/open");
  assert.equal(link.search, "");
  const f = new URLSearchParams(link.hash.slice(1));
  assert.deepEqual([f.get("code"), f.get("for"), f.get("email")], [code, "login", "o+1@example.com"]);
  // A mail scanner that opens the link does not use the code up.
  const page = await callApi(env, "GET", "/open");
  assert.equal(page.status, 200);
  const v = await callApi(env, "POST", "/api/auth/code/verify", { body: { email: "o+1@example.com", code } });
  assert.equal(v.json.new_user, true);
  const links = await callApi(env, "GET", "/.well-known/assetlinks.json");
  assert.equal(links.json[0].target.package_name, "com.mybike.my_bike");
});

test("trips keep their speeds, and usual places are learned by weekday and hour", async () => {
  const { env } = await setupEnv();
  const cookie = await authCookie(env);
  const post = (p, body) => callApi(env, "POST", p, { cookie, body });
  const bikeId = (await post("/api/bikes", { name: "B", distance_mode: "gps_only" })).json.id;
  const home = { lat: 18.5, lng: 73.8 }, work = { lat: 18.59, lng: 73.74 }, gym = { lat: 18.51, lng: 73.85 };
  const day = (n, h, m) => new Date(Date.UTC(2026, 11, n, h, m) - 5.5 * 36e5).toISOString();
  const trip = async (n, h, m, from, to, place, min, idle) => {
    const id = (await post("/api/rides/start", { bike_id: bikeId, distance_mode: "gps_only", at: day(n, h, m) })).json.ride.id;
    const r = await post(`/api/rides/${id}/close`, {
      gps_distance_m: 14000, distance_source: "gps", elapsed_sec: min * 60, moving_sec: (min - idle) * 60, idle_sec: idle * 60, at: day(n, h, m + min),
      start_lat: from.lat, start_lng: from.lng, end_lat: to.lat, end_lng: to.lng, place, stats: { max_kmh: 61.26, slow_kmh: 9, stops: 4, profile: [20, 40, 999, "x"] },
    });
    assert.equal(r.status, 200, r.text);
    return r.json.ride;
  };
  // Work on weekday mornings, the gym on evenings.
  for (const n of [1, 2, 3, 4]) {
    await trip(n, 9, 5 + n, home, work, "Hinjawadi", 32, 4);
    await trip(n, 19, 0, home, gym, "Swargate", 15, 1);
  }
  const last = await trip(8, 9, 10, home, work, "Hinjawadi", 47, 16);
  assert.deepEqual(last.stats, { max_kmh: 61.3, slow_kmh: 9, stops: 4, profile: [20, 40, 200, 0] });
  assert.deepEqual([last.usual.trips, last.usual.elapsed_sec, last.usual.idle_sec], [4, 1920, 240]);
  const detail = (await callApi(env, "GET", `/api/rides/${last.id}`, { cookie })).json.ride;
  assert.equal(detail.usual.trips, 4);
  assert.equal(detail.stats.max_kmh, 61.3);

  const habits = async (at, at2 = home) => (await callApi(env, "GET", `/api/habits?lat=${at2.lat}&lng=${at2.lng}&at=${encodeURIComponent(at)}`, { cookie })).json.places;
  const real = Date.now;
  Date.now = () => Date.parse(day(9, 9, 0));
  try {
    const morning = await habits(day(9, 9, 0));
    assert.deepEqual([morning[0].label, morning[0].usual_now, morning[0].usual_sec], ["Hinjawadi", true, 1920]);
    assert.equal((await habits(day(9, 19, 10)))[0].label, "Swargate");
    // Already at work: it is not offered as a destination.
    assert.ok(!(await habits(day(9, 9, 0), work)).some((p) => p.label === "Hinjawadi"));
    await post("/api/places", { label: "Work", kind: "work", lat: 1, lng: 1 });
    await post("/api/places", { label: "Work", kind: "work", ...work });
    assert.equal((await callApi(env, "GET", "/api/places", { cookie })).json.places.length, 1);
    assert.equal((await habits(day(9, 9, 0)))[0].kind, "work");
  } finally {
    Date.now = real;
  }
});

test("ways are still found when Google gives no token for its guidance", async () => {
  const { env } = await setupEnv();
  const cookie = await authCookie(env);
  await saveGoogleKey(env, cookie);
  const orig = globalThis.fetch;
  const way = (extra) => new Response(JSON.stringify({ routes: [{ distanceMeters: 9500, duration: "1680s", staticDuration: "1500s", polyline: { encodedPolyline: "aaaa_short_route_polyline_123456" }, ...extra }] }));
  const ask = async () => (await callApi(env, "POST", "/api/routes/compute", { cookie, body: { origin: { lat: 19, lng: 72.8 }, destination: { lat: 19.1, lng: 72.9 } } })).json.routes;
  try {
    globalThis.fetch = async () => way({ routeToken: "tok" });
    assert.equal((await ask())[0].route_token, "tok");
    globalThis.fetch = async (_url, init) => (init.headers["X-Goog-FieldMask"].includes("routeToken") ? new Response("no", { status: 400 }) : way());
    const plain = await ask();
    assert.deepEqual([plain.length, plain[0].distance_m, plain[0].route_token], [1, 9500, null]);
  } finally {
    globalThis.fetch = orig;
  }
});

test("an answer is made once, reused until something changes, and each change is numbered", async () => {
  const ctx = await setupEnv();
  const { env } = ctx;
  const cookie = await authCookie(env);
  const raw = (method, p, { body, headers = {} } = {}) => worker.fetch(new Request(`https://bike-api.test${p}`, {
    method, headers: { Cookie: cookie, "Content-Type": "application/json", ...headers }, body: body && JSON.stringify(body),
  }), env, {});
  const add = await raw("POST", "/api/bikes", { body: { name: "First", distance_mode: "gps_only" } });
  const id = (await add.json()).id;
  assert.match(add.headers.get("X-Data-Tag"), /^\d+\.\d{4}-\d\d-\d\d\.dev$/);

  const p = `/api/dashboard?bike_id=${id}`;
  const first = await raw("GET", p);
  const tag = first.headers.get("ETag");
  assert.equal(tag, add.headers.get("X-Data-Tag"));
  const again = await raw("GET", p, { headers: { "If-None-Match": tag } });
  assert.deepEqual([again.status, await again.text()], [304, ""]);

  // A second phone gets the same answer without the database being read again.
  ctx.db.exec(`UPDATE bikes SET name = 'Behind the back' WHERE id = '${id}'`);
  assert.equal((await (await raw("GET", p)).json()).selected_bike.name, "First");
  // A change through the app is seen at once by everyone.
  const put = await raw("PUT", `/api/bikes/${id}`, { body: { name: "Second" } });
  assert.ok(parseInt(put.headers.get("X-Data-Tag")) > parseInt(tag));
  const fresh = await raw("GET", p, { headers: { "If-None-Match": tag } });
  assert.equal(fresh.status, 200);
  assert.equal((await fresh.json()).selected_bike.name, "Second");

  // A refused change is not one, and a new day makes a new answer.
  const now = fresh.headers.get("ETag");
  assert.ok((await raw("POST", "/api/rides/start", { body: {} })).status >= 400);
  assert.equal((await raw("GET", p, { headers: { "If-None-Match": now } })).status, 304);
  const real = Date.now, RealDate = Date;
  globalThis.Date = class extends RealDate { constructor(...a) { super(...(a.length ? a : [real() + 864e5])); } static now() { return real() + 864e5; } };
  try {
    assert.equal((await raw("GET", p, { headers: { "If-None-Match": now } })).status, 200);
  } finally {
    globalThis.Date = RealDate;
  }
  assert.equal((await raw("GET", "/api/live")).status, 426);
});
