import test from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { execFileSync } from "node:child_process";
import { DatabaseSync } from "node:sqlite";
import worker, { UserData } from "../worker.js";
import { handleUserRequest, hashPin, mileageDrop } from "../user_api.js";
import { USER_SCHEMA } from "../user_schema.js";
import { Lru, SYNC_SCHEMA } from "../sync.js";
import { SHARE_SCHEMA } from "../shares.js";
import { render } from "../scripts/build-user-schema.mjs";
import { APP_DIR, createD1Shim, setupEnv, callApi, authCookie, newPerson } from "./support.mjs";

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
    const an = await callApi(env, "POST", "/api/ai/analyze", { cookie, body: { topic: "expenses", language: "Marathi" } });
    assert.equal(an.status, 200);
    assert.equal(an.json.lang, "Marathi");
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
    const blocked = await callApi(env, "POST", "/api/ai/analyze", { cookie, body: { topic: "mileage", language: "English" } });
    assert.equal(blocked.status, 429);

    // Raise limit via /api/ai/settings and verify English analysis works
    const setRes = await callApi(env, "PUT", "/api/ai/settings", {
      cookie,
      body: { monthly_limit: 20, model_id: "claude-sonnet-5-6", enabled: true },
    });
    assert.equal(setRes.status, 200);
    const okEn = await callApi(env, "POST", "/api/ai/analyze", { cookie, body: { topic: "profitability", language: "English" } });
    assert.equal(okEn.status, 200);
    assert.equal(okEn.json.lang, "English");
    assert.ok(okEn.json.analysis.includes("Fuel spend"));

    // 4. Disabling AI blocks /api/ai/analyze with 503
    await callApi(env, "PUT", "/api/ai/settings", { cookie, body: { enabled: false } });
    const disRes = await callApi(env, "POST", "/api/ai/analyze", { cookie, body: { topic: "maintenance", language: "Marathi" } });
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

