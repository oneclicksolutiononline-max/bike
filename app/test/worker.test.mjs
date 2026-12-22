import test from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { DatabaseSync } from "node:sqlite";
import worker from "../worker.js";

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

async function setupEnv({ migrateFromV1 = false, routesKey = "" } = {}) {
  const db = new DatabaseSync(":memory:");
  if (migrateFromV1) {
    db.exec(fs.readFileSync(path.join(APP_DIR, "migrations/0001_baseline_v1.sql"), "utf8"));
  } else {
    db.exec(fs.readFileSync(path.join(APP_DIR, "schema.sql"), "utf8"));
  }
  const env = {
    DB: createD1Shim(db),
    MEDIA: createMediaShim(),
    SESSION_SECRET: "test-secret-key-at-least-32-chars-long-012345",
    GOOGLE_ROUTES_API_KEY: routesKey,
  };
  return { db, env };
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
  const r = await callApi(env, "POST", "/api/auth/setup", { body: { pin: "1234" } });
  assert.equal(r.status, 201);
  return r.setCookie.split(";")[0];
}

test("v1 populated database migrates cleanly to v2 preserving all data and constraints", async () => {
  const { db, env } = await setupEnv({ migrateFromV1: true });
  // Seed populated v1 rows
  db.exec(`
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
  `);

  // Apply migration 0002
  db.exec(fs.readFileSync(path.join(APP_DIR, "migrations/0002_v2_gps_earnings_sync.sql"), "utf8"));

  // Existing rows preserved verbatim
  const ride = db.prepare("SELECT * FROM rides WHERE id = 'ride_v1_closed'").get();
  assert.equal(ride.distance_m, 12000);
  assert.equal(ride.odo_distance_m, 12000);
  assert.equal(ride.distance_source, "odo");
  assert.equal(ride.start_reading_id, "rdg_1");

  const fuel = db.prepare("SELECT * FROM fuel_logs WHERE id = 'fuel_v1'").get();
  assert.equal(fuel.amount_paise, 26350);
  assert.equal(fuel.odo_m, 1000000);

  // One-open-ride unique index still enforced
  assert.throws(() => {
    db.exec(`INSERT INTO rides (id, bike_id, business_date, start_at, status, created_at, updated_at)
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
  const { env } = await setupEnv({ routesKey: "mock-key" });
  const cookie = await authCookie(env);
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
    globalThis.fetch = async () => new Response(JSON.stringify({ content: [{ type: "text", text: "OK" }] }), { status: 200 });
    const rawKey = "sk-ant-api03-TESTSECRETKEYVALUE9876";
    const addOk = await callApi(env, "PUT", "/api/integrations/anthropic", {
      cookie,
      headers: { "X-Step-Up-Token": stepToken },
      body: { api_key: rawKey, model_id: "claude-sonnet-4-20250514" },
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

    // 3. Google Maps Android SDK key marks status = pending_update
    const gmRes = await callApi(env, "PUT", "/api/integrations/google_maps_android", {
      cookie,
      headers: { "X-Step-Up-Token": stepToken },
      body: { api_key: "AIzaSyTestAndroidMapsKey1234567890" },
    });
    assert.equal(gmRes.status, 200);
    assert.equal(gmRes.json.status, "pending_update");

    // 4. Backup export MUST exclude integrations secrets completely
    const bkp = await callApi(env, "GET", "/api/backup/export", { cookie });
    assert.equal(bkp.json.data.integrations, undefined);
    assert.ok(!bkp.text.includes(rawKey));

    // 5. Claude AI Marathi analysis works dynamically using decrypted vault key
    globalThis.fetch = async () => new Response(JSON.stringify({ content: [{ type: "text", text: "• या महिन्यात इंधन खर्च नियंत्रणात आहे." }] }), { status: 200 });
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
      return new Response(JSON.stringify({ content: [{ type: "text", text: "• Spend is steady." }] }), { status: 200 });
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
    globalThis.fetch = async () => new Response(JSON.stringify({ content: [{ type: "text", text: "• Fuel spend is on track." }] }), { status: 200 });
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
      body: { monthly_limit: 20, model_id: "claude-sonnet-4-20250514", enabled: true },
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