test("a trip nobody started is saved from its kilometres, with its petrol and cost", async () => {
  const { env, db } = await setupEnv();
  const cookie = await authCookie(env), bikeId = await bikeWith(env, cookie);
  const home = async () => (await callApi(env, "GET", `/api/dashboard?bike_id=${bikeId}`, { cookie })).json;
  const add = (body) => callApi(env, "POST", "/api/rides/add", { cookie, body: { bike_id: bikeId, ...body } });
  const hours = (n) => new Date(Date.now() - n * 3600e3).toISOString();
  // The vehicle has been in the app for a week; what the meter said then has none of this in it.
  db.prepare("UPDATE readings SET reading_at = ?").run(hours(170));
  const fill = await callApi(env, "POST", "/api/fuel", { cookie, body: { bike_id: bikeId, qty_l: 5, rate: 100, is_full_tank: true, filled_at: hours(5) } });
  assert.equal(fill.status, 201, JSON.stringify(fill.json));
  const before = await home(), kmpl = before.fuel_analytics.active_mileage_kmpl;
  assert.ok(kmpl > 0);
  for (const wrong of [{ distance_km: 0 }, { distance_km: "x" }, { distance_km: 9999 }, { distance_km: 5, at: hours(-48) }]) assert.equal((await add(wrong)).status, 400);
  assert.equal((await add({ distance_km: 5, bike_id: "nope" })).status, 404);

  const body = { distance_km: 12.4, note: "  Forgot to start  ", client_id: "c0ffee00-1", at: hours(1) };
  const r = await add(body);
  assert.equal(r.status, 201);
  const ride = r.json.ride, ml = Math.round((12.4 / kmpl) * 1000);
  assert.deepEqual([ride.distance_m, ride.note, ride.status, ride.distance_source, ride.end_at], [12400, "Forgot to start", "closed", "manual_review", null]);
  assert.ok(Math.abs(ride.est_fuel_ml - ml) <= 1);
  assert.ok(Math.abs(ride.est_fuel_cost_paise - ml * 10) <= 15, `${ride.est_fuel_cost_paise}`);
  // Sent again after a lost answer it is still one trip.
  const again = await add(body);
  assert.equal(again.json.ride?.id, ride.id, again.text);
  const after = await home();
  assert.equal(after.today_trips.filter((t) => t.id === ride.id).length, 1);
  assert.ok(Math.abs(before.fuel_analytics.estimated_fuel_ml - after.fuel_analytics.estimated_fuel_ml - ml) <= 1, "the petrol goes down by it");

  // One from before the tank was filled takes nothing out of it now, and neither does taking it away.
  const old = await add({ distance_km: 40, at: hours(30) });
  assert.equal(old.status, 201);
  assert.equal((await home()).fuel_analytics.estimated_fuel_ml, after.fuel_analytics.estimated_fuel_ml);
  await callApi(env, "DELETE", `/api/rides/${old.json.ride.id}`, { cookie });
  assert.equal((await home()).fuel_analytics.estimated_fuel_ml, after.fuel_analytics.estimated_fuel_ml);
  await callApi(env, "DELETE", `/api/rides/${ride.id}`, { cookie });
  assert.equal((await home()).fuel_analytics.estimated_fuel_ml, before.fuel_analytics.estimated_fuel_ml);

  // Also while a trip is running, without ending it.
  await callApi(env, "POST", "/api/rides/start", { cookie, body: { bike_id: bikeId, distance_mode: "gps_only", client_ride_id: "l1" } });
  assert.equal((await add({ distance_km: 3 })).status, 201);
  assert.ok((await home()).open_ride);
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
  const up = await callApi(env, "POST", "/api/media/upload", { cookie: a.cookie, body: { data_base64: "iVBORw0KGgo=", mime_type: "image/png", category: "bill" } });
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

// ---------- Cache and live updates ----------
/** What the app does with an answer that only says what differs. */
function applyChange(old, c) {
  if ("v" in c) return c.v;
  if (c.l) return c.l.flatMap((op) => (Array.isArray(op) ? old.slice(op[0], op[0] + op[1]) : [op.p ? applyChange(old[op.p[0]], op.p[1]) : op.v]));
  const out = { ...old };
  for (const k of c.d || []) delete out[k];
  for (const [k, v] of Object.entries(c.o)) out[k] = applyChange(old?.[k], v);
  return out;
}

const touches = (dep, scope) => {
  const [d, s] = [dep.split("|"), scope.split("|")];
  return d.length === 3 && d.every((x, i) => x === "*" || x === s[i]);
};

/** Follows the same rules as the app: asks only for what is not known to be right. */
class Phone {
  constructor(env, cookie) {
    Object.assign(this, { env, cookie, kept: new Map(), changes: new Map(), rev: null, base: null, live: false, asked: 0, bytes: 0, kinds: { kept: 0, same: 0, part: 0, full: 0 } });
  }
  raw(method, p, { body, headers = {} } = {}) {
    return worker.fetch(new Request(`https://bike-api.test${p}`, {
      method, headers: { Cookie: this.cookie, "Content-Type": "application/json", "X-Sync": "2", ...headers }, body: body && JSON.stringify(body),
    }), this.env, {});
  }
  hear(n) {
    if (n.changed === null) {
      this.changes.clear();
      this.rev = this.base = n.rev;
      this.version = n.version;
      return;
    }
    for (const s of n.changed) this.changes.set(s, Math.max(n.rev, this.changes.get(s) || 0));
    if (n.from <= this.rev) this.rev = Math.max(this.rev, n.rev);
  }
  async check() {
    this.asked++;
    this.hear(await (await this.raw("GET", `/api/sync?since=${this.rev ?? ""}&version=${this.version ?? ""}`)).json());
  }
  isRight(k) {
    const today = new Date(Date.now() + 198e5).toISOString().slice(0, 10);
    return this.live && k.rev >= this.base && (!k.deps.includes("@day") || k.day === today)
      && ![...this.changes].some(([s, rev]) => rev > k.rev && k.deps.some((d) => touches(d, s)));
  }
  async get(p) {
    const k = this.kept.get(p);
    if (k && this.isRight(k)) { this.kinds.kept++; return k.data; }
    this.asked++;
    const r = await this.raw("GET", p, { headers: k ? { "If-None-Match": k.tag } : {} });
    const text = await r.text();
    this.bytes += text.length;
    const now = { tag: r.headers.get("ETag"), rev: Number(r.headers.get("X-Rev")), deps: (r.headers.get("X-Deps") || "").split(" "), day: r.headers.get("ETag")?.split(".")[1] };
    if (r.status === 304) { this.kinds.same++; now.data = k.data; }
    else if (r.headers.get("X-Change-Of")) {
      assert.equal(r.headers.get("X-Change-Of"), k.tag);
      this.kinds.part++;
      now.data = applyChange(k.data, JSON.parse(text));
    } else { this.kinds.full++; now.data = JSON.parse(text); }
    if (r.status < 400) this.kept.set(p, now);
    return now.data;
  }
}

/** A socket as the object sees it, that hands every message to [phone]. */
const socketOf = (phone, about = { v: 2 }) => ({
  closed: null,
  send(m) { about.v === 2 ? phone.hear(JSON.parse(m)) : phone.heard.push(m); },
  close(code) { this.closed = code; },
  deserializeAttachment: () => about,
});

const dayOf = (n) => new Date(Date.now() + 198e5 - n * 864e5).toISOString().slice(0, 10);

/** Every kind of entry, now and in earlier months, changed and deleted again. */
function randomWork(rand, send, seen) {
  const pick = (l) => l[Math.floor(rand() * l.length)];
  const made = { bikes: [], fuel: [], income: [], expenses: [], maintenance: [], documents: [], services: [], places: [], rides: [], open: {}, jobs: [], rideExp: [] };
  let n = 0;
  const at = () => { const d = pick([0, 0, 1, 5, 33, 64, 95]); return { d, date: dayOf(d), iso: new Date(Date.now() - d * 864e5 - Math.floor(rand() * 36e5)).toISOString() }; };
  const drop = (list, base) => async () => { const id = pick(made[list]); if (!id) return; made[list].splice(made[list].indexOf(id), 1); return send("DELETE", `${base}${id}`); };
  const ops = {
    bike: async () => { if (made.bikes.length > 1) return send("PUT", `/api/bikes/${pick(made.bikes)}`, { name: `Bike ${n}`, expected_mileage_kmpl: 40 + (n % 20) }); const r = await send("POST", "/api/bikes", { name: `Bike ${n}`, distance_mode: "gps_only", default_fuel_price: 105, expected_mileage_kmpl: 50 }); made.bikes.push(r.json.id); return r; },
    start: async () => { const b = pick(made.bikes); if (made.open[b]) return; const t = at(); const r = await send("POST", "/api/rides/start", { bike_id: b, distance_mode: "gps_only", start_place: "Home", start_at: t.iso, business_date: t.date, client_ride_id: `c${n}` }); if (r.status < 300) made.open[b] = r.json.ride.id; return r; },
    close: async () => { const b = pick(made.bikes); const id = made.open[b]; if (!id) return; const r = await send("POST", `/api/rides/${id}/close`, { gps_distance_m: 3000 + n, place: "Office", elapsed_sec: 900, moving_sec: 800, start_lat: 18.5, start_lng: 73.8, end_lat: 18.6, end_lng: 73.9 }); if (r.status < 300) { delete made.open[b]; made.rides.push(id); } return r; },
    dropRide: drop("rides", "/api/rides/"),
    fuel: async () => { const t = at(); const r = await send("POST", "/api/fuel", { bike_id: pick(made.bikes), qty_l: 2 + (n % 5), rate: 100 + (n % 9), is_full_tank: n % 2 === 0, business_date: t.date, filled_at: t.iso, pump_name: `Pump ${n % 4}`, client_id: `f${n}` }); if (r.status < 300) made.fuel.push(r.json.id); return r; },
    dropFuel: drop("fuel", "/api/fuel/"),
    income: async () => { const r = await send("POST", "/api/income", { bike_id: pick(made.bikes), source: pick(["Rapido", "Uber"]), amount: 100 + n, business_date: at().date }); made.income.push(r.json.id); return r; },
    dropIncome: drop("income", "/api/income/"),
    expense: async () => { const r = await send("POST", "/api/expenses", { bike_id: pick(made.bikes), category: "parking", amount: 20 + n, business_date: at().date }); made.expenses.push(r.json.id); return r; },
    dropExpense: drop("expenses", "/api/expenses/"),
    maintenance: async () => { const r = await send("POST", "/api/maintenance", { bike_id: pick(made.bikes), vendor_name: `Garage ${n % 3}`, business_date: at().date, items: [{ item_name: `Part ${n % 5}`, qty: 1, unit_rate: 50 + n }] }); if (r.status < 300) made.maintenance.push(r.json.id || r.json.bill_id); return r; },
    dropMaintenance: drop("maintenance", "/api/maintenance/"),
    document: async () => { const r = await send("POST", "/api/documents", { bike_id: pick(made.bikes), doc_type: "PUC", title: `Doc ${n}`, issue_date: at().date, expiry_date: dayOf(-(n % 40)), cost: 90 }); if (r.status < 300) made.documents.push(r.json.id); return r; },
    dropDocument: drop("documents", "/api/documents/"),
    service: async () => { const r = await send("POST", "/api/services", { bike_id: pick(made.bikes), title: `Service ${n}`, interval_km: 1000, interval_days: 60 }); if (r.status < 300) made.services.push(r.json.id); return r; },
    snooze: async () => { const id = pick(made.services); return id && send("POST", `/api/services/${id}/snooze`, { days: 3 }); },
    done: async () => { const id = pick(made.services); return id && send("POST", `/api/services/${id}/complete`, {}); },
    dropService: drop("services", "/api/services/"),
    place: async () => { const r = await send("POST", "/api/places", { label: `Place ${n}`, lat: 18 + n / 1000, lng: 73 }); if (r.status < 300) made.places.push(r.json.id || r.json.place?.id); return r; },
    dropPlace: drop("places", "/api/places/"),
    job: async () => { const id = pick(made.rides); return id && send("POST", `/api/rides/${id}/jobs`, { platform: "rapido", gross_fare: 80 + n, paid_km: 3 }); },
    rideExpense: async () => { const id = pick(made.rides); return id && send("POST", `/api/rides/${id}/expenses`, { category: "toll", amount: 15 }); },
    vendor: () => send("POST", "/api/vendors", { name: `Shop ${n % 6}`, vendor_type: "garage" }),
    item: () => send("POST", "/api/items", { name: `Item ${n % 6}` }),
    aiSettings: () => send("PUT", "/api/ai/settings", { daily_limit: 20 + n, monthly_limit: 100 + n }),
    trace: async () => { const id = pick(made.rides); return id && send("POST", `/api/rides/${id}/trace-chunk`, { chunk_index: n % 3, ciphertext_base64: btoa(`x${n}`), point_count: 5 }); },
  };
  return {
    made,
    async step() {
      n++;
      const name = made.bikes.length < 2 ? "bike" : pick(Object.keys(ops));
      const r = await ops[name]();
      if (r) (seen[name] ||= {})[r.status] = (seen[name][r.status] || 0) + 1;
      return name;
    },
  };
}

const readsOf = (made, rand) => {
  const b = made.bikes[Math.floor(rand() * made.bikes.length)];
  const [m0, m1] = [dayOf(0).slice(0, 7), dayOf(33).slice(0, 7)];
  const q = `bike_id=${b}`;
  return [
    `/api/dashboard?${q}`, `/api/history?${q}&month=${m0}`, `/api/history?${q}&month=${m1}`, `/api/transactions?${q}&month=${m0}`, `/api/transactions?${q}&month=${m1}`,
    `/api/reports?${q}&period=monthly&month=${m0}`, `/api/reports?${q}&period=yearly&year=${m0.slice(0, 4)}`, `/api/reports?${q}&period=weekly&date=${dayOf(0)}`,
    `/api/reports?${q}&period=range&from=${dayOf(70)}&to=${dayOf(20)}`, `/api/documents?${q}`, `/api/services?${q}`, `/api/maintenance?${q}`, `/api/fuel?${q}`,
    `/api/trips/months?${q}`, "/api/items", "/api/vendors", "/api/vendors?type=pump", "/api/places", "/api/bikes", "/api/income/sources", "/api/integrations", "/api/alerts",
    ...(made.rides.length ? [`/api/rides/${made.rides[Math.floor(rand() * made.rides.length)]}`] : []),
  ];
};

function seededRandom(seed) {
  let s = seed;
  return () => ((s = (Math.imul(s, 1103515245) + 12345) & 0x7fffffff) / 0x7fffffff);
}

for (const seed of [1, 2, 3, 4]) {
  test(`after any change every kept answer equals a fresh one (${seed})`, async () => {
    const ctx = await setupEnv();
    const { env } = ctx;
    const cookie = await authCookie(env);
    const rand = seededRandom(seed);
    const [writer, reader] = [new Phone(env, cookie), new Phone(env, cookie)];
    await reader.check();
    await writer.check();
    ctx.sockets.push(socketOf(reader));
    reader.live = writer.live = true;
    const send = async (method, p, body) => {
      const r = await writer.raw(method, p, { body });
      const text = await r.text();
      if (r.headers.get("X-News")) writer.hear(JSON.parse(r.headers.get("X-News")));
      return { status: r.status, json: JSON.parse(text) };
    };
    const seen = {};
    const work = randomWork(rand, send, seen);
    const fresh = async (p) => (await handleUserRequest(new Request(`https://x${p}`), { DB: createD1Shim(ctx.db), CREDENTIALS_MASTER_KEY: env.CREDENTIALS_MASTER_KEY })).json();
    for (let i = 0; i < 170; i++) {
      const op = await work.step();
      if (work.made.bikes.length < 2) continue;
      // Now and then a phone is out of reach for some changes and catches up later.
      if (i % 23 === 0) { ctx.sockets.length = 0; reader.live = false; }
      if (i % 23 === 4) { await reader.check(); ctx.sockets.push(socketOf(reader)); reader.live = true; }
      for (const p of readsOf(work.made, rand)) {
        const right = await fresh(p);
        for (const phone of [reader, writer]) assert.deepEqual(await phone.get(p), right, `${op} ${i} ${p}`);
      }
    }
    for (const [name, by] of Object.entries(seen)) assert.ok(Object.keys(by).some((s) => s < 300), `${name} never worked: ${JSON.stringify(by)}`);
    assert.ok(reader.kinds.kept > reader.kinds.same + reader.kinds.part + reader.kinds.full, JSON.stringify(reader.kinds));
    assert.ok(reader.kinds.part > 50, JSON.stringify(reader.kinds));
  });
}

test("a petrol entry reads again only what it touches", async () => {
  const ctx = await setupEnv();
  const { env } = ctx;
  const phone = new Phone(env, await authCookie(env));
  await phone.check();
  ctx.sockets.push(socketOf(phone));
  phone.live = true;
  const send = async (method, p, body) => { const r = await phone.raw(method, p, { body }); return { r, json: await r.json() }; };
  const b = (await send("POST", "/api/bikes", { name: "A", distance_mode: "gps_only", expected_mileage_kmpl: 50, default_fuel_price: 100 })).json.id;
  const petrol = (more = {}) => send("POST", "/api/fuel", { bike_id: b, qty_l: 3, rate: 100, is_full_tank: true, business_date: dayOf(40), filled_at: new Date(Date.now() - 40 * 864e5).toISOString(), pump_name: "P", ...more });
  await petrol();
  const s = await send("POST", "/api/rides/start", { bike_id: b, distance_mode: "gps_only", start_at: new Date(Date.now() - 34 * 864e5).toISOString(), business_date: dayOf(34) });
  await send("POST", `/api/rides/${s.json.ride.id}/close`, { gps_distance_m: 10000, end_at: new Date(Date.now() - 34 * 864e5 + 6e5).toISOString() });
  const [m0, m1] = [dayOf(0).slice(0, 7), dayOf(34).slice(0, 7)];
  const touched = [`/api/dashboard?bike_id=${b}`, `/api/history?bike_id=${b}&month=${m1}`, `/api/transactions?bike_id=${b}&month=${m1}`, `/api/reports?bike_id=${b}&month=${m1}`];
  const other = [`/api/documents?bike_id=${b}`, "/api/items", `/api/maintenance?bike_id=${b}`, `/api/services?bike_id=${b}`, "/api/alerts", "/api/bikes", "/api/places", `/api/history?bike_id=${b}&month=2020-01`];
  const all = [...touched, ...other];
  for (const p of all) await phone.get(p);

  // An older, dearer fill: the trip after it costs more now.
  const cost = () => phone.get(touched[1]).then((h) => h.groups.flatMap((g) => g.items).find((i) => i.kind === "ride").est_fuel_cost_paise);
  assert.equal(await cost(), 2000);
  const added = await petrol({ rate: 150, business_date: dayOf(35), filled_at: new Date(Date.now() - 35 * 864e5).toISOString() });
  const news = JSON.parse(added.r.headers.get("X-News"));
  assert.ok(news.changed.includes(`${b}|rides|${m1}`) && news.changed.includes(`${b}|fuel|${dayOf(35).slice(0, 7)}`), JSON.stringify(news));
  const object = ctx.objectOf("usr_owner"), asked = [];
  const exec = object.state.storage.sql.exec;
  object.state.storage.sql.exec = (q, ...a) => { asked.push(q); return exec(q, ...a); };
  phone.asked = 0;
  for (const p of other) await phone.get(p);
  assert.deepEqual([phone.asked, asked.length], [0, 0]);
  await phone.get(touched[0]);
  assert.ok(!asked.some((q) => /FROM (documents WHERE bike_id = \? AND is_current|ride_expenses|ride_jobs|income_entries|sync_conflicts|integrations|bikes WHERE is_active = 1 ORDER)/.test(q) && !/service_schedules/.test(q) && /SUM/.test(q)), asked.join("\n"));
  object.state.storage.sql.exec = exec;
  assert.equal(await cost(), 3000);

  // Deleting it brings the old price back.
  await send("DELETE", `/api/fuel/${added.json.id}`);
  assert.equal(await cost(), 2000);
  // Money of this month leaves an earlier month alone.
  await phone.get(touched[2]);
  phone.asked = 0;
  await send("POST", "/api/income", { bike_id: b, source: "Rapido", amount: 5, business_date: dayOf(0) });
  if (m0 !== m1) { await phone.get(touched[1]); await phone.get(touched[2]); assert.equal(phone.asked, 0); }
});

test("a change and its number are saved together or not at all", async () => {
  const ctx = await setupEnv();
  const { env } = ctx;
  const phone = new Phone(env, await authCookie(env));
  const b = (await (await phone.raw("POST", "/api/bikes", { body: { name: "A", distance_mode: "gps_only" } })).json()).id;
  const object = ctx.objectOf("usr_owner");
  const numbers = () => JSON.stringify(ctx.db.prepare("SELECT * FROM revisions ORDER BY 1, 2, 3").all());
  const [before, rev] = [numbers(), object.rev];
  const income = (id, amount) => object.db.prepare("INSERT INTO income_entries (id, bike_id, source, amount_paise, business_date, received_at, created_at, updated_at) VALUES (?, ?, 'x', ?, '2026-01-02', '', '', '')").bind(id, b, amount);
  await assert.rejects(object.db.batch([income("i1", 5), income("i2", null)]));
  assert.equal(numbers(), before);
  assert.equal(object.settle(), null);

  // Stopped right after saving, before anyone was told: the next start notices.
  await object.db.batch([income("i3", 5)]);
  const again = new UserData(object.state, env);
  await again.prepare(false);
  assert.equal(again.rev, rev + 1);
  assert.equal(again.revisions.newest([`${b}|income|2026-01`]), rev + 1);
});

test("signing out everywhere works at once without asking the accounts database each time", async () => {
  const ctx = await setupEnv();
  const { env } = ctx;
  const a = await newPerson(ctx, "a@example.com");
  const phone = new Phone(env, a.cookie);
  await phone.get("/api/items");
  await phone.get("/api/dashboard");
  let asked = 0;
  const prepare = env.DB.prepare;
  env.DB.prepare = (q) => { asked++; return prepare(q); };
  for (let i = 0; i < 20; i++) await phone.raw("GET", "/api/dashboard");
  assert.equal(asked, 0);
  const object = ctx.objectOf(a.id);
  const socket = socketOf(phone);
  object.state.getWebSockets = () => [socket];
  assert.equal((await phone.raw("POST", "/api/auth/sign-out-everywhere")).status, 200);
  assert.equal(socket.closed, 4001);
  for (const p of ["/api/dashboard", "/api/items", "/api/sync", "/api/live"]) assert.equal((await phone.raw("GET", p)).status, 401, p);
  // Only this worker can speak to the keeper directly.
  assert.equal((await worker.fetch(new Request("https://bike-api.test/internal/sign-out-everywhere", { method: "POST", headers: { "X-Internal-User": a.id } }), env, {})).status, 404);
});

test("what is kept stays small, and older app versions still get their one number", async () => {
  const ctx = await setupEnv();
  const { env } = ctx;
  const cookie = await authCookie(env);
  const phone = new Phone(env, cookie);
  const b = (await (await phone.raw("POST", "/api/bikes", { body: { name: "A", distance_mode: "gps_only" } })).json()).id;
  for (let y = 0; y < 30; y++) for (let m = 10; m <= 12; m++) await phone.get(`/api/history?bike_id=${b}&month=${1990 + y}-${m}`);
  const o = ctx.objectOf("usr_owner");
  assert.ok(o.answers.size <= 60 && o.parts.size <= 160);
  const lru = new Lru(10, 100);
  for (const k of ["a", "b", "c"]) lru.set(k, k, 40);
  assert.deepEqual([lru.get("a"), lru.get("b"), lru.chars], [undefined, "b", 80]);
  lru.set("d", "d", 40);
  assert.deepEqual([lru.get("c"), lru.get("b")], [undefined, "b"]);

  const old = { heard: [] };
  ctx.sockets.push(socketOf(old, { v: 1 }));
  const get = (tag) => worker.fetch(new Request(`https://bike-api.test/api/dashboard?bike_id=${b}`, { headers: { Cookie: cookie, ...(tag && { "If-None-Match": tag }) } }), env, {});
  const tag = (await get()).headers.get("ETag");
  assert.equal((await get(tag)).status, 304);
  const w = await phone.raw("POST", "/api/items", { body: { name: "Oil" } });
  assert.deepEqual(old.heard, [w.headers.get("X-Data-Tag")]);
  assert.notEqual(old.heard[0], tag);
  const next = await get(tag);
  assert.deepEqual([next.status, next.headers.get("ETag"), next.headers.get("X-Change-Of")], [200, old.heard[0], null]);
});

test("months, newest readings and newest trips are found by an index", async () => {
  const { db } = await setupEnv();
  for (const s of [...SHARE_SCHEMA, ...SYNC_SCHEMA]) db.exec(s);
  const plan = (q, ...a) => db.prepare(`EXPLAIN QUERY PLAN ${q}`).all(...a).map((r) => r.detail).join("; ");
  assert.match(plan("SELECT SUM(distance_m) FROM rides WHERE bike_id = ? AND business_date >= ? AND business_date < ?", "b", "2026-12", "2026-12~"), /SEARCH rides USING INDEX idx_rides_bike_date \(bike_id=\? AND business_date>\? AND business_date<\?\)/);
  assert.match(plan("SELECT * FROM readings WHERE bike_id = ? ORDER BY odo_m DESC, reading_at DESC LIMIT 1", "b"), /USING INDEX idx_readings_bike_odo \(bike_id=\?\)$/);
  assert.match(plan("SELECT id FROM rides WHERE bike_id = ? ORDER BY start_at DESC LIMIT 5", "b"), /USING (COVERING )?INDEX idx_rides_bike_start \(bike_id=\?\)$/);
});

// ---------- Sufi and the owner's keys ----------
/** Answers as Claude would, one after another, and keeps what was asked. */
async function withClaude(answers, run) {
  const asked = [], orig = globalThis.fetch;
  globalThis.fetch = async (url, init) => {
    assert.match(String(url), /^https:\/\/api\.anthropic\.com\//);
    asked.push({ key: init.headers["x-api-key"], ...JSON.parse(init.body) });
    const next = answers.shift();
    const a = typeof next === "function" ? next(asked.at(-1)) : next;
    if (a?.http) return new Response(JSON.stringify({ error: { message: a.message || "no" } }), { status: a.http });
    return new Response(JSON.stringify(Array.isArray(a)
      ? { stop_reason: "tool_use", content: a.map(([name, input], i) => ({ type: "tool_use", id: `t${asked.length}_${i}`, name, input })) }
      : { stop_reason: a?.stop || "end_turn", content: [{ type: "text", text: a?.text ?? a ?? "OK" }] }));
  };
  try { await run(asked); } finally { globalThis.fetch = orig; }
}
const resultsOf = (req) => req.messages.at(-1).content.map((r) => (r.is_error ? `error: ${r.content}` : r.content));

async function ownerWithKey(ctx) {
  const cookie = await authCookie(ctx.env);
  const step = (await callApi(ctx.env, "POST", "/api/auth/verify-pin", { cookie, body: { pin: "1234" } })).json.step_up_token;
  const r = await callApi(ctx.env, "PUT", "/api/integrations/anthropic", { cookie, headers: { "X-Step-Up-Token": step }, body: { api_key: "sk-ant-owner-key-1234567890", skip_probe: true } });
  assert.equal(r.status, 200, r.text);
  return cookie;
}

test("everyone uses the owner's key, but only the owner sees or changes keys", async () => {
  const ctx = await setupEnv();
  const { env } = ctx;
  const owner = await ownerWithKey(ctx);
  const guest = await newPerson(ctx, "guest@example.com");
  assert.equal((await callApi(env, "GET", "/api/auth/status", { cookie: owner })).json.user.admin, true);
  assert.equal((await callApi(env, "GET", "/api/auth/status", { cookie: guest.cookie })).json.user.admin, false);
  for (const [m, p, body] of [["GET", "/api/integrations"], ["PUT", "/api/integrations/anthropic", { api_key: "sk-ant-other-key-123456789" }], ["POST", "/api/integrations/anthropic/test", {}], ["POST", "/api/integrations/anthropic/toggle", { enabled: false }], ["DELETE", "/api/integrations/anthropic"], ["PUT", "/api/ai/settings", { enabled: false }]]) {
    assert.equal((await callApi(env, m, p, { cookie: guest.cookie, body })).status, 403, `${m} ${p}`);
  }
  // The way keys travel inside the server cannot be reached from outside.
  assert.equal((await callApi(env, "GET", "/internal/keys", { cookie: guest.cookie, headers: { "X-Internal-User": "usr_owner" } })).status, 404);
  const status = await callApi(env, "GET", "/api/ai/status", { cookie: guest.cookie });
  assert.deepEqual([status.json.claude_configured, status.json.limit, status.json.masked_key, status.json.key_source], [true, 30, undefined, undefined]);
  await withClaude(["Hi"], async (asked) => {
    const r = await callApi(env, "POST", "/api/sufi/ask", { cookie: guest.cookie, body: { text: "hello" } });
    assert.equal(r.json.message.text, "Hi", r.text);
    assert.equal(asked[0].key, "sk-ant-owner-key-1234567890");
    assert.ok(!r.text.includes("sk-ant"));
    assert.equal(r.json.left_today, 29);
  });
  ctx.dbOf(guest.id).prepare("UPDATE app_config SET value = '30' WHERE key = 'ai_used_today'").run();
  await withClaude([], async () => {
    assert.equal((await callApi(env, "POST", "/api/sufi/ask", { cookie: guest.cookie, body: { text: "again" } })).status, 429);
  });
  // A refused key is the owner's matter; nobody else is told about it.
  await withClaude([{ http: 401 }, { http: 401 }], async () => {
    ctx.dbOf(guest.id).prepare("UPDATE app_config SET value = '0' WHERE key = 'ai_used_today'").run();
    assert.doesNotMatch((await callApi(env, "POST", "/api/sufi/ask", { cookie: guest.cookie, body: { text: "x" } })).json.error, /key/i);
    assert.match((await callApi(env, "POST", "/api/sufi/ask", { cookie: owner, body: { text: "x" } })).json.error, /key/i);
  });
});

test("Sufi reads the records, prepares entries without saving, and remembers", async () => {
  const ctx = await setupEnv();
  const { env, db } = ctx;
  const cookie = await ownerWithKey(ctx);
  const bike = (await callApi(env, "POST", "/api/bikes", { cookie, body: { name: "Shine", distance_mode: "gps_only", default_fuel_price: 105.4, expected_mileage_kmpl: 50 } })).json.id;
  await callApi(env, "POST", "/api/income", { cookie, body: { bike_id: bike, source: "Rapido", amount: 614, business_date: dayOf(0) } });
  await callApi(env, "POST", "/api/documents", { cookie, body: { bike_id: bike, doc_type: "PUC", title: "PUC", doc_number: "SECRET-77", expiry_date: dayOf(-21) } });
  const ask = (text, more = {}) => callApi(env, "POST", "/api/sufi/ask", { cookie, body: { text, bike_id: bike, name: "Asha", ...more } });
  let chat, entry, message;
  await withClaude([
    [["records", { what: "overview" }], ["records", { what: "money" }], ["records", { what: "documents" }], ["records", { what: "report", from: dayOf(6), to: dayOf(0) }], ["records", { what: "trips" }], ["records", { what: "service" }], ["records", { what: "names" }], ["records", { what: "places" }], ["search_records", { words: "rapido" }]],
    [["prepare_entry", { kind: "petrol", amount: 500 }], ["prepare_entry", { kind: "income", amount: 90 }], ["show_figures", { rows: [{ label: "Income", value: "₹614" }] }], ["remember", { fact: "Goes to Pune on Saturdays" }], ["find_places", { kind: "gas_station" }], ["offer_page", { page: "trips", label: "Trips" }], ["offer_page", { page: "nowhere", label: "x" }], ["drop_tables", {}]],
    "₹614 came in.",
  ], async (asked) => {
    const r = await ask("How much came in? Add 500 petrol");
    assert.equal(r.status, 200, r.text);
    const [seen, made] = [resultsOf(asked[1]), resultsOf(asked[2])];
    const over = JSON.parse(seen[0]);
    assert.deepEqual([over.this_month.income, over.petrol_price, over.bikes[0].name], [614, 105.4, "Shine"]);
    assert.equal(JSON.parse(seen[1]).entries[0].title, "Rapido");
    assert.ok(!seen.join().includes("SECRET-77") && seen[2].includes("PUC"));
    assert.ok(seen.every((x) => !x.startsWith("error")), seen.join("\n"));
    assert.equal(JSON.parse(seen[8]).found[0].title, "Rapido");
    assert.deepEqual(made.map((x) => x.startsWith("error")), [false, true, false, false, true, false, true, true]);
    ({ message, chat } = r.json);
    [entry] = message.entries;
    assert.deepEqual([message.entries.length, message.cards.length, message.buttons, message.remembered], [1, 1, [{ page: "trips", label: "Trips" }], ["Goes to Pune on Saturdays"]]);
    assert.deepEqual([entry.path, entry.body.amount, entry.body.qty_l, entry.saved], ["/api/fuel", 500, 4.744, false]);
    // The same tools and instructions each time, so they can be reused by the API.
    assert.deepEqual(asked[0].tools, asked[2].tools);
    assert.equal(asked[0].system[0].text, asked[2].system[0].text);
  });
  assert.equal(db.prepare("SELECT COUNT(*) AS n FROM fuel_logs").get().n, 0);
  const saved = await callApi(env, "POST", entry.path, { cookie, body: entry.body });
  assert.equal(saved.status, 201, saved.text);
  assert.equal((await callApi(env, "POST", "/api/sufi/saved", { cookie, body: { message_id: message.id, entry_id: entry.id } })).status, 200);

  await withClaude(["Yes.", "New."], async (asked) => {
    assert.equal((await ask("Is it saved?", { chat_id: chat.id })).json.chat.id, chat.id);
    assert.equal(asked[0].messages.length, 3);
    assert.match(asked[0].messages[1].content, /prepared entry: Petrol.*saved by the rider/);
    // A new chat starts empty, but what she remembers stays.
    const other = await ask("Hello");
    assert.notEqual(other.json.chat.id, chat.id);
    assert.equal(asked[1].messages.length, 1);
    assert.match(asked[1].system[1].text, /Goes to Pune on Saturdays/);
  });
  const all = (await callApi(env, "GET", "/api/sufi", { cookie })).json;
  assert.deepEqual([all.chats.length, all.memory.length, all.ready, all.left_today], [2, 1, true, null]);
  assert.equal((await callApi(env, "GET", `/api/sufi/chats/${chat.id}`, { cookie })).json.messages[1].entries[0].saved, true);

  // Nobody else sees any of it.
  const guest = await newPerson(ctx, "guest@example.com");
  assert.deepEqual((await callApi(env, "GET", "/api/sufi", { cookie: guest.cookie })).json.chats, []);
  assert.deepEqual((await callApi(env, "GET", `/api/sufi/chats/${chat.id}`, { cookie: guest.cookie })).json.messages, []);

  await callApi(env, "DELETE", `/api/sufi/memory/${all.memory[0].id}`, { cookie });
  await callApi(env, "DELETE", `/api/sufi/chats/${chat.id}`, { cookie });
  const left = (await callApi(env, "GET", "/api/sufi", { cookie })).json;
  assert.deepEqual([left.chats.length, left.memory.length], [1, 0]);
});

test("Sufi never runs in circles and says so when there is no answer", async () => {
  const ctx = await setupEnv();
  const cookie = await ownerWithKey(ctx);
  const ask = (text) => callApi(ctx.env, "POST", "/api/sufi/ask", { cookie, body: { text } });
  await withClaude(Array(8).fill((req) => (req.tool_choice?.type === "none" ? "Enough." : [["records", { what: "names" }]])), async (asked) => {
    assert.equal((await ask("loop")).json.message.text, "Enough.");
    assert.equal(asked.length, 8);
  });
  await withClaude([{ stop: "refusal", text: "" }], async () => assert.equal((await ask("bad")).status, 502));
  // What failed leaves nothing behind.
  assert.equal((await callApi(ctx.env, "GET", "/api/sufi", { cookie })).json.chats.length, 1);
  assert.equal((await ask("   ")).status, 400);
});

test("a shared link leads to the newest signed file and nowhere else", async () => {
  const { default: worker } = await import("../worker.js"), { env } = await setupEnv(), real = globalThis.fetch;
  const at = "https://github.com/oneclicksolutiononline-max/bike/releases/download/v9.0.0/";
  let feed = { versionName: "9.0.0", apkUrl: `${at}MyBike-v9.0.0.apk`, sizeBytes: 140, variants: [{ abi: "arm64-v8a", apkUrl: `${at}MyBike-v9.0.0-arm64.apk`, sizeBytes: 60 }] };
  globalThis.fetch = async () => new Response(JSON.stringify(feed));
  const get = (path) => worker.fetch(new Request(`https://bike-api.test${path}`), env, {}), to = async (path) => (await get(path)).headers.get("Location");
  try {
    assert.equal(await to("/get/apk"), `${at}MyBike-v9.0.0-arm64.apk`);
    assert.equal(await to("/get/apk?all=1"), `${at}MyBike-v9.0.0.apk`);
    assert.deepEqual(await (await get("/get/info")).json(), { ok: true, version: "9.0.0", bytes: 60 });
    feed = { ...feed, variants: [] };
    assert.equal(await to("/get/apk"), `${at}MyBike-v9.0.0.apk`);
    // Never to a file of someone else, and never to nothing.
    feed = { ...feed, apkUrl: "https://example.com/x.apk" };
    assert.equal(await to("/get/apk"), "https://github.com/oneclicksolutiononline-max/bike/releases/latest");
    globalThis.fetch = async () => { throw new Error("no connection"); };
    assert.equal(await to("/get/apk"), "https://github.com/oneclicksolutiononline-max/bike/releases/latest");
  } finally { globalThis.fetch = real; }
});

test("My Bike Studio: every address of it is one page, and its words are the phone app's", async () => {
  const { env } = await setupEnv(), asked = [];
  env.ASSETS = { fetch: async (r) => { const p = new URL(r.url).pathname; asked.push(p); return new Response(p, { status: ["/studio", "/index.html"].includes(p) ? 200 : 404 }); } };
  const get = async (u) => { const r = await worker.fetch(new Request(u), env, {}); return [r.status, r.headers.get("Location") || (await r.text())]; };
  assert.deepEqual(await get("https://bike-api.test/studio/people/usr_1"), [200, "/studio"]);
  assert.deepEqual(await get("https://bike-api.test/studiox"), [200, "/index.html"]);
  assert.deepEqual(await get("https://studio.bike.test/"), [302, "https://studio.bike.test/studio"]);
  // Copies, so that both speak alike. After changing the app's: cp flutter_app/assets/lang/*.txt app/public/w/lang/
  for (const l of ["en", "hi", "mr", "ur"]) assert.equal(fs.readFileSync(path.join(APP_DIR, `public/w/lang/${l}.txt`), "utf8"), fs.readFileSync(path.join(APP_DIR, `../flutter_app/assets/lang/${l}.txt`), "utf8"), l);
  for (const line of fs.readFileSync(path.join(APP_DIR, "public/w/lang/web.tsv"), "utf8").trimEnd().split("\n")) {
    const c = line.split("\t"), holes = (t) => (t.match(/\{#?\d?\}/g) || []).length;
    assert.ok(c.length === 4 && c.every((x) => x && holes(x) === holes(c[0])), line);
  }
});

test("the update popup says what is new in this very version, in every language", () => {
  const say = `import sys, json; sys.path.insert(0, "scripts"); import generate_update_manifest as g; print(json.dumps(g.release_notes()))`;
  const notes = JSON.parse(execFileSync("python3", ["-c", say], { cwd: path.join(APP_DIR, ".."), encoding: "utf8" }));
  const lines = Object.values(notes).map((n) => n.split("\n"));
  assert.deepEqual(Object.keys(notes), ["en", "hi", "mr", "ur"]);
  assert.ok(lines[0].length >= 1 && lines.every((l) => l.length === lines[0].length && l.every(Boolean)));
  assert.equal(new Set(lines.map((l) => l[0])).size, 4);
});

test("the bike stands where its trip ended, or where it was said to stand after that", async () => {
  const made = await setupEnv(), { env } = made;
  const cookie = await authCookie(env), bikeId = await bikeWith(env, cookie), other = (await newPerson(made, "someone@example.com")).cookie;
  const parked = async () => (await callApi(env, "GET", `/api/dashboard?bike_id=${bikeId}`, { cookie })).json.parked;
  const say = (body, by = cookie) => callApi(env, "PUT", `/api/bikes/${bikeId}/parked`, { cookie: by, body });
  const ago = (min) => new Date(Date.now() - min * 6e4).toISOString();
  assert.equal(await parked(), null);
  for (const wrong of [{}, { lat: 18.5 }, { lat: 118, lng: 73 }, { lat: 18.5, lng: 73.8, at: "x" }, { lat: 18.5, lng: 73.8, at: ago(-60) }]) assert.equal((await say(wrong)).status, 400);
  assert.equal((await say({ lat: 18.5, lng: 73.8 }, other)).status, 404, "nobody else's bike");

  const start = await callApi(env, "POST", "/api/rides/start", { cookie, body: { bike_id: bikeId, client_ride_id: "park-1", at: ago(40) } });
  assert.equal(start.status, 201, start.text);
  assert.equal(await parked(), null, "nowhere during a trip");
  const end = await callApi(env, "POST", `/api/rides/${start.json.ride.id}/close`, { cookie, body: { gps_distance_m: 5200, end_lat: 18.59, end_lng: 73.74, place: "Hinjawadi", at: ago(20) } });
  assert.equal(end.status, 200, end.text);
  const p = await parked();
  assert.deepEqual([p.lat, p.lng, p.place, p.by, p.note], [18.59, 73.74, "Hinjawadi", "trip", null]);

  // Said by hand: the floor, on the same place.
  assert.equal((await say({ lat: 18.59, lng: 73.74, place: "Hinjawadi", note: "  Basement 2, pillar 14 ", at: ago(15) })).json.parked.note, "Basement 2, pillar 14");
  assert.equal((await parked()).note, "Basement 2, pillar 14");
  // Older news that arrives late changes nothing.
  assert.equal((await say({ lat: 1, lng: 1, at: ago(30) })).json.parked.lat, 18.59);
  assert.equal((await parked()).lat, 18.59);
  // It moved, and nobody knows where to.
  assert.equal((await callApi(env, "POST", "/api/rides/add", { cookie, body: { bike_id: bikeId, distance_km: 3, at: ago(1) } })).status, 201);
  assert.equal(await parked(), null);
});

test("one PUC counts at a time, and a paper can be added to later", async () => {
  const { env, db } = await setupEnv();
  const cookie = await authCookie(env), bike_id = await bikeWith(env, cookie), other = await bikeWith(env, cookie);
  const add = async (body) => (await callApi(env, "POST", "/api/documents", { cookie, body: { bike_id, doc_type: "PUC", title: "PUC", ...body } })).json.id;
  const now = () => db.prepare("SELECT id FROM documents WHERE bike_id = ? AND is_current = 1 ORDER BY rowid").all(bike_id).map((d) => d.id);
  const old = await add({ expiry_date: "2024-05-24" }), elsewhere = await add({ bike_id: other, expiry_date: "2024-05-24" }), policy = await add({ doc_type: "INSURANCE", expiry_date: "2024-11-18" });
  // Added without its date, then once more with it: what the user had three of.
  const blank = await add({});
  assert.deepEqual(now(), [policy, blank]);
  const good = await add({ expiry_date: "2090-03-24" });
  assert.deepEqual(now(), [policy, good]);
  assert.equal(db.prepare("SELECT previous_doc_id AS p FROM documents WHERE id = ?").get(good).p, blank);
  assert.equal(db.prepare("SELECT is_current AS c FROM documents WHERE id = ?").get(elsewhere).c, 1, "of another bike");
  assert.ok(db.prepare("SELECT 1 FROM documents WHERE id = ?").get(old), "kept as history");
  // One that is still valid is not pushed aside by one without a date or an older one.
  const unread = await add({}), past = await add({ expiry_date: "2025-01-01" });
  assert.ok(now().includes(good), "the valid one stays");
  assert.ok(!now().includes(unread), "the dated one took its place");

  // An insurance: what has run out makes room, one that still runs stays beside it.
  const next = await add({ doc_type: "INSURANCE", expiry_date: "2090-12-28" });
  assert.deepEqual(now().filter((x) => [policy, next].includes(x)), [next], "the expired one is not shown any more");
  assert.equal(db.prepare("SELECT previous_doc_id AS p FROM documents WHERE id = ?").get(next).p, policy);
  const beside = await add({ doc_type: "INSURANCE", expiry_date: "2091-01-01" });
  assert.deepEqual(now().filter((x) => [next, beside].includes(x)), [next, beside], "own damage and third party can run together");
  const undated = await add({ doc_type: "INSURANCE" }), late = await add({ doc_type: "INSURANCE", expiry_date: "2020-01-01" });
  assert.ok(now().includes(next) && now().includes(beside) && now().includes(undated) && now().includes(late), "neither of these retires anything");
  const lic = [await add({ doc_type: "LICENSE", expiry_date: "2020-01-01" }), await add({ doc_type: "LICENSE", expiry_date: "2090-01-01" })];
  assert.ok(lic.every((x) => now().includes(x)), "two people can keep their licences here");

  const put = await callApi(env, "PUT", `/api/documents/${good}`, { cookie, body: { file_key: "doc/a.pdf", vehicle_number_detected: "MH13XX0001" } });
  assert.equal(put.status, 200);
  const d = (await callApi(env, "GET", `/api/documents?bike_id=${bike_id}`, { cookie })).json.documents.find((x) => x.id === good);
  assert.deepEqual([d.file_key, d.vehicle_number_detected, d.expiry_date, d.title], ["doc/a.pdf", "MH13XX0001", "2090-03-24", "PUC"], "the rest stays");
  await callApi(env, "PUT", `/api/documents/${good}`, { cookie, body: { cost: 70 } });
  assert.equal(db.prepare("SELECT file_key AS k FROM documents WHERE id = ?").get(good).k, "doc/a.pdf");
  assert.ok(past);
});

test("what comes due is told ahead, also a service counted in kilometres", async () => {
  const { env, db } = await setupEnv();
  const cookie = await authCookie(env), bikeId = await bikeWith(env, cookie);
  const day = (n) => new Date(Date.now() + 5.5 * 3600e3 + n * 864e5).toISOString().slice(0, 10);
  const doc = (title, expiry_date) => callApi(env, "POST", "/api/documents", { cookie, body: { bike_id: bikeId, doc_type: "OTHER", title, expiry_date } });
  assert.ok((await doc("PUC certificate", day(40))).json.ok);
  assert.ok((await doc("Old paper", day(-3))).json.ok);
  assert.ok((await doc("Far away", day(900))).json.ok);
  const upcoming = async () => (await callApi(env, "GET", `/api/dashboard?bike_id=${bikeId}`, { cookie })).json.upcoming;
  const own = (await upcoming()).filter((x) => x.kind === "document");
  assert.deepEqual(own.map((x) => [x.title, x.date, x.about]), [["PUC certificate", day(40), false]]);

  // 100 km left at about 10 km a day.
  db.prepare("DELETE FROM service_schedules").run();
  const odo = (await callApi(env, "GET", `/api/dashboard?bike_id=${bikeId}`, { cookie })).json.current_odo_m;
  assert.ok((await callApi(env, "POST", "/api/services", { cookie, body: { bike_id: bikeId, title: "Engine oil", due_odo_km: odo / 1000 + 170 } })).json.ok);
  assert.equal((await upcoming()).filter((x) => x.kind === "service").length, 0, "without trips no day is made up");
  assert.equal((await callApi(env, "POST", "/api/rides/add", { cookie, body: { bike_id: bikeId, distance_km: 70, at: new Date().toISOString() } })).status, 201);
  const oil = (await upcoming()).find((x) => x.kind === "service");
  assert.equal(oil.about, true);
  assert.equal(oil.date, day(10));
  // Done or taken away, it is not told any more.
  await callApi(env, "DELETE", `/api/services/${oil.id}`, { cookie });
  assert.equal((await upcoming()).some((x) => x.id === oil.id), false);
});

test("the petrol budget of a month says when it is nearly used and when it is over", async () => {
  const made = await setupEnv(), { env } = made, cookie = await authCookie(env), bikeId = await bikeWith(env, cookie);
  const signs = async () => (await callApi(env, "GET", `/api/dashboard?bike_id=${bikeId}`, { cookie })).json.signs.filter((x) => x.kind === "budget");
  const limit = (rs, by = cookie) => callApi(env, "PUT", `/api/bikes/${bikeId}/budget`, { cookie: by, body: { rs } });
  const fill = (rs) => callApi(env, "POST", "/api/fuel", { cookie, body: { bike_id: bikeId, qty_l: rs / 100, rate: 100 } });
  assert.equal((await fill(700)).status, 201);
  assert.deepEqual(await signs(), [], "no budget, no word");
  for (const wrong of ["x", 0, -5, 1e9]) assert.equal((await limit(wrong)).status, 400, String(wrong));
  assert.equal((await limit(1000, (await newPerson(made, "b@example.com")).cookie)).status, 404);
  assert.equal((await limit(1000)).json.fuel_budget_paise, 100000);
  assert.deepEqual(await signs(), []);
  await fill(100);
  assert.deepEqual((await signs()).map((x) => [x.severity, x.used_paise, x.budget_paise]), [["warning", 80000, 100000]]);
  await fill(200);
  assert.equal((await signs())[0].severity, "warning", "exactly used up is not over it");
  await fill(10);
  assert.equal((await signs())[0].severity, "error");
  assert.equal((await limit(null)).json.fuel_budget_paise, null);
  assert.deepEqual(await signs(), []);
});

test("a drop in mileage is only said when it is one", () => {
  const tank = (kmpl, end_date, km = 300) => ({ mileage_kmpl: kmpl, end_date, distance_m: km * 1000 }), today = "2026-12-24";
  const usual = [tank(55, "2026-09-01"), tank(57, "2026-10-01"), tank(54, "2026-11-01")];
  assert.deepEqual(mileageDrop([...usual, tank(45, "2026-12-20")], today), { now: 45, usual: 55, since: "2026-12-20" });
  assert.equal(mileageDrop([...usual, tank(50, "2026-12-20")], today), null, "a little less is nothing");
  assert.equal(mileageDrop([tank(55, "2026-11-01"), tank(40, "2026-12-20")], today), null, "too little to compare with");
  assert.equal(mileageDrop([...usual, tank(30, "2026-12-20", 40)], today), null, "a short tank says little");
  assert.equal(mileageDrop([...usual, tank(45, "2026-10-20")], today), null, "long ago");
  assert.equal(mileageDrop([], today), null);
});

test("a forgotten trip offers the ways that are ridden again and again", async () => {
  const { env, db } = await setupEnv();
  const cookie = await authCookie(env);
  const { json: made } = await callApi(env, "POST", "/api/bikes", { cookie, body: { name: "Shine", expected_mileage_kmpl: 50, default_fuel_price: 100 } });
  const bikeId = made.bike?.id ?? made.id;
  const usual = async () => (await callApi(env, "GET", `/api/rides/usual?bike_id=${bikeId}`, { cookie })).json.routes;
  assert.deepEqual(await usual(), []);
  const HOME = [18.55, 73.79], WORK = [18.59, 73.73], SHOP = [18.52, 73.85];
  let n = 0;
  const ridden = (a, b, from, to, m, daysAgo, line = "_p~iF~ps|U_ulLnnqC") => db.prepare(`INSERT INTO rides (id, bike_id, business_date, start_at, end_at, start_place, end_place, distance_m, status, start_lat, start_lng, end_lat, end_lng, track_polyline, created_at, updated_at)
    VALUES (?, ?, '2026-01-01', ?, ?, ?, ?, ?, 'closed', ?, ?, ?, ?, ?, '', '')`).run(`r${++n}`, bikeId, new Date(Date.now() - daysAgo * 864e5).toISOString(), new Date(Date.now() - daysAgo * 864e5).toISOString(), from, to, m, a[0], a[1], b[0], b[1], line);
  for (const d of [2, 3, 4, 5]) ridden([HOME[0] + d * 1e-4, HOME[1]], WORK, d % 2 ? "Baner" : "Baner Road", "Hinjawadi", 11000 + d * 100, d);
  for (const d of [2.3, 3.3]) ridden(WORK, HOME, "Hinjawadi", "Baner", 12000, d);
  ridden(HOME, SHOP, "Baner", "Shivajinagar", 9000, 1);
  ridden(HOME, SHOP, "Baner", "Aundh", 30000, 20);
  await callApi(env, "POST", "/api/places", { cookie, body: { label: "Work", kind: "work", lat: WORK[0], lng: WORK[1] } });
  const routes = await usual();
  assert.deepEqual(routes.map((r) => [r.from, r.to, r.trips, r.last]), [["Baner", "Shivajinagar", 1, true], ["Baner Road", "Work", 4, false], ["Work", "Baner", 2, false]]);
  assert.equal(routes[1].distance_m, 11300);
  assert.equal(routes[1].to_kind, "work");
  assert.ok(routes[1].track_polyline);
  // Chosen: the kilometres as said, the ends and the line of that way.
  const add = await callApi(env, "POST", "/api/rides/add", { cookie, body: { bike_id: bikeId, distance_km: 11.3, client_id: "x1", same_way_as: routes[1].ride_id } });
  assert.equal(add.status, 201, add.text);
  const r = add.json.ride;
  assert.deepEqual([r.distance_m, r.end_place, r.end_lat, r.track_polyline, r.est_fuel_cost_paise, r.close_method], [11300, "Hinjawadi", WORK[0], "_p~iF~ps|U_ulLnnqC", 2260, "added_later"]);
  assert.equal((await usual())[0].trips, 5, "it is now the last one, and counts");
  // By hand as always, and never the way of another vehicle.
  const plain = await callApi(env, "POST", "/api/rides/add", { cookie, body: { bike_id: bikeId, distance_km: 5, same_way_as: "nothing" } });
  assert.deepEqual([plain.status, plain.json.ride.track_polyline], [201, null]);
});
