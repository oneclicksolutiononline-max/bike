// My Bike: everything a signed-in person can do with their own data.
// Runs inside that person's own database (see user_data.js).

import { beforeClose, firstReading, handleMeter, meterOf } from "./meter.js";
import { handleJourneys, openJourneys, settleByTrip, thinJourneys } from "./journeys.js";
import { workProfit } from "./profit.js";
import { ALERT_DEPS, DAY, monthsBetween, reportDates } from "./sync.js";
import { handleSufi } from "./sufi.js";
import { countClaude } from "./usage.js";
import { checkResend } from "./mail.js";
import { mend, onlyHoles, otherLines, stoodOf } from "./way.js";
import { closingOf, endingOf, shareOf } from "./shares.js";

const IST_OFFSET_MS = 5.5 * 60 * 60 * 1000;
const MAX_MEDIA_BYTES = 10 * 1024 * 1024; // 10 MB

// ---------- Utilities ----------
export function nowIso() {
  return new Date().toISOString();
}

export function toIstDateStr(isoStr) {
  const d = isoStr ? new Date(isoStr) : new Date();
  const ist = new Date(d.getTime() + IST_OFFSET_MS);
  return ist.toISOString().slice(0, 10);
}

export function todayIst() {
  return toIstDateStr(null);
}

function addDays(dateStr, days) {
  const d = new Date(dateStr + "T00:00:00Z");
  d.setUTCDate(d.getUTCDate() + days);
  return d.toISOString().slice(0, 10);
}

function diffDays(fromDateStr, toDateStr) {
  const a = new Date(fromDateStr + "T00:00:00Z").getTime();
  const b = new Date(toDateStr + "T00:00:00Z").getTime();
  return Math.round((b - a) / 86400000);
}

export function toAsciiDigits(str) {
  if (str == null) return "";
  return String(str).replace(/[०-९]/g, (c) => String(c.charCodeAt(0) - 0x0966))
    .replace(/[٠-٩]/g, (c) => String(c.charCodeAt(0) - 0x0660));
}

export function parseNum(v) {
  if (v === null || v === undefined || v === "") return null;
  const cleaned = toAsciiDigits(String(v)).replace(/,/g, "").trim();
  if (!cleaned) return null;
  const n = Number(cleaned);
  return Number.isFinite(n) ? n : null;
}

function kmToM(km) {
  const n = parseNum(km);
  return n === null ? null : Math.round(n * 1000);
}

function lToMl(litres) {
  const n = parseNum(litres);
  return n === null ? null : Math.round(n * 1000);
}

export function rsToPaise(rs) {
  const n = parseNum(rs);
  return n === null ? null : Math.round(n * 100);
}

function normName(s) {
  return String(s || "").trim().replace(/\s+/g, " ").toLowerCase();
}

export function safeJsonParse(s, fallback) {
  try { return s ? JSON.parse(s) : fallback; } catch { return fallback; }
}

export function jsonRes(data, status = 200, extraHeaders = {}) {
  return new Response(JSON.stringify(data), {
    status,
    headers: {
      "Content-Type": "application/json; charset=utf-8",
      "Cache-Control": "no-store",
      "X-Content-Type-Options": "nosniff",
      ...extraHeaders,
    },
  });
}

export function errRes(message, status = 400, extra = {}) {
  return jsonRes({ ok: false, error: message, ...extra }, status);
}

export const isEmail = (v) => v.length <= 120 && /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(v);

export function uid(prefix = "") {
  return prefix ? `${prefix}_${crypto.randomUUID()}` : crypto.randomUUID();
}

export function logEvent(event, meta = {}) {
  console.log(JSON.stringify({ ts: nowIso(), event, ...meta }));
}

// ---------- Crypto & Auth ----------
export function toHex(bytes) {
  return Array.from(new Uint8Array(bytes)).map((b) => b.toString(16).padStart(2, "0")).join("");
}

function fromHex(hex) {
  const out = new Uint8Array(hex.length / 2);
  for (let i = 0; i < out.length; i++) out[i] = parseInt(hex.slice(i * 2, i * 2 + 2), 16);
  return out;
}

export function timingSafeEq(a, b) {
  const enc = new TextEncoder();
  const ba = enc.encode(String(a));
  const bb = enc.encode(String(b));
  if (ba.length !== bb.length) return false;
  let diff = 0;
  for (let i = 0; i < ba.length; i++) diff |= ba[i] ^ bb[i];
  return diff === 0;
}

export async function hashPin(pin, saltHex) {
  const enc = new TextEncoder();
  const key = await crypto.subtle.importKey("raw", enc.encode(pin), "PBKDF2", false, ["deriveBits"]);
  const bits = await crypto.subtle.deriveBits(
    { name: "PBKDF2", salt: fromHex(saltHex), iterations: 60000, hash: "SHA-256" },
    key,
    256
  );
  return toHex(bits);
}

export async function getConfig(env, key) {
  return (await env.DB.prepare("SELECT value FROM app_config WHERE key = ?").bind(key).first())?.value ?? null;
}
export async function setConfig(env, key, value) {
  await env.DB.prepare("INSERT OR REPLACE INTO app_config (key, value, updated_at) VALUES (?, ?, ?)").bind(key, value, nowIso()).run();
}


export async function signToken(payloadObj, secret) {
  const enc = new TextEncoder();
  const dataB64 = btoa(JSON.stringify(payloadObj)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
  const key = await crypto.subtle.importKey("raw", enc.encode(secret), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  const sig = await crypto.subtle.sign("HMAC", key, enc.encode(dataB64));
  const sigB64 = btoa(String.fromCharCode(...new Uint8Array(sig))).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
  return `${dataB64}.${sigB64}`;
}

export async function verifyToken(token, secret) {
  if (!token || !token.includes(".")) return null;
  const [dataB64, sigB64] = token.split(".");
  if (!dataB64 || !sigB64) return null;
  const enc = new TextEncoder();
  const key = await crypto.subtle.importKey("raw", enc.encode(secret), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  const sig = await crypto.subtle.sign("HMAC", key, enc.encode(dataB64));
  const expected = btoa(String.fromCharCode(...new Uint8Array(sig))).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
  if (!timingSafeEq(sigB64, expected)) return null;
  try {
    const pad = dataB64.replace(/-/g, "+").replace(/_/g, "/");
    const json = atob(pad + "=".repeat((4 - (pad.length % 4)) % 4));
    const payload = JSON.parse(json);
    if (!payload.exp || payload.exp < Math.floor(Date.now() / 1000)) return null;
    return payload;
  } catch {
    return null;
  }
}

export function getCookie(request, name) {
  const raw = request.headers.get("Cookie") || "";
  for (const part of raw.split(";")) {
    const idx = part.indexOf("=");
    if (idx === -1) continue;
    const k = part.slice(0, idx).trim();
    if (k === name) return decodeURIComponent(part.slice(idx + 1).trim());
  }
  return null;
}


/** In an order in which every record finds what it belongs to. */
const BACKUP_TABLES = ["bikes", "readings", "rides", "ride_jobs", "ride_expenses", "income_entries", "fuel_logs", "people", "people_money", "vendors", "items",
  "maintenance_bills", "maintenance_items", "documents", "service_schedules", "saved_places", "journeys", "audit_logs", "media_files", "route_traces"];

// ---------- One entry is saved once ----------
// Requests that only change this person's records. They run as one transaction together with
// the note that they were done, so a phone that lost the answer can safely ask again.
/**
 * Where the bike stands: the end of its last trip, or what was said by hand after that.
 * Null when it has moved since without anyone knowing where to, such as by a trip added later.
 */
export function parkedAt(bike, last) {
  const said = safeJsonParse(bike?.parked_json, null), ended = last?.id ? last.end_at || last.start_at : "";
  if (said && said.at >= ended) return { ...said, by: "hand" };
  if (!last?.id || last.end_lat === null || last.end_lat === undefined || last.end_lng === null) return null;
  return { lat: last.end_lat, lng: last.end_lng, at: ended, place: last.end_place || null, note: null, by: "trip" };
}

const LEDGER = /^\/api\/(bikes|fuel|income|expenses|maintenance|documents|services|vendors|items|places|journeys|backup\/restore|rides\/(start|add)|rides\/[^/]+\/(close|stop|jobs|expenses|correct|sync-summary))(\/|$)/;

class Refused extends Error {
  constructor(response) {
    super("refused");
    this.response = response;
  }
}

async function savedBefore(env, keys, path) {
  for (const key of keys) {
    const row = await env.DB.prepare("SELECT response_json, path FROM idempotency_keys WHERE key = ?").bind(key).first();
    if (!row) continue;
    if (row.path && row.path !== path) return errRes("This entry was already saved as something else.", 409);
    const res = jsonRes({ ...safeJsonParse(row.response_json, {}), idempotent_replay: true });
    res.headers.set("X-Idempotent-Replay", "1");
    return res;
  }
  return null;
}

/**
 * Runs a change at most once. It is known by the key of the request and by the id the phone
 * gave the entry itself (client_id): either is enough, because older apps send a new key when
 * they try again. Nothing is kept of a change that was refused.
 */
async function once(request, env, path, run) {
  const text = await request.text();
  let entry = null;
  try {
    entry = text ? JSON.parse(text) : null;
  } catch {
    return errRes("Invalid request.");
  }
  const own = entry?.client_id ?? (path === "/api/rides/start" ? entry?.client_ride_id : null);
  const keys = [...new Set([request.headers.get("X-Idempotency-Key"), own].filter((k) => k).map((k) => String(k).trim().slice(0, 200)))].filter(Boolean);
  // Reading this one never waits, so nothing else can come between the steps of a change.
  const again = { url: request.url, method: request.method, headers: request.headers, json: async () => entry ?? {} };
  const work = async () => {
    const before = await savedBefore(env, keys, path);
    if (before) return before;
    const res = await run(again);
    // A conflict is written down for the person to settle.
    if ((!res.ok && res.status !== 409) || res.headers.has("X-Undo")) throw new Refused(res);
    if (res.ok && keys.length) {
      const body = await res.clone().text();
      await env.DB.batch(keys.map((k) => env.DB.prepare(
        "INSERT OR REPLACE INTO idempotency_keys (key, response_json, status_code, created_at, path) VALUES (?, ?, ?, ?, ?)"
      ).bind(k, body, res.status, nowIso(), path)));
    }
    return res;
  };
  try {
    return await (env.atomic ? env.atomic(work) : work());
  } catch (err) {
    if (err instanceof Refused) return err.response;
    throw err;
  }
}

// ---------- Domain Helpers ----------
async function getLatestReading(env, bikeId) {
  const row = await env.DB.prepare(
    "SELECT * FROM readings WHERE bike_id = ? ORDER BY odo_m DESC, reading_at DESC LIMIT 1"
  ).bind(bikeId).first();
  return row || null;
}

/**
 * Where the odometer should stand now: the last real reading plus the distance
 * of trips measured another way since then. Never used to reject a reading.
 */
async function getCurrentOdoM(env, bike, latest) {
  const base = latest ? latest.odo_m : (bike.virtual_odo_base_m ?? bike.initial_odo_m ?? 0);
  const row = await env.DB.prepare(
    `SELECT COALESCE(SUM(distance_m), 0) AS m FROM rides
     WHERE bike_id = ? AND status != 'open' AND distance_m IS NOT NULL AND distance_source != 'odo' AND start_at >= ?`
  ).bind(bike.id, latest ? latest.reading_at : "").first();
  return base + (row?.m || 0);
}

/** Whether [ride] is part of the distance that is added to the last reading. */
async function countsNow(env, ride) {
  const latest = await getLatestReading(env, ride.bike_id);
  return !latest || ride.start_at >= latest.reading_at;
}
/** Fills without a reading are placed by the distance until then; a trip added or taken away before them moves them. */
const moveFills = (env, bikeId, after, m) => env.DB.prepare(
  "UPDATE fuel_logs SET gps_total_m = MAX(0, gps_total_m + ?) WHERE bike_id = ? AND filled_at > ? AND odo_m IS NULL AND gps_total_m IS NOT NULL"
).bind(m, bikeId, after);
/** The same for what the rider saw in the tank. */
const moveSeen = (env, bikeId, after, m) => env.DB.prepare(
  "UPDATE bikes SET seen_fuel_odo_m = MAX(0, seen_fuel_odo_m + ?) WHERE id = ? AND seen_fuel_at > ?"
).bind(m, bikeId, after);

/** Trips are numbered from 1 each day, in the order they started. */
async function getTripNo(env, ride) {
  const row = await env.DB.prepare(
    "SELECT COUNT(*) AS n FROM rides WHERE bike_id = ? AND business_date = ? AND (start_at < ? OR (start_at = ? AND id <= ?))"
  ).bind(ride.bike_id, ride.business_date, ride.start_at, ride.start_at, ride.id).first();
  return row?.n || 1;
}

/** Petrol price that applied at a moment: the last fill before it. */
function rateAt(logs, bike, iso) {
  let before = null;
  let after = null;
  for (const f of logs) {
    const t = f.filled_at || "";
    if (t <= iso) {
      if (!before || t > before.filled_at) before = f;
    } else if (!after || t < after.filled_at) after = f;
  }
  return before?.rate_paise ?? bike.default_fuel_price_paise ?? after?.rate_paise ?? null;
}

/** What a place is, as far as it has a picture of its own. */
const PLACE_SORTS = {
  station: ["train_station", "transit_station", "subway_station", "bus_station", "light_rail_station", "airport", "bus_stop"], fuel: ["gas_station", "electric_vehicle_charging_station"],
  garage: ["car_repair", "car_dealer", "motorcycle_repair"], health: ["hospital", "doctor", "pharmacy", "clinic"], food: ["restaurant", "cafe", "bakery", "meal_takeaway", "bar", "food"],
  shop: ["shopping_mall", "supermarket", "store", "market"], school: ["school", "university", "college"], money: ["bank", "atm"],
  area: ["locality", "sublocality", "sublocality_level_1", "neighborhood", "administrative_area_level_2", "administrative_area_level_3", "postal_code"], road: ["route", "intersection"],
};
const placeSort = (types) => Object.keys(PLACE_SORTS).find((k) => PLACE_SORTS[k].some((t) => types.includes(t))) || "place";

const REPRICE_BATCH = 500;

/**
 * Recomputes the petrol cost of the trips that a fill at [at] touches: those from it up to the
 * next fill, and before the very first fill also the earlier ones, which borrow its price.
 * Trips are read in batches by their place in time, so no number of them is too many. It runs
 * in the transaction of the fill itself: either all of it is saved or none.
 */
async function repriceRides(env, bikeId, fromDate, at) {
  const bike = await env.DB.prepare("SELECT * FROM bikes WHERE id = ?").bind(bikeId).first();
  if (!bike) return 0;
  const logs = (await env.DB.prepare("SELECT * FROM fuel_logs WHERE bike_id = ? ORDER BY filled_at DESC").bind(bikeId).all()).results || [];
  const others = logs.map((f) => f.filled_at || "").filter((t) => t !== at);
  const next = others.filter((t) => t > at).sort()[0] ?? null;
  const first = !others.some((t) => t < at);
  const mileage = computeFuelAnalytics(bike, logs, null).active_mileage_kmpl;
  let changed = 0;
  const walk = async (where, args) => {
    let after = ["", ""];
    for (;;) {
      const rides = (await env.DB.prepare(
        `SELECT id, start_at, distance_m, mileage_used_kmpl, fuel_price_used_paise FROM rides
         WHERE bike_id = ? AND status != 'open' AND distance_m IS NOT NULL AND ${where}
           AND (start_at > ? OR (start_at = ? AND id > ?)) ORDER BY start_at, id LIMIT ${REPRICE_BATCH}`
      ).bind(bikeId, ...args, after[0], after[0], after[1]).all()).results || [];
      const stmts = [];
      for (const r of rides) {
        const rate = rateAt(logs, bike, r.start_at);
        const kmpl = r.mileage_used_kmpl || mileage;
        if (rate === r.fuel_price_used_paise && (r.mileage_used_kmpl || !kmpl)) continue;
        const f = computeFuelForDistance(r.distance_m, kmpl, rate);
        stmts.push(env.DB.prepare(
          "UPDATE rides SET mileage_used_kmpl = ?, fuel_price_used_paise = ?, est_fuel_ml = ?, est_fuel_cost_paise = ? WHERE id = ?"
        ).bind(kmpl ?? null, rate, f.est_fuel_ml, f.est_fuel_cost_paise, r.id));
      }
      if (stmts.length) await env.DB.batch(stmts);
      changed += stmts.length;
      if (rides.length < REPRICE_BATCH) return;
      after = [rides.at(-1).start_at, rides.at(-1).id];
    }
  };
  await walk("start_at >= ? AND start_at < ?", [first ? "" : at, next ?? "~"]);
  // Trips from before the mileage was known get it now, as far as this fill reaches.
  if (mileage) await walk("COALESCE(mileage_used_kmpl, 0) = 0 AND business_date >= ?", [fromDate]);
  return changed;
}

/**
 * Entries of one kind with the same day, amount and name. Real pairs exist (two tolls on one
 * day), so the person decides. Entries made within ten minutes of each other are the likeliest.
 */
async function lookAlikes(env, bikeId) {
  const KINDS = [
    ["fuel", "fuel_logs", "amount_paise", "pump_name"],
    ["maintenance", "maintenance_bills", "total_paise", "vendor_name"],
    ["expense", "ride_expenses", "amount_paise", "category"],
    ["income", "income_entries", "amount_paise", "source"],
    ["job", "ride_jobs", "net_receipts_paise", "platform"],
  ];
  const groups = [];
  for (const [kind, table, amount, title] of KINDS) {
    const rows = (await env.DB.prepare(
      `SELECT id, business_date AS date, ${amount} AS amount_paise, ${title} AS title, created_at FROM ${table}
       WHERE bike_id = ? AND ${amount} > 0 AND (business_date, ${amount}, LOWER(COALESCE(${title}, ''))) IN (
         SELECT business_date, ${amount}, LOWER(COALESCE(${title}, '')) FROM ${table} WHERE bike_id = ? GROUP BY 1, 2, 3 HAVING COUNT(*) > 1)
       ORDER BY business_date DESC, ${amount}, LOWER(COALESCE(${title}, '')), created_at, id`
    ).bind(bikeId, bikeId).all()).results || [];
    for (const list of Map.groupBy(rows, (r) => `${r.date}|${r.amount_paise}|${String(r.title || "").toLowerCase()}`).values()) {
      const near = list.some((r, i) => i > 0 && Date.parse(r.created_at) - Date.parse(list[i - 1].created_at) < 6e5);
      groups.push({ kind, date: list[0].date, title: list[0].title, amount_paise: list[0].amount_paise, likely: near, extra_paise: list[0].amount_paise * (list.length - 1), entries: list.map(({ id, created_at }) => ({ id, created_at })) });
    }
  }
  return groups.sort((a, b) => Number(b.likely) - Number(a.likely) || b.date.localeCompare(a.date));
}

// A date or month as a range, so the index on the date is used (LIKE cannot).
const during = (prefix) => [prefix, `${prefix}~`];
const DURING = "business_date >= ? AND business_date < ?";

/** Everything spent on and earned with a bike since it was added. */
async function getLifetime(env, bikeId) {
  const one = (module, sql) => env.part(`life:${module}:${bikeId}`, [`${bikeId}|${module}|*`], async () => (await env.DB.prepare(sql).bind(bikeId).first()) || {});
  const [fuel, maint, exp, docs, jobs, income, rides] = await Promise.all([
    one("fuel", "SELECT COALESCE(SUM(amount_paise),0) AS p, COALESCE(SUM(qty_ml),0) AS ml, MIN(business_date) AS d FROM fuel_logs WHERE bike_id = ?"),
    one("bills", "SELECT COALESCE(SUM(total_paise),0) AS p, MIN(business_date) AS d FROM maintenance_bills WHERE bike_id = ?"),
    one("expenses", "SELECT COALESCE(SUM(amount_paise),0) AS p, MIN(business_date) AS d FROM ride_expenses WHERE bike_id = ?"),
    one("documents", "SELECT COALESCE(SUM(cost_paise),0) AS p FROM documents WHERE bike_id = ?"),
    one("jobs", "SELECT COALESCE(SUM(net_receipts_paise),0) AS p, COALESCE(SUM(tolls_paise + parking_paise + other_cost_paise),0) AS c, MIN(business_date) AS d FROM ride_jobs WHERE bike_id = ?"),
    one("income", "SELECT COALESCE(SUM(amount_paise),0) AS p, MIN(business_date) AS d FROM income_entries WHERE bike_id = ?"),
    one("rides", "SELECT COALESCE(SUM(distance_m),0) AS m, COUNT(*) AS n, MIN(business_date) AS d, COALESCE(SUM(gps_distance_m),0) AS gps FROM rides WHERE bike_id = ? AND status != 'open'"),
  ]);
  const other = exp.p + docs.p + jobs.c;
  const spent = fuel.p + maint.p + other;
  const earned = jobs.p + income.p;
  const since = [fuel.d, maint.d, exp.d, jobs.d, income.d, rides.d].filter(Boolean).sort()[0] || null;
  return {
    gps_m: rides.gps,
    lifetime: {
      since,
      fuel_paise: fuel.p, fuel_ml: fuel.ml, maint_paise: maint.p, other_paise: other,
      spent_paise: spent, income_paise: earned, balance_paise: earned - spent,
      distance_m: rides.m, trips: rides.n,
    },
  };
}


/** Trips as lists show them: numbered from 1 each day, without the long route lines. */
function tripRows(rows) {
  const perDay = {};
  for (const r of rows) (perDay[r.business_date] ||= []).push(r);
  return rows.map((r) => {
    const day = perDay[r.business_date];
    const { track_polyline: _track, planned_polyline: _plan, ...rest } = r;
    return { kind: "ride", ...rest, trip_no: day.length - day.indexOf(r), stops: safeJsonParse(r.stops_json, []) };
  });
}

/**
 * One page of the trips of a month, newest first, and the figures of all its days. [after] is
 * where the page before ended, so a page neither repeats nor misses a trip.
 */
async function tripPage(env, bikeId, month, size, after) {
  const deps = [`${bikeId}|rides|${month}`];
  const most = Math.min(500, Math.max(1, Math.round(Number(size)) || 100));
  const days = await env.part(`trip-days:${bikeId}:${month}`, deps, async () => (await env.DB.prepare(
    `SELECT business_date AS date, COUNT(*) AS trips, COALESCE(SUM(distance_m), 0) AS distance_m, COALESCE(SUM(est_fuel_cost_paise), 0) AS fuel_cost_paise
     FROM rides WHERE bike_id = ? AND ${DURING} GROUP BY business_date ORDER BY business_date DESC`
  ).bind(bikeId, ...during(month)).all()).results || []);
  const [date, startAt, id, seen] = String(after || "").split("|");
  const from = id ? "AND (business_date, start_at, id) < (?, ?, ?)" : "";
  const rows = (await env.DB.prepare(
    `SELECT * FROM rides WHERE bike_id = ? AND ${DURING} ${from} ORDER BY business_date DESC, start_at DESC, id DESC LIMIT ${most + 1}`
  ).bind(bikeId, ...during(month), ...(id ? [date, startAt, id] : [])).all()).results || [];
  const more = rows.length > most;
  if (more) rows.pop();
  const of = new Map(days.map((d) => [d.date, d]));
  const before = new Map(id ? [[date, Number(seen) || 0]] : []);
  const groups = [];
  for (const r of rows) {
    const { track_polyline: _track, planned_polyline: _plan, ...rest } = r;
    const n = before.get(r.business_date) || 0;
    const day = of.get(r.business_date);
    before.set(r.business_date, n + 1);
    if (groups.at(-1)?.date !== r.business_date) groups.push({ date: r.business_date, items: [], total_distance_m: day?.distance_m || 0, trips: day?.trips || 0 });
    groups.at(-1).items.push({ kind: "ride", ...rest, trip_no: (day?.trips || 1) - n, stops: safeJsonParse(r.stops_json, []) });
  }
  const last = rows.at(-1);
  const sum = (key) => days.reduce((t, d) => t + d[key], 0);
  return {
    groups, days,
    totals: { trips: sum("trips"), days: days.length, distance_m: sum("distance_m"), fuel_cost_paise: sum("fuel_cost_paise") },
    next: more ? [last.business_date, last.start_at, last.id, before.get(last.business_date)].join("|") : null,
  };
}

/** What a paper cost, on the day it is from. */
const PAPER_DATE = "substr(COALESCE(issue_date, created_at), 1, 10)";
const PAPER_COSTS = `SELECT COALESCE(SUM(cost_paise), 0) AS p FROM documents WHERE bike_id = ? AND ${PAPER_DATE} >= ? AND ${PAPER_DATE} <= ?`;

async function getOpenRide(env, bikeId) {
  return (await env.DB.prepare(
    "SELECT * FROM rides WHERE bike_id = ? AND status = 'open' LIMIT 1"
  ).bind(bikeId).first()) || null;
}

async function upsertVendor(env, name, vendorType = "garage", phone = null, place = null) {
  const cleaned = String(name || "").trim().replace(/\s+/g, " ");
  if (!cleaned) return null;
  const norm = normName(cleaned);
  const ts = nowIso();
  const existing = await env.DB.prepare("SELECT * FROM vendors WHERE normalized_name = ?").bind(norm).first();
  if (existing) {
    await env.DB.prepare(
      "UPDATE vendors SET use_count = use_count + 1, last_used_at = ?, phone = COALESCE(?, phone), place = COALESCE(?, place) WHERE id = ?"
    ).bind(ts, phone || null, place || null, existing.id).run();
    return existing.id;
  }
  const id = uid("vnd");
  await env.DB.prepare(
    "INSERT INTO vendors (id, name, normalized_name, vendor_type, phone, place, use_count, last_used_at, created_at) VALUES (?, ?, ?, ?, ?, ?, 1, ?, ?)"
  ).bind(id, cleaned, norm, vendorType, phone || null, place || null, ts, ts).run();
  return id;
}

async function upsertItem(env, name, category = "part", brand = null, ratePaise = null) {
  const cleaned = String(name || "").trim().replace(/\s+/g, " ");
  if (!cleaned) return null;
  const norm = normName(cleaned);
  const ts = nowIso();
  const existing = await env.DB.prepare("SELECT * FROM items WHERE normalized_name = ?").bind(norm).first();
  if (existing) {
    await env.DB.prepare(
      "UPDATE items SET use_count = use_count + 1, last_used_at = ?, default_brand = COALESCE(?, default_brand), last_rate_paise = COALESCE(?, last_rate_paise) WHERE id = ?"
    ).bind(ts, brand || null, ratePaise !== null ? ratePaise : null, existing.id).run();
    return existing.id;
  }
  const id = uid("itm");
  await env.DB.prepare(
    "INSERT INTO items (id, name, normalized_name, category, default_brand, last_rate_paise, use_count, last_used_at, created_at) VALUES (?, ?, ?, ?, ?, ?, 1, ?, ?)"
  ).bind(id, cleaned, norm, category, brand || null, ratePaise !== null ? ratePaise : null, ts, ts).run();
  return id;
}

async function logAudit(env, entityType, entityId, action, oldObj, newObj, reason = null) {
  await env.DB.prepare(
    "INSERT INTO audit_logs (id, entity_type, entity_id, action, old_json, new_json, reason, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?)"
  ).bind(
    uid("aud"),
    entityType,
    entityId,
    action,
    oldObj ? JSON.stringify(oldObj) : null,
    newObj ? JSON.stringify(newObj) : null,
    reason,
    nowIso()
  ).run();
}

// Compute Full-to-Full mileage cycles + realtime fuel estimate (null-safe for GPS-only bikes)
function computeFuelAnalytics(bike, fuelLogsDesc, latestOdoM) {
  const odoLogs = [...fuelLogsDesc]
    .filter((f) => f.odo_m !== null && f.odo_m !== undefined)
    .sort((a, b) => a.odo_m - b.odo_m || (a.filled_at || "").localeCompare(b.filled_at || ""));

  const cycles = [];
  let prevFull = null;
  let midFuelMl = 0;

  for (const f of odoLogs) {
    if (prevFull) {
      midFuelMl += f.qty_ml;
      if (f.is_full_tank === 1) {
        const distM = f.odo_m - prevFull.odo_m;
        if (distM > 0 && midFuelMl > 0) {
          const kmpl = (distM / 1000) / (midFuelMl / 1000);
          cycles.push({
            start_date: prevFull.business_date,
            end_date: f.business_date,
            start_odo_m: prevFull.odo_m,
            end_odo_m: f.odo_m,
            distance_m: distM,
            fuel_ml: midFuelMl,
            mileage_kmpl: Math.round(kmpl * 100) / 100,
            basis: "odo_full_to_full",
          });
        }
        prevFull = f;
        midFuelMl = 0;
      }
    } else if (f.is_full_tank === 1) {
      prevFull = f;
      midFuelMl = 0;
    }
  }

  // Separate GPS-only full-to-full cycles (only when marked complete coverage, flagged gps_estimate)
  const gpsLogs = [...fuelLogsDesc]
    .filter((f) => (f.odo_m === null || f.odo_m === undefined) && f.gps_total_m !== null && f.gps_total_m !== undefined)
    .sort((a, b) => (a.filled_at || "").localeCompare(b.filled_at || ""));
  const gpsCycles = [];
  let prevGpsFull = null;
  let midGpsFuelMl = 0;
  let gpsCycleComplete = true;
  for (const f of gpsLogs) {
    if (prevGpsFull) {
      midGpsFuelMl += f.qty_ml;
      if (f.est_cycle_coverage && f.est_cycle_coverage !== "complete") {
        gpsCycleComplete = false;
      }
      if (f.is_full_tank === 1) {
        const distM = f.gps_total_m - prevGpsFull.gps_total_m;
        if (gpsCycleComplete && distM > 0 && midGpsFuelMl > 0) {
          const kmpl = (distM / 1000) / (midGpsFuelMl / 1000);
          gpsCycles.push({
            start_date: prevGpsFull.business_date,
            end_date: f.business_date,
            distance_m: distM,
            fuel_ml: midGpsFuelMl,
            mileage_kmpl: Math.round(kmpl * 100) / 100,
            basis: "gps_estimate",
          });
        }
        prevGpsFull = f;
        midGpsFuelMl = 0;
        gpsCycleComplete = f.est_cycle_coverage !== "incomplete";
      }
    } else if (f.is_full_tank === 1) {
      prevGpsFull = f;
      midGpsFuelMl = 0;
      gpsCycleComplete = f.est_cycle_coverage !== "incomplete";
    }
  }

  let totalCycleDistM = 0;
  let totalCycleFuelMl = 0;
  for (const c of cycles) {
    totalCycleDistM += c.distance_m;
    totalCycleFuelMl += c.fuel_ml;
  }
  const measuredMileageKmpl = totalCycleFuelMl > 0
    ? Math.round(((totalCycleDistM / 1000) / (totalCycleFuelMl / 1000)) * 100) / 100
    : null;

  let gpsDistSum = 0;
  let gpsFuelSum = 0;
  for (const c of gpsCycles) {
    gpsDistSum += c.distance_m;
    gpsFuelSum += c.fuel_ml;
  }
  const gpsEstimateKmpl = gpsFuelSum > 0
    ? Math.round(((gpsDistSum / 1000) / (gpsFuelSum / 1000)) * 100) / 100
    : null;

  const lastCycleMileageKmpl = cycles.length > 0
    ? cycles[cycles.length - 1].mileage_kmpl
    : (gpsCycles.length > 0 ? gpsCycles[gpsCycles.length - 1].mileage_kmpl : null);
  const activeMileageKmpl = measuredMileageKmpl || gpsEstimateKmpl || bike.expected_mileage_kmpl || null;
  const mileageBasis = measuredMileageKmpl
    ? "measured_full_to_full"
    : (gpsEstimateKmpl ? "gps_estimate" : (bike.expected_mileage_kmpl ? "owner_estimate" : "none"));

  // Last known fuel price (from latest fuel log or bike default)
  const latestByTime = [...fuelLogsDesc].sort((a, b) => (b.filled_at || "").localeCompare(a.filled_at || ""))[0] || null;
  const activeFuelPricePaise = latestByTime?.rate_paise || bike.default_fuel_price_paise || null;

  // Estimate remaining petrol in tank (only when we have a credible baseline)
  let estFuelMl = null;
  let estBasis = "unknown";
  let estRangeKm = null;
  let estAsOfOdoM = latestOdoM ?? null;
  let needsCheck = false;

  const tankCapMl = bike.tank_capacity_ml || null;
  // Fills without a meter reading sit on the same scale through their estimated position.
  const placed = fuelLogsDesc
    .map((f) => ({ ...f, pos: f.odo_m ?? f.gps_total_m ?? null }))
    .filter((f) => f.pos !== null)
    .sort((a, b) => a.pos - b.pos || (a.filled_at || "").localeCompare(b.filled_at || ""));
  const lastFullLog = [...placed].reverse().find((l) => l.is_full_tank === 1);

  const known = (v) => v !== null && v !== undefined;
  const kmpl = activeMileageKmpl > 0 ? activeMileageKmpl : null;
  // From where the petrol was known: what was driven is taken off and each fill added, in that
  // order. More than a full tank never fits, so what was over is not counted as still there.
  const leftFrom = (startMl, startM, fills) => {
    let ml = startMl, at = startM;
    for (const f of fills) {
      ml = Math.max(0, ml - (kmpl ? Math.max(0, f.pos - at) / kmpl : 0)) + f.qty_ml;
      if (tankCapMl && ml > tankCapMl * 1.15) needsCheck = true;
      if (tankCapMl) ml = Math.min(ml, tankCapMl);
      at = Math.max(at, f.pos);
    }
    return Math.round(ml - (kmpl ? Math.max(0, latestOdoM - at) / kmpl : 0));
  };
  // What the rider saw in the tank counts until it is filled to the top again.
  const seenAt = known(bike.seen_fuel_ml) && known(bike.seen_fuel_odo_m) ? bike.seen_fuel_at || "" : null;
  if (known(latestOdoM) && seenAt !== null && !(lastFullLog && (lastFullLog.filled_at || "") > seenAt)) {
    const since = placed.filter((l) => (l.filled_at || "") > seenAt);
    estFuelMl = leftFrom(bike.seen_fuel_ml, bike.seen_fuel_odo_m, since);
    estBasis = !kmpl ? "no_mileage_yet" : "seen_by_rider";
  } else if (known(latestOdoM) && lastFullLog && tankCapMl) {
    const after = placed.filter((l) => l.pos > lastFullLog.pos || (l.pos === lastFullLog.pos && (l.filled_at || "") > (lastFullLog.filled_at || "")));
    estFuelMl = leftFrom(tankCapMl, lastFullLog.pos, after);
    estBasis = !kmpl ? "no_mileage_yet" : measuredMileageKmpl ? "full_tank_measured" : "full_tank_estimated_mileage";
  } else if (known(latestOdoM) && known(bike.initial_fuel_ml)) {
    estFuelMl = leftFrom(bike.initial_fuel_ml, bike.initial_odo_m || 0, placed);
    estBasis = !kmpl ? "no_mileage_yet" : measuredMileageKmpl ? "initial_fuel_measured" : "initial_fuel_estimated_mileage";
  } else if (known(latestOdoM) && placed.length > 0 && kmpl) {
    // Only part fills so far: count from the first one, as if the tank was empty before it.
    estFuelMl = Math.max(0, leftFrom(0, placed[0].pos, placed));
    estBasis = "part_fills_only";
  }

  if (estFuelMl !== null) {
    if (estFuelMl < 0) needsCheck = true;
    const clampedMl = Math.max(0, tankCapMl ? Math.min(tankCapMl, estFuelMl) : estFuelMl);
    estFuelMl = clampedMl;
    if (activeMileageKmpl && activeMileageKmpl > 0) {
      estRangeKm = Math.round((clampedMl / 1000) * activeMileageKmpl);
    }
  }

  const fuelPercent = (estFuelMl !== null && tankCapMl && tankCapMl > 0)
    ? Math.max(0, Math.min(100, Math.round((estFuelMl / tankCapMl) * 100)))
    : null;

  return {
    cycles,
    gps_cycles: gpsCycles,
    measured_mileage_kmpl: measuredMileageKmpl,
    gps_estimate_mileage_kmpl: gpsEstimateKmpl,
    last_cycle_mileage_kmpl: lastCycleMileageKmpl,
    active_mileage_kmpl: activeMileageKmpl,
    mileage_basis: mileageBasis,
    active_fuel_price_paise: activeFuelPricePaise,
    tank_capacity_ml: tankCapMl,
    estimated_fuel_ml: estFuelMl,
    estimated_fuel_percent: fuelPercent,
    estimated_range_km: estRangeKm,
    estimated_basis: estBasis,
    estimated_as_of_odo_m: estAsOfOdoM,
    needs_fuel_check: needsCheck,
  };
}

function computeFuelForDistance(distanceM, mileageKmpl, fuelPricePaise) {
  if (distanceM === null || distanceM === undefined || distanceM < 0) {
    return { est_fuel_ml: null, est_fuel_cost_paise: null };
  }
  if (!mileageKmpl || mileageKmpl <= 0) {
    return { est_fuel_ml: null, est_fuel_cost_paise: null };
  }
  const exactLitres = (distanceM / 1000) / mileageKmpl;
  const fuelMl = Math.round(exactLitres * 1000);
  const fuelCostPaise = (fuelPricePaise && fuelPricePaise > 0)
    ? Math.round(exactLitres * fuelPricePaise)
    : null;
  return { est_fuel_ml: fuelMl, est_fuel_cost_paise: fuelCostPaise };
}

function computeJobEconomics(input, mileageKmpl, fuelPricePaise) {
  const grossPaise = Math.max(0, Math.round(input.gross_fare_paise || 0));
  const tipsPaise = Math.max(0, Math.round(input.tips_paise || 0));
  const incentivePaise = Math.max(0, Math.round(input.incentive_paise || 0));
  const deductionsPaise = Math.max(0, Math.round(input.deductions_paise || 0));
  const tollsPaise = Math.max(0, Math.round(input.tolls_paise || 0));
  const parkingPaise = Math.max(0, Math.round(input.parking_paise || 0));
  const otherCostPaise = Math.max(0, Math.round(input.other_cost_paise || 0));
  const pickupM = Math.max(0, Math.round(input.pickup_m || 0));
  const paidM = Math.max(0, Math.round(input.paid_m || 0));
  const emptyReturnM = Math.max(0, Math.round(input.empty_return_m || 0));
  const workM = pickupM + paidM + emptyReturnM;

  const netReceiptsPaise = grossPaise + tipsPaise + incentivePaise - deductionsPaise;
  const { est_fuel_ml: estFuelMl, est_fuel_cost_paise: estFuelCostPaise } = computeFuelForDistance(
    workM,
    mileageKmpl,
    fuelPricePaise
  );
  const directCosts = tollsPaise + parkingPaise + otherCostPaise;
  const netEarningsPaise = estFuelCostPaise !== null
    ? (netReceiptsPaise - estFuelCostPaise - directCosts)
    : null;

  return {
    work_m: workM,
    net_receipts_paise: netReceiptsPaise,
    est_fuel_ml: estFuelMl,
    est_fuel_cost_paise: estFuelCostPaise,
    direct_expenses_paise: directCosts,
    net_earnings_paise: netEarningsPaise,
  };
}

export function haversineM(lat1, lng1, lat2, lng2) {
  const R = 6371000;
  const toRad = (d) => (d * Math.PI) / 180;
  const dLat = toRad(lat2 - lat1);
  const dLng = toRad(lng2 - lng1);
  const a = Math.sin(dLat / 2) ** 2 + Math.cos(toRad(lat1)) * Math.cos(toRad(lat2)) * Math.sin(dLng / 2) ** 2;
  return R * 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
}

// ---------- What the rider's own trips teach ----------
const SAME_PLACE_M = 350;
const NEAR_START_M = 700;

/** First point of an encoded route line, or null. */
function firstPoint(line) {
  const out = [];
  let i = 0;
  for (let n = 0; n < 2; n++) {
    let shift = 0, value = 0, b;
    do {
      if (i >= String(line || "").length) return null;
      b = line.charCodeAt(i++) - 63;
      value |= (b & 31) << shift;
      shift += 5;
    } while (b >= 32);
    out.push((value & 1 ? ~(value >> 1) : value >> 1) / 1e5);
  }
  return { lat: out[0], lng: out[1] };
}

const median = (list) => {
  const a = list.filter((v) => v !== null && v !== undefined).sort((x, y) => x - y);
  return a.length ? a[Math.floor((a.length - 1) / 2)] : null;
};

/** Weekday (0 is Sunday) and minute of the day in India. */
function clockOf(iso) {
  const d = new Date(Date.parse(iso) + IST_OFFSET_MS);
  return { day: d.getUTCDay(), minute: d.getUTCHours() * 60 + d.getUTCMinutes() };
}

/** Finished trips of the last half year that have both ends on the map. */
async function pastTrips(env) {
  const since = new Date(Date.now() - 183 * 864e5).toISOString();
  const { results } = await env.DB.prepare(`SELECT id, start_at, start_place, end_place, distance_m, elapsed_sec, moving_sec, idle_sec,
    start_lat, start_lng, end_lat, end_lng, substr(track_polyline, 1, 24) AS head
    FROM rides WHERE status != 'open' AND rider_name IS NULL AND end_lat IS NOT NULL AND distance_m >= 300 AND start_at >= ? ORDER BY start_at DESC LIMIT 800`).bind(since).all();
  return (results || []).flatMap((r) => {
    const from = r.start_lat !== null ? { lat: r.start_lat, lng: r.start_lng } : firstPoint(r.head);
    return from ? [{ ...r, from, to: { lat: r.end_lat, lng: r.end_lng }, ...clockOf(r.start_at) }] : [];
  });
}

const apart = (a, b) => haversineM(a.lat, a.lng, b.lat, b.lng);

/** Places the rider goes to, the usual ones for this weekday and hour first. */
async function learnPlaces(env, { here, at }) {
  const [trips, saved] = await Promise.all([
    pastTrips(env),
    env.DB.prepare("SELECT * FROM saved_places").all().then((r) => r.results || []),
  ]);
  const now = clockOf(at);
  const weekend = (d) => d === 0 || d === 6;
  const places = [];
  for (const t of trips) {
    let p = places.find((x) => apart(x, t.to) <= SAME_PLACE_M);
    if (!p) places.push((p = { ...t.to, trips: [] }));
    p.trips.push(t);
  }
  const out = places.flatMap((p) => {
    if (here && apart(p, here) <= NEAR_START_M) return [];
    const known = saved.find((x) => apart(x, p) <= SAME_PLACE_M);
    const names = {};
    for (const t of p.trips) if (t.end_place) names[t.end_place] = (names[t.end_place] || 0) + 1;
    const label = known?.label || Object.keys(names).sort((a, b) => names[b] - names[a])[0];
    if (!label) return [];
    const fromHere = here ? p.trips.filter((t) => apart(t.from, here) <= NEAR_START_M) : p.trips;
    const gap = (t) => Math.min(Math.abs(t.minute - now.minute), 1440 - Math.abs(t.minute - now.minute));
    const usual = fromHere.filter((t) => gap(t) <= 90 && (t.day === now.day || weekend(t.day) === weekend(now.day)));
    const pick = usual.length >= 2 ? usual : fromHere;
    const times = pick.map((t) => t.elapsed_sec).filter(Boolean).sort((a, b) => a - b);
    return [{
      label, kind: known?.kind || "learned", lat: p.lat, lng: p.lng,
      trips: p.trips.length,
      usual_now: usual.length >= 2,
      same_weekday: usual.filter((t) => t.day === now.day).length,
      usual_minute: median(pick.map((t) => t.minute)),
      usual_sec: median(times),
      quickest_sec: times[0] ?? null,
      slowest_sec: times.at(-1) ?? null,
      usual_m: median(pick.map((t) => t.distance_m)),
      from_here: fromHere.length,
      score: usual.reduce((n, t) => n + (t.day === now.day ? 3 : 1.5), 0) * 10 + p.trips.length,
    }];
  });
  return out.sort((a, b) => b.score - a.score).slice(0, 12).map(({ score: _score, ...p }) => p);
}

/**
 * The ways this vehicle goes again and again, for a trip that nobody started in the app: the
 * last one first, then the usual ones of this time of day, then the others by how often.
 */
async function usualRoutes(env, bikeId, at) {
  const since = new Date(Date.now() - 183 * 864e5).toISOString(), now = clockOf(at);
  const trips = (await env.DB.prepare(`SELECT id, start_at, start_place, end_place, distance_m, start_lat, start_lng, end_lat, end_lng, substr(track_polyline, 1, 24) AS head
    FROM rides WHERE bike_id = ? AND status != 'open' AND rider_name IS NULL AND distance_m >= 300 AND start_at >= ? ORDER BY start_at DESC LIMIT 600`).bind(bikeId, since).all()).results || [];
  const saved = (await env.DB.prepare("SELECT label, kind, lat, lng FROM saved_places").all()).results || [];
  const end = (lat, lng, name) => {
    const at = lat === null || lat === undefined ? null : { lat, lng }, known = at && saved.find((x) => apart(x, at) <= SAME_PLACE_M);
    return { at, name: known?.label || String(name || "").trim() || null, kind: known?.kind || null };
  };
  const same = (a, b) => (a.at && b.at ? apart(a.at, b.at) <= SAME_PLACE_M : !!a.name && a.name.toLowerCase() === b.name?.toLowerCase());
  const routes = [];
  trips.forEach((t, i) => {
    const first = t.start_lat === null ? firstPoint(t.head) : null;
    const from = end(first?.lat ?? t.start_lat, first?.lng ?? t.start_lng, t.start_place), to = end(t.end_lat, t.end_lng, t.end_place);
    let r = routes.find((x) => same(x.from, from) && same(x.to, to) && Math.abs(x.trips[0].distance_m - t.distance_m) <= Math.max(500, x.trips[0].distance_m * 0.25));
    if (!r) {
      // Only ways that can be told apart by their names.
      if (!from.name || !to.name) return;
      routes.push((r = { from, to, last: i === 0, trips: [] }));
    }
    r.trips.push(t);
  });
  const gap = (t) => { const g = Math.abs(clockOf(t.start_at).minute - now.minute); return Math.min(g, 1440 - g); };
  const score = (r) => r.trips.reduce((n, t) => n + (gap(t) <= 90 ? 3 : 1) * (Date.parse(at) - Date.parse(t.start_at) < 30 * 864e5 ? 2 : 1), 0);
  const best = routes.filter((r) => r.last || r.trips.length >= 2).sort((a, b) => b.last - a.last || score(b) - score(a)).slice(0, 6);
  return Promise.all(best.map(async (r) => {
    const m = median(r.trips.map((t) => t.distance_m)), one = r.trips.find((t) => t.distance_m === m);
    const line = (await env.DB.prepare("SELECT track_polyline FROM rides WHERE id = ?").bind(one.id).first())?.track_polyline;
    return { ride_id: one.id, from: r.from.name, from_kind: r.from.kind, to: r.to.name, to_kind: r.to.kind, distance_m: m, trips: r.trips.length, last: r.last, last_date: toIstDateStr(r.trips[0].start_at), track_polyline: line || null };
  }));
}

/** How this trip compares with earlier ones between the same two places. */
async function usualFor(env, ride) {
  const from = ride.start_lat !== null ? { lat: ride.start_lat, lng: ride.start_lng } : firstPoint(ride.track_polyline);
  if (!from || ride.end_lat === null || ride.status === "open") return null;
  const to = { lat: ride.end_lat, lng: ride.end_lng };
  const same = (await pastTrips(env)).filter((t) => t.id !== ride.id && t.elapsed_sec && apart(t.from, from) <= NEAR_START_M && apart(t.to, to) <= NEAR_START_M);
  if (same.length < 3) return null;
  return {
    trips: same.length,
    elapsed_sec: median(same.map((t) => t.elapsed_sec)),
    moving_sec: median(same.map((t) => t.moving_sec)),
    idle_sec: median(same.map(stoodOf)),
    distance_m: median(same.map((t) => t.distance_m)),
  };
}

/** Keeps only the figures the app shows, within sane limits. */
function cleanStats(v) {
  if (!v || typeof v !== "object") return null;
  const speed = (x) => (parseNum(x) === null ? null : Math.min(200, Math.max(0, Math.round(parseNum(x) * 10) / 10)));
  const profile = Array.isArray(v.profile) ? v.profile.slice(0, 80).map(speed).map((x) => x ?? 0) : [];
  return JSON.stringify({ max_kmh: speed(v.max_kmh), slow_kmh: speed(v.slow_kmh), stops: Math.min(999, Math.max(0, Math.round(parseNum(v.stops) || 0))), profile });
}

/** Counted in one step, so requests at the same moment cannot slip past each other. */
export async function checkRateLimit(env, bucketKey, maxRequests, windowSeconds = 60) {
  const now = new Date().toISOString();
  const since = new Date(Date.now() - windowSeconds * 1000).toISOString();
  const { count } = await env.DB.prepare(`INSERT INTO rate_limits (bucket_key, window_start, count) VALUES (?1, ?2, 1)
    ON CONFLICT (bucket_key) DO UPDATE SET count = CASE WHEN window_start < ?3 THEN 1 ELSE count + 1 END,
      window_start = CASE WHEN window_start < ?3 THEN ?2 ELSE window_start END RETURNING count`).bind(bucketKey, now, since).first();
  return { allowed: count <= maxRequests, remaining: Math.max(0, maxRequests - count) };
}

/** What a file really is, whatever it is called. Null when it is nothing that belongs here. */
export function fileKind(buffer) {
  const b = new Uint8Array(buffer.slice(0, 16));
  const text = String.fromCharCode(...b);
  if (b[0] === 0xff && b[1] === 0xd8 && b[2] === 0xff) return ["image/jpeg", "jpg"];
  if (text.startsWith("\x89PNG\r\n\x1a\n")) return ["image/png", "png"];
  if (text.startsWith("RIFF") && text.slice(8, 12) === "WEBP") return ["image/webp", "webp"];
  if (text.startsWith("%PDF-")) return ["application/pdf", "pdf"];
  if (text.slice(4, 8) === "ftyp" && /^(heic|heix|hevc|heif|mif1|msf1)/.test(text.slice(8, 12))) return ["image/heic", "heic"];
  return null;
}

function evaluateDocStatus(doc, today) {
  if (doc.expiry_status === "not_applicable") {
    return { status: "na", days_left: null, label: "Not applicable" };
  }
  if (!doc.expiry_date || doc.expiry_status === "check_date") {
    return { status: "check_date", days_left: null, label: "Verify date" };
  }
  const days = diffDays(today, doc.expiry_date);
  if (days < 0) return { status: "overdue", days_left: days, label: `Expired ${Math.abs(days)}d ago` };
  if (days === 0) return { status: "due", days_left: 0, label: "Expires today" };
  if (days <= 7) return { status: "urgent", days_left: days, label: `Expires in ${days}d` };
  if (days <= 30) return { status: "soon", days_left: days, label: `${days} days left` };
  return { status: "ok", days_left: days, label: `${days} days left` };
}

function evaluateServiceStatus(svc, currentOdoM, today) {
  if (svc.status === "completed") return { status: "completed", days_left: null, km_left: null, label: "Done" };
  if (svc.status === "snoozed" && svc.snoozed_until && svc.snoozed_until > today) {
    return { status: "snoozed", days_left: diffDays(today, svc.snoozed_until), km_left: null, label: "Snoozed" };
  }
  const daysLeft = svc.due_date ? diffDays(today, svc.due_date) : null;
  const hasOdo = currentOdoM !== null && currentOdoM !== undefined;
  const kmLeft = (hasOdo && svc.due_odo_m !== null && svc.due_odo_m !== undefined)
    ? Math.round((svc.due_odo_m - currentOdoM) / 1000)
    : null;
  const warnDays = svc.warn_days_before ?? 7;
  const warnKm = svc.warn_km_before ?? 100;

  let status = "ok";
  if ((daysLeft !== null && daysLeft < 0) || (kmLeft !== null && kmLeft < 0)) {
    status = "overdue";
  } else if (daysLeft === 0 || kmLeft === 0) {
    status = "due";
  } else if ((daysLeft !== null && daysLeft <= warnDays) || (kmLeft !== null && kmLeft <= warnKm)) {
    status = "soon";
  }

  const parts = [];
  if (daysLeft !== null) {
    if (daysLeft < 0) parts.push(`${Math.abs(daysLeft)}d overdue`);
    else if (daysLeft === 0) parts.push("Due today");
    else parts.push(`${daysLeft}d left`);
  }
  if (kmLeft !== null) {
    if (kmLeft < 0) parts.push(`${Math.abs(kmLeft)} km overdue`);
    else if (kmLeft === 0) parts.push("0 km left");
    else parts.push(`${kmLeft} km left`);
  }
  const label = parts.join(" · ") || (!hasOdo && svc.due_odo_m !== null ? "Meter unavailable (km due pending)" : "Schedule not set");
  return { status, days_left: daysLeft, km_left: kmLeft, label };
}

/** Smallest share (0 to 1) of its period that something has left, or null when no period is known. */
function shareLeft(pairs) {
  const known = pairs.filter(([left, every]) => left != null && every > 0).map(([left, every]) => Math.min(1, Math.max(0, left / every)));
  return known.length ? Math.min(...known) : null;
}

/**
 * What comes due in the next thirteen months, so that the phone can remind of it by itself
 * while My Bike is closed. A service counted in kilometres gets the day it is likely reached.
 */
async function buildUpcoming(env) {
  const today = todayIst(), day = (n) => new Date(Date.parse(`${today}T00:00:00Z`) + n * 864e5).toISOString().slice(0, 10), last = day(395), out = [];
  const { results: bikes } = await env.DB.prepare("SELECT * FROM bikes WHERE is_active = 1 ORDER BY created_at ASC").all();
  for (const bike of bikes || []) {
    const { results: papers } = await env.DB.prepare("SELECT id, title, expiry_date FROM documents WHERE bike_id = ? AND is_current = 1 AND expiry_status = 'known' AND expiry_date BETWEEN ? AND ?").bind(bike.id, today, last).all();
    for (const d of papers || []) out.push({ id: d.id, kind: "document", title: d.title, bike_name: bike.name, date: d.expiry_date, about: false });
    const { results: services } = await env.DB.prepare("SELECT * FROM service_schedules WHERE bike_id = ? AND status != 'completed'").bind(bike.id).all();
    if (!services?.length) continue;
    const odoM = await getCurrentOdoM(env, bike, await getLatestReading(env, bike.id));
    const ridden = await env.DB.prepare("SELECT COALESCE(SUM(distance_m), 0) AS m, MIN(business_date) AS since FROM rides WHERE bike_id = ? AND status != 'open' AND business_date >= ?").bind(bike.id, day(-60)).first();
    const perDay = ridden.since ? ridden.m / 1000 / Math.max(7, diffDays(ridden.since, today) + 1) : 0;
    for (const s of services) {
      const ev = evaluateServiceStatus(s, odoM, today);
      const byKm = ev.km_left !== null && ev.km_left >= 0 && perDay >= 1 ? day(Math.min(9999, Math.ceil(ev.km_left / perDay))) : null;
      const date = [s.due_date, byKm].filter(Boolean).sort()[0];
      if (!date || date < today || date > last || (s.status === "snoozed" && s.snoozed_until > date)) continue;
      out.push({ id: s.id, kind: "service", title: s.title, bike_name: bike.name, date, about: date === byKm && date !== s.due_date });
    }
  }
  return out.sort((a, b) => a.date.localeCompare(b.date)).slice(0, 40);
}

/** A trip that nobody started. With `track`, a journey the phone followed by itself, it has its time and way too. */
async function addRide(env, body, track = null) {
  const bike = body.bike_id ? await env.DB.prepare("SELECT * FROM bikes WHERE id = ?").bind(body.bike_id).first() : null;
  if (!bike) return { error: "Bike not found.", status: 404 };
  const m = kmToM(body.distance_km);
  if (!(m >= 50 && m <= 3000e3)) return { error: "Enter how many kilometres it was." };
  // Ridden the same way as an earlier trip: its two ends and its line on the map are known.
  const like = body.same_way_as ? await env.DB.prepare("SELECT start_place, end_place, start_lat, start_lng, end_lat, end_lng, track_polyline FROM rides WHERE id = ? AND bike_id = ?").bind(String(body.same_way_as), bike.id).first() : null;
  const at = body.at ? new Date(body.at) : new Date();
  if (Number.isNaN(at.getTime()) || at.getTime() > Date.now() + 10 * 60e3 || at.getUTCFullYear() < 2000) return { error: "Choose a day that has been." };
  const ts = nowIso(), said = at.toISOString(), start = track || body.client_id?.startsWith?.("meter_") ? said : await beforeClose(env, bike.id, said, toIstDateStr(said), m), id = uid("ride");
  const clientId = body.client_id ? String(body.client_id).trim().slice(0, 100) : null;
  const text = (v) => String(v ?? "").trim().slice(0, 300) || null;
  const logs = (await env.DB.prepare("SELECT * FROM fuel_logs WHERE bike_id = ? ORDER BY filled_at DESC").bind(bike.id).all()).results || [];
  const fa = computeFuelAnalytics(bike, logs, null), rate = rateAt(logs, bike, start);
  const fuel = computeFuelForDistance(m, fa.active_mileage_kmpl, rate);
  const latest = await getLatestReading(env, bike.id);
  const stmts = [env.DB.prepare(`INSERT INTO rides (
      id, bike_id, owner_id, client_ride_id, business_date, ride_purpose, distance_mode, start_at, start_place, end_place, end_time_known,
      distance_m, distance_source, track_state, mileage_used_kmpl, fuel_price_used_paise, mileage_basis, est_fuel_ml, est_fuel_cost_paise,
      status, close_method, stops_json, note, version, created_at, updated_at
    ) VALUES (?, ?, 'owner', ?, ?, ?, 'gps_only', ?, ?, ?, 0, ?, 'manual_review', 'closed', ?, ?, ?, ?, ?, 'closed', 'added_later', '[]', ?, 1, ?, ?)`).bind(
    id, bike.id, clientId, toIstDateStr(start), ["personal", "rapido", "other_work"].includes(body.ride_purpose) ? body.ride_purpose : "personal",
    start, text(body.start_place ?? like?.start_place), text(body.end_place ?? like?.end_place), m, fa.active_mileage_kmpl ?? null, rate, fa.mileage_basis, fuel.est_fuel_ml, fuel.est_fuel_cost_paise,
    text(body.note), ts, ts)];
  // It was ridden before the fills that came after it, so those stand that much further on.
  if (!latest || start >= latest.reading_at) stmts.push(moveFills(env, bike.id, start, m), moveSeen(env, bike.id, start, m));
  if (like) stmts.push(env.DB.prepare("UPDATE rides SET start_lat = ?, start_lng = ?, end_lat = ?, end_lng = ?, track_polyline = ? WHERE id = ?").bind(like.start_lat, like.start_lng, like.end_lat, like.end_lng, like.track_polyline, id));
  if (track) stmts.push(env.DB.prepare(`UPDATE rides SET end_at = ?, end_time_known = 1, start_lat = ?, start_lng = ?, end_lat = ?, end_lng = ?, elapsed_sec = ?, moving_sec = ?,
    track_polyline = ?, gps_distance_m = distance_m, distance_source = 'gps', close_method = 'by_itself' WHERE id = ?`).bind(
    track.end_at, track.start_lat, track.start_lng, track.end_lat, track.end_lng, Math.round((Date.parse(track.end_at) - Date.parse(track.start_at)) / 1000), track.moving_sec, track.track_polyline, id));
  await env.DB.batch(stmts);
  const ride = await env.DB.prepare("SELECT * FROM rides WHERE id = ?").bind(id).first();
  ride.trip_no = await getTripNo(env, ride);
  return { ride, distance_m: m };
}

/** Takes a trip away, with everything that is only about it. */
async function removeRide(env, ride) {
  const rideId = ride.id;
  const chunks = (await env.DB.prepare("SELECT object_key FROM route_traces WHERE ride_id = ?").bind(rideId).all()).results || [];
  for (const c of chunks) await env.MEDIA.delete(c.object_key);
  await env.DB.batch([
    env.DB.prepare("DELETE FROM route_traces WHERE ride_id = ?").bind(rideId),
    env.DB.prepare("DELETE FROM ride_jobs WHERE ride_id = ?").bind(rideId),
    // Money already spent or received stays; it just no longer belongs to a trip.
    env.DB.prepare("UPDATE ride_expenses SET ride_id = NULL WHERE ride_id = ?").bind(rideId),
    env.DB.prepare("UPDATE income_entries SET ride_id = NULL WHERE ride_id = ?").bind(rideId),
    env.DB.prepare("UPDATE fuel_logs SET ride_id = NULL WHERE ride_id = ?").bind(rideId),
    ...endingOf(env.DB, rideId, nowIso()),
    ...(["added_later", "by_itself"].includes(ride.close_method) && await countsNow(env, ride) ? [moveFills(env, ride.bike_id, ride.start_at, -(ride.distance_m || 0)), moveSeen(env, ride.bike_id, ride.start_at, -(ride.distance_m || 0))] : []),
    env.DB.prepare("DELETE FROM rides WHERE id = ?").bind(rideId),
  ]);
  await logAudit(env, "ride", rideId, "delete", { ...ride, track_polyline: undefined, planned_polyline: undefined }, null, "Deleted in app");
}

/** Shorter than this a tank says little about the bike. */
const TANK_SAYS_M = 80000;

/**
 * The newest full tank against the ones before it: { now, usual } when it took clearly more
 * petrol than usual. Two of those before are needed, and it has to be a recent one.
 */
export function mileageDrop(cycles, today) {
  const good = (cycles || []).filter((c) => c.distance_m >= TANK_SAYS_M && c.mileage_kmpl > 5 && c.mileage_kmpl < 150), last = good.at(-1);
  if (good.length < 3 || last !== cycles.at(-1) || diffDays(last.end_date, today) > 45) return null;
  const before = good.slice(0, -1).slice(-6).map((c) => c.mileage_kmpl).sort((a, b) => a - b), mid = before.length >> 1;
  const usual = before.length % 2 ? before[mid] : (before[mid - 1] + before[mid]) / 2;
  return last.mileage_kmpl <= usual * 0.85 ? { now: Math.round(last.mileage_kmpl), usual: Math.round(usual), since: last.end_date } : null;
}

/**
 * Things worth a word that are nobody's appointment. Versions of the app before 3.13 do not know
 * them, so they are not among the alerts.
 */
function signsOf(bike, fuelPaise, month, cycles, today) {
  const out = [], budget = bike.fuel_budget_paise, base = { bike_id: bike.id, bike_name: bike.name };
  if (budget > 0 && fuelPaise >= budget * 0.8) {
    const over = fuelPaise > budget;
    out.push({ ...base, id: `budget_${bike.id}_${month}`, kind: "budget", severity: over ? "error" : "warning", used_paise: fuelPaise, budget_paise: budget });
  }
  const drop = mileageDrop(cycles, today);
  if (drop) out.push({ ...base, id: `mileage_${bike.id}_${drop.since}`, kind: "mileage", severity: "warning", now_kmpl: drop.now, usual_kmpl: drop.usual, since: drop.since });
  return out;
}

async function buildAlerts(env, filterBikeId = null) {
  const today = todayIst();
  const bikesRes = await env.DB.prepare(
    filterBikeId
      ? "SELECT * FROM bikes WHERE id = ? AND is_active = 1"
      : "SELECT * FROM bikes WHERE is_active = 1 ORDER BY created_at ASC"
  ).bind(...(filterBikeId ? [filterBikeId] : [])).all();
  const bikes = bikesRes.results || [];
  const alerts = [];

  for (const bike of bikes) {
    const latest = await getLatestReading(env, bike.id);
    const odoM = await getCurrentOdoM(env, bike, latest);

    // Unclosed ride from previous date
    const openRide = await getOpenRide(env, bike.id);
    if (openRide && openRide.business_date < today) {
      const startLabel = openRide.start_odo_m !== null && openRide.start_odo_m !== undefined
        ? `${(openRide.start_odo_m / 1000).toFixed(1)} km`
        : "GPS mode";
      alerts.push({
        id: `open_${openRide.id}`,
        kind: "open_ride",
        severity: "warning",
        bike_id: bike.id,
        bike_name: bike.name,
        title: "Unclosed ride from previous day",
        subtitle: `${openRide.business_date} ride (${startLabel}) is still open`,
        tab: "home",
        ref_id: openRide.id,
      });
    }

    // Documents
    const docsRes = await env.DB.prepare(
      "SELECT * FROM documents WHERE bike_id = ? AND is_current = 1"
    ).bind(bike.id).all();
    for (const d of (docsRes.results || [])) {
      const ev = evaluateDocStatus(d, today);
      if (["overdue", "due", "urgent", "soon", "check_date"].includes(ev.status)) {
        alerts.push({
          id: `doc_${d.id}`,
          kind: "document",
          severity: ev.status === "overdue" ? "error" : (ev.status === "due" || ev.status === "urgent" ? "warning" : "info"),
          bike_id: bike.id,
          bike_name: bike.name,
          title: `${d.title} (${d.doc_type})`,
          subtitle: ev.label + (d.expiry_date ? ` · Exp ${d.expiry_date}` : ""),
          tab: "more",
          section: "documents",
          ref_id: d.id,
          days_left: ev.days_left,
          life: shareLeft([[ev.days_left, d.issue_date && d.expiry_date ? (Date.parse(d.expiry_date) - Date.parse(d.issue_date)) / 864e5 : null]]),
        });
      }
    }

    // Services
    const svcRes = await env.DB.prepare(
      "SELECT * FROM service_schedules WHERE bike_id = ? AND status != 'completed'"
    ).bind(bike.id).all();
    for (const s of (svcRes.results || [])) {
      const ev = evaluateServiceStatus(s, odoM, today);
      if (["overdue", "due", "soon"].includes(ev.status)) {
        alerts.push({
          id: `svc_${s.id}`,
          kind: "service",
          severity: ev.status === "overdue" ? "error" : (ev.status === "due" ? "warning" : "info"),
          bike_id: bike.id,
          bike_name: bike.name,
          title: s.title,
          subtitle: ev.label,
          tab: "more",
          section: "services",
          ref_id: s.id,
          days_left: ev.days_left,
          km_left: ev.km_left,
          life: shareLeft([[ev.days_left, s.interval_days], [ev.km_left, s.interval_km]]),
        });
      }
    }
  }

  const rank = { error: 0, warning: 1, info: 2 };
  alerts.sort((a, b) => (rank[a.severity] ?? 9) - (rank[b.severity] ?? 9));
  return alerts;
}

// ---------- Encrypted API Integrations Vault (AES-256-GCM) ----------


const DEFAULT_CLAUDE_MODEL = "claude-opus-5-6";
const CLAUDE_MODELS = [
  { id: "claude-opus-5-6", label: "Claude Opus 5.6 (Most accurate)" },
  { id: "claude-sonnet-5-6", label: "Claude Sonnet 5.6 (Half the cost)" },
  { id: "claude-haiku-5-5", label: "Claude Haiku 5.5 (Lowest cost)" },
];

const INTEGRATION_DEFS = {
  anthropic: { label: "Anthropic Claude API", envFallback: "ANTHROPIC_API_KEY", defaultModel: DEFAULT_CLAUDE_MODEL, requiresApkRebuild: false },
  google_routes: { label: "Google Routes API", envFallback: "GOOGLE_ROUTES_API_KEY", defaultModel: null, requiresApkRebuild: false },
  google_places: { label: "Google Places API", envFallback: "GOOGLE_PLACES_API_KEY", defaultModel: null, requiresApkRebuild: false },
  google_geocoding: { label: "Google Geocoding API", envFallback: "GOOGLE_GEOCODING_API_KEY", defaultModel: null, requiresApkRebuild: false },
  // Made of several parts, kept together as one secret. Only the Super Admin's pages ask for them.
  // Live and test keys next to each other: trying something out never cuts off those who pay.
  cashfree: { label: "Cashfree payments", parts: ["client_id", "client_secret", "mode"], mode: "live", defaultModel: null, requiresApkRebuild: false },
  cashfree_test: { label: "Cashfree test payments", parts: ["client_id", "client_secret", "mode"], mode: "sandbox", defaultModel: null, requiresApkRebuild: false },
  cloudflare_analytics: { label: "Cloudflare usage", parts: ["account_id", "token"], defaultModel: null, requiresApkRebuild: false },
  resend: { label: "Resend e-mail", parts: ["token", "from"], optional: ["from"], defaultModel: null, requiresApkRebuild: false },
  anthropic_admin: { label: "Claude costs", parts: ["token", "workspace_id"], optional: ["workspace_id"], defaultModel: null, requiresApkRebuild: false },
};

/** The parts of a secret from a request: {raw, masked} or {error}. */
function readParts(def, body) {
  const v = Object.fromEntries(def.parts.map((k) => [k, String(body[k] ?? "").trim()]));
  if (def.parts.some((k) => !v[k] && !def.optional?.includes(k))) return { error: "Fill in every part." };
  if (Object.values(v).some((x) => x.length > 400 || /[\s"\\]/.test(x))) return { error: "That does not look like a key." };
  if (def.mode && v.mode !== def.mode) return { error: "Choose test or live." };
  if (v.from && !isEmail(v.from)) return { error: "The sender must be an e-mail address." };
  return { raw: JSON.stringify(v), masked: v.mode ? `${v.mode === "live" ? "Live" : "Test"} ${maskApiKey(v.client_id)}` : maskApiKey(v.token) };
}

/** A stored model that is no longer offered falls back to the default. */
function claudeModel(id) {
  return CLAUDE_MODELS.some((m) => m.id === id) ? id : DEFAULT_CLAUDE_MODEL;
}

async function postClaude(apiKey, body) {
  const headers = {
    "Content-Type": "application/json",
    "x-api-key": apiKey,
    "anthropic-version": "2026-10-21",
  };
  // If a safety check declines the request, let the API retry on its own fallback.
  if (body.model !== "claude-haiku-5-5") {
    headers["anthropic-beta"] = "server-side-fallback-2026-07-01";
    body = { ...body, fallbacks: "default" };
  }
  return fetch("https://api.anthropic.com/v1/messages", { method: "POST", headers, body: JSON.stringify(body) });
}

function bytesToB64(bytes) {
  let bin = "";
  const arr = bytes instanceof Uint8Array ? bytes : new Uint8Array(bytes);
  for (let i = 0; i < arr.length; i++) bin += String.fromCharCode(arr[i]);
  return btoa(bin);
}

function b64ToBytes(b64) {
  const bin = atob(b64);
  const out = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
  return out;
}

function maskApiKey(rawKey) {
  const s = String(rawKey || "").trim();
  if (!s) return null;
  if (s.length <= 8) return "••••" + s.slice(-2);
  return `${s.slice(0, 6)}••••${s.slice(-4)}`;
}

async function importMasterKey(env) {
  const raw = env.CREDENTIALS_MASTER_KEY || "";
  if (!raw || raw.length < 16) return null;
  const enc = new TextEncoder();
  const hash = await crypto.subtle.digest("SHA-256", enc.encode(raw));
  return crypto.subtle.importKey("raw", hash, { name: "AES-GCM" }, false, ["encrypt", "decrypt"]);
}

async function encryptSecret(env, plaintext) {
  const key = await importMasterKey(env);
  if (!key) throw new Error("CREDENTIALS_MASTER_KEY is not configured on Worker secrets.");
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const ct = await crypto.subtle.encrypt({ name: "AES-GCM", iv }, key, new TextEncoder().encode(plaintext));
  return { encrypted_key_b64: bytesToB64(ct), iv_b64: bytesToB64(iv) };
}

async function decryptSecret(env, encryptedB64, ivB64) {
  const key = await importMasterKey(env);
  if (!key || !encryptedB64 || !ivB64) return null;
  try {
    const pt = await crypto.subtle.decrypt(
      { name: "AES-GCM", iv: b64ToBytes(ivB64) },
      key,
      b64ToBytes(encryptedB64)
    );
    return new TextDecoder().decode(pt);
  } catch {
    return null;
  }
}

/** The keys are kept with the records of the account that was here first. */
export const withKeys = (env) => ({
  ...env,
  ownerKeys: async () => {
    const owner = await env.DB.prepare("SELECT id FROM users WHERE legacy = 1").first();
    if (!owner) return [];
    const res = await env.USERS.get(env.USERS.idFromName(owner.id)).fetch(new Request("https://bike-api/internal/keys", { headers: { "X-Internal-User": owner.id } }));
    if (!res.ok) throw new Error("The keys could not be read.");
    return res.json();
  },
});

async function getIntegrationRow(env, id) {
  // Everyone else uses the owner's keys, without ever seeing them.
  if (env.ownerKeys) return (await env.ownerKeys()).find((r) => r.id === id) ?? null;
  try {
    return await env.DB.prepare("SELECT * FROM integrations WHERE id = ?").bind(id).first();
  } catch {
    return null;
  }
}

/** With [evenOff] a key that is switched off is read as well. */
export async function getIntegrationSecret(env, id, evenOff = false) {
  const def = INTEGRATION_DEFS[id];
  if (!def) return { key: null, enabled: false, row: null, source: "none" };
  const row = await getIntegrationRow(env, id);
  if (row && row.enabled === 0 && !evenOff) return { key: null, enabled: false, row, source: "disabled" };
  if (row && row.encrypted_key_b64 && row.iv_b64) {
    const dec = await decryptSecret(env, row.encrypted_key_b64, row.iv_b64);
    if (dec) return { key: dec, enabled: row.enabled !== 0, row, source: "vault" };
  }
  const envKey = def.envFallback && env[def.envFallback];
  if (envKey && String(envKey).trim().length > 0) {
    return { key: String(envKey).trim(), enabled: true, row, source: "env" };
  }
  return { key: null, enabled: row ? row.enabled === 1 : true, row, source: "none" };
}

/** The account layer checks the code or PIN and says so in this header. */
function hasStepUp(request) {
  return request.headers.get("X-Internal-Step-Up") === "1";
}
function needStepUp() {
  return errRes("Confirm that it is you first.", 403, { needs_step_up: true });
}

function validateKeyFormat(id, rawKey) {
  const k = String(rawKey || "").trim();
  if (k.length < 12) return "API key is too short.";
  if (id === "anthropic" && !k.startsWith("sk-ant-") && !k.startsWith("sk-")) {
    return "Anthropic API key should start with sk-ant-";
  }
  if (id.startsWith("google_") && !k.startsWith("AIza") && k.length < 20) {
    return "Google API key format looks invalid (usually starts with AIza).";
  }
  return null;
}

async function probeIntegrationKey(id, apiKey, modelId) {
  if (!apiKey) return { ok: false, status: "not_configured", error: "No API key configured." };
  try {
    if (id === "anthropic") {
      const resp = await postClaude(apiKey, {
        model: claudeModel(modelId),
        max_tokens: 256,
        output_config: { effort: "low" },
        messages: [{ role: "user", content: "Reply OK" }],
      });
      if (resp.ok) return { ok: true, status: "connected", error: null };
      const detail = (await resp.json().catch(() => null))?.error?.message;
      if (resp.status === 401) return { ok: false, status: "invalid", error: "Claude did not accept this API key." };
      return { ok: false, status: "error", error: `Claude: ${String(detail || `HTTP ${resp.status}`).slice(0, 160)}` };
    }
    if (id === "google_routes") {
      const resp = await fetch("https://routes.googleapis.com/directions/v2:computeRoutes", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "X-Goog-Api-Key": apiKey,
          "X-Goog-FieldMask": "routes.distanceMeters",
        },
        body: JSON.stringify({
          origin: { location: { latLng: { latitude: 19.076, longitude: 72.8777 } } },
          destination: { location: { latLng: { latitude: 19.08, longitude: 72.88 } } },
          travelMode: "TWO_WHEELER",
        }),
      });
      if (resp.ok) return { ok: true, status: "connected", error: null };
      return { ok: false, status: resp.status === 403 || resp.status === 400 ? "invalid" : "error", error: `Routes API returned HTTP ${resp.status}. Check key restrictions & billing.` };
    }
    if (id === "google_geocoding") {
      const resp = await fetch(`https://maps.googleapis.com/maps/api/geocode/json?address=Pune&key=${encodeURIComponent(apiKey)}`);
      const d = await resp.json().catch(() => ({}));
      if (resp.ok && d.status !== "REQUEST_DENIED") return { ok: true, status: "connected", error: null };
      return { ok: false, status: "invalid", error: d.error_message || `Geocoding denied (${d.status || resp.status}).` };
    }
    if (id === "google_places") {
      const resp = await fetch("https://places.googleapis.com/v1/places:searchText", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "X-Goog-Api-Key": apiKey,
          "X-Goog-FieldMask": "places.displayName",
        },
        body: JSON.stringify({ textQuery: "petrol pump", maxResultCount: 1 }),
      });
      if (resp.ok) return { ok: true, status: "connected", error: null };
      return { ok: false, status: resp.status === 403 ? "invalid" : "error", error: `Places API returned HTTP ${resp.status}.` };
    }
    if (id === "resend") return await checkResend(apiKey);
    if (INTEGRATION_DEFS[id]?.parts) {
      const c = safeJsonParse(apiKey, {});
      const [resp, name] = id.startsWith("cashfree")
        // Asks for something that is not there: with good keys the answer is "not found".
        ? [await fetch(`https://${c.mode === "live" ? "api" : "sandbox"}.cashfree.com/pg/subscriptions/my-bike-check`, { headers: { "x-api-version": "2026-01-01", "x-client-id": c.client_id, "x-client-secret": c.client_secret } }), "Cashfree"]
        : id === "cloudflare_analytics"
          ? [await fetch("https://api.cloudflare.com/client/v4/graphql", { method: "POST", headers: { Authorization: `Bearer ${c.token}`, "Content-Type": "application/json" }, body: JSON.stringify({ query: `{ viewer { accounts(filter: { accountTag: "${c.account_id.replace(/[^0-9a-f]/gi, "")}" }) { workersInvocationsAdaptive(limit: 1, filter: { date_geq: "${todayIst()}" }) { sum { requests } } } } }` }) }), "Cloudflare"]
          : [await fetch(`https://api.anthropic.com/v1/organizations/analytics/cost?starting_at=${todayIst().slice(0, 7)}-01T00:00:00Z&limit=1`, { headers: { "x-api-key": c.token, "anthropic-version": "2026-10-21", "anthropic-beta": "analytics-usage-cost-2026-08-24" } }), "Claude"];
      const wrong = id === "cloudflare_analytics" ? !(await resp.json().catch(() => null))?.data?.viewer?.accounts?.length : id.startsWith("cashfree") ? ![200, 400, 404].includes(resp.status) : !resp.ok;
      return wrong ? { ok: false, status: "invalid", error: `${name} did not accept this (HTTP ${resp.status}).` } : { ok: true, status: "connected", error: null };
    }
    return { ok: false, status: "error", error: "Unknown integration." };
  } catch (e) {
    return { ok: false, status: "error", error: `Connection test failed: ${String(e?.message || e).slice(0, 100)}` };
  }
}

/** Languages an analysis can be written in. */
const LANGUAGES = new Set(["English", "Marathi", "Hindi", "Gujarati", "Kannada", "Telugu", "Tamil", "Malayalam", "Bengali", "Punjabi", "Odia", "Urdu"]);

// ---------- AI Helpers (Claude API + Local Fallback) ----------
/** Questions, bills and voice notes a day for each person who uses the owner's key. */
const GUEST_DAILY_AI = 30;

export async function getAiQuota(env) {
  const today = todayIst();
  const month = today.slice(0, 7);
  const resolved = await getIntegrationSecret(env, "anthropic");
  const row = resolved.row;
  const limitRow = await env.DB.prepare("SELECT value FROM app_config WHERE key = 'ai_daily_limit'").first();
  const dateRow = await env.DB.prepare("SELECT value FROM app_config WHERE key = 'ai_used_date'").first();
  const usedRow = await env.DB.prepare("SELECT value FROM app_config WHERE key = 'ai_used_today'").first();
  // The owner pays, so the owner is not held back; every other person has a share per day.
  const share = env.limits?.ai_per_user_day ?? GUEST_DAILY_AI;
  const limit = env.ownerKeys ? share : Number(limitRow?.value || 500);
  const used = dateRow?.value === today ? Number(usedRow?.value || 0) : 0;
  const monthlyLimit = env.ownerKeys ? share * 31 : row?.monthly_limit ?? 500;
  const monthlyUsed = env.ownerKeys
    ? (await env.DB.prepare("SELECT COUNT(*) AS n FROM ai_usage_logs WHERE month = ?").bind(month).first()).n
    : (row?.usage_month === month) ? (row?.used_this_month ?? 0) : 0;
  return {
    limit,
    used,
    today,
    month,
    monthly_limit: monthlyLimit,
    used_this_month: monthlyUsed,
    enabled: resolved.enabled,
    model_id: claudeModel(row?.model_id || env.CLAUDE_MODEL),
    available_models: CLAUDE_MODELS,
    claude_configured: !!(resolved.key && resolved.enabled),
    ...(env.ownerKeys ? {} : {
      key_source: resolved.source,
      masked_key: row?.masked_key || (env.ANTHROPIC_API_KEY ? maskApiKey(env.ANTHROPIC_API_KEY) : null),
    }),
  };
}

export async function bumpAiQuota(env, today, prevUsed, feature = "ocr", modelId = null, ok = true) {
  const ts = nowIso();
  const month = today.slice(0, 7);
  const stmts = [
    env.DB.prepare("INSERT OR REPLACE INTO app_config (key, value, updated_at) VALUES ('ai_used_date', ?, ?)").bind(today, ts),
    env.DB.prepare("INSERT OR REPLACE INTO app_config (key, value, updated_at) VALUES ('ai_used_today', ?, ?)").bind(String(prevUsed + 1), ts),
  ];
  try {
    stmts.push(
      env.DB.prepare("INSERT INTO ai_usage_logs (id, month, feature, model_id, status, est_input_tokens, est_output_tokens, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?)")
        .bind(uid("aiu"), month, feature, modelId, ok ? "ok" : "error", ...(env.tokens ?? [0, 0]), ts)
    );
    stmts.push(
      env.DB.prepare(`UPDATE integrations SET
        used_this_month = CASE WHEN usage_month = ? THEN used_this_month + 1 ELSE 1 END,
        usage_month = ?, updated_at = ?
        WHERE id = 'anthropic'`).bind(month, month, ts)
    );
  } catch { /* ignore if migration 0003 not yet applied */ }
  await env.DB.batch(stmts);
}

/** One request to Claude with the saved key. Returns the whole answer. */
export async function askClaude(env, body) {
  const resolved = await getIntegrationSecret(env, "anthropic");
  if (!resolved.key || !resolved.enabled) {
    throw new Error("Claude API is disabled or not configured.");
  }
  const model = claudeModel(resolved.row?.model_id || env.CLAUDE_MODEL);
  const res = await postClaude(resolved.key, { model, ...body });
  const data = await res.json().catch(() => null);
  if (!res.ok || !data) throw new ClaudeError(res.status, String(data?.error?.message || "").slice(0, 180));
  // Counted by the model that answered: a declined request may have gone to another one.
  countClaude(env.meter, { ...data, model: data.model || model });
  env.tokens = [Number(data.usage?.input_tokens || 0) + (env.tokens?.[0] || 0), Number(data.usage?.output_tokens || 0) + (env.tokens?.[1] || 0)];
  return { ...data, model };
}

async function callClaude(env, messages, systemPrompt, { schema = null, effort = "low", maxTokens = 6000 } = {}) {
  const data = await askClaude(env, {
    max_tokens: maxTokens,
    system: systemPrompt,
    messages,
    output_config: {
      effort,
      ...(schema ? { format: { type: "json_schema", schema } } : {}),
    },
  });
  // Only a normal end carries a complete, schema-valid answer.
  if (data.stop_reason !== "end_turn") return { text: "", model: data.model };
  const text = (data.content || []).filter((c) => c.type === "text").map((c) => c.text).join("\n").trim();
  return { text, model: data.model };
}

export class ClaudeError extends Error {
  constructor(status, detail) {
    super(`Claude API HTTP ${status}: ${detail}`);
    this.status = status;
    this.userMessage = status === 401
      ? "Claude did not accept the saved API key. Add it again in Profile > API keys."
      : status === 429 || status === 529
        ? "Claude is busy right now. Try again in a minute."
        : `Claude could not answer. ${detail}`.trim();
  }
}

const orNull = (type) => ({ type: [type, "null"] });
function objectSchema(properties) {
  return { type: "object", properties, required: Object.keys(properties), additionalProperties: false };
}
const BILL_ITEMS = {
  type: "array",
  items: objectSchema({ item_name: { type: "string" }, qty: { type: "number" }, unit_rate: { type: "number" } }),
};
/** What each kind of photo is read for. */
const OCR_TASKS = {
  meter: {
    prompt: "This is a motorcycle dashboard. Read only the TOTAL odometer (ODO) in kilometres, never TRIP A/B, speed or clock. Use null if it is not clearly readable.",
    schema: objectSchema({ odo_km: orNull("number") }),
  },
  pump: {
    prompt: "This is an Indian petrol pump display. Read the sale amount in rupees, the litres and the rate per litre. Use null for anything not clearly readable.",
    schema: objectSchema({ amount: orNull("number"), qty_l: orNull("number"), rate: orNull("number") }),
  },
  receipt: {
    prompt: "This is an Indian petrol receipt. Read the pump name, date (YYYY-MM-DD), bill number, litres, rate per litre and amount in rupees. Use null for anything not clearly readable.",
    schema: objectSchema({
      vendor_name: orNull("string"), date: orNull("string"), bill_number: orNull("string"),
      qty_l: orNull("number"), rate: orNull("number"), amount: orNull("number"),
    }),
  },
  maintenance_bill: {
    prompt: "This is an Indian motorcycle garage or spare parts bill, possibly handwritten in English, Hindi or Marathi. Read the garage name, date (YYYY-MM-DD), bill number, labour, discount, total, and every part with its quantity and rate per unit in rupees. Write part names in English. Use null for anything not clearly readable.",
    schema: objectSchema({
      vendor_name: orNull("string"), date: orNull("string"), bill_number: orNull("string"),
      labour: orNull("number"), discount: orNull("number"), total: orNull("number"), items: BILL_ITEMS,
    }),
  },
  any_bill: {
    prompt: "This is a photo of something a motorcycle owner paid for in India: a petrol pump display or receipt, a garage or spare parts bill (possibly handwritten in English, Hindi or Marathi), or another expense such as parking, toll or washing. Decide the kind and read it. For petrol fill qty_l and rate. For a garage bill list every part with quantity and rate per unit, and labour separately. Write part names in English. Dates are YYYY-MM-DD, money is rupees. Use null, or an empty list, for anything not clearly readable.",
    schema: objectSchema({
      kind: { type: "string", enum: ["fuel", "maintenance", "expense"] },
      vendor_name: orNull("string"), date: orNull("string"), bill_number: orNull("string"),
      qty_l: orNull("number"), rate: orNull("number"), amount: orNull("number"),
      labour: orNull("number"), discount: orNull("number"), items: BILL_ITEMS,
    }),
  },
  document: {
    prompt: "This is an Indian vehicle document, as a photo or a PDF, possibly of several pages. Read its type, a short title, document number, vehicle number, issuer, dates (YYYY-MM-DD) and the total paid in rupees. Indian papers write the day first: 05/04/2027 is 2027-04-05. expiry_date is the last day it is valid: on a pollution certificate (PUC) \"valid upto\", on an insurance policy the end of the period of insurance, on a registration certificate \"regn/fitness valid upto\", on a driving licence the validity for two-wheelers. The PUC number is the certificate number. Use null for anything not clearly readable.",
    schema: objectSchema({
      doc_type: { type: "string", enum: ["RC", "PUC", "INSURANCE", "LICENSE", "INVOICE", "WARRANTY", "OTHER"] },
      title: orNull("string"), doc_number: orNull("string"), vehicle_number: orNull("string"),
      issuer: orNull("string"), issue_date: orNull("string"), valid_from: orNull("string"),
      expiry_date: orNull("string"), cost: orNull("number"),
    }),
  },
};
const VOICE_SCHEMA = objectSchema({
  intent: { type: "string", enum: ["refuel", "ride_start", "ride_close", "stop", "maintenance", "income", "expense", "note"] },
  place: orNull("string"), qty_l: orNull("number"), rate: orNull("number"), amount: orNull("number"),
  odo_km: orNull("number"), is_full_tank: orNull("boolean"), item_name: orNull("string"),
  vendor_name: orNull("string"), note: orNull("string"),
});

function extractJsonObject(text) {
  const match = text.match(/\{[\s\S]*\}/);
  if (!match) return null;
  try { return JSON.parse(match[0]); } catch { return null; }
}

// Smart local Marathi/Hindi/English voice transcript parser (works even without Claude API key!)
function parseVoiceLocally(rawText) {
  const text = toAsciiDigits(String(rawText || "")).trim();
  const lower = text.toLowerCase();
  const result = {
    intent: "note",
    transcript: rawText,
    place: null,
    qty_l: null,
    rate: null,
    amount: null,
    odo_km: null,
    is_full_tank: null,
    item_name: null,
    vendor_name: null,
    note: rawText,
    source: "local_parser",
  };

  // Marathi spoken fractions
  let norm = lower
    .replace(/अडीच|अडिच|adhich/g, "2.5")
    .replace(/दीड|दिड|deed/g, "1.5")
    .replace(/पावणे\s*दोन/g, "1.75")
    .replace(/अर्धा|अर्धे|aadha/g, "0.5")
    .replace(/साडे\s*(\d+)/g, (_, n) => `${Number(n) + 0.5}`);

  const isFuel = /पेट्रोल|petrol|fuel|डिझेल|diesel|लिटर|liter|litre|\bl\b|पंप|pump|फुल\s*टँक|full\s*tank/.test(norm);
  const isMaint = /पार्ट|part|बदला|change|ऑईल|oil|टायर|tyre|बल्ब|bulb|ब्रेक|brake|चैन|chain|सर्व्हिस|service|बिल|bill|गॅरेज|garage/.test(norm);
  const isClose = /बंद|close|stop|घरी\s*आलो|पोहोचलो|end/.test(norm);
  const isStart = /सुरू|start|निघालो|open/.test(norm);

  const isIncome = /कमाई|कमावले|भाडे\s*मिळाले|मिळाले|income|earned|earning|received/.test(norm);
  const isExpense = /पार्किंग|parking|टोल|toll|धुलाई|wash/.test(norm);

  if (isIncome) result.intent = "income";
  else if (isFuel) result.intent = "refuel";
  else if (isExpense) result.intent = "expense";
  else if (isMaint) result.intent = "maintenance";
  else if (isClose) result.intent = "ride_close";
  else if (isStart) result.intent = "ride_start";

  if (/फुल\s*टँक|पूर्ण\s*टाकी|full\s*tank|full\s*bhar/.test(norm)) result.is_full_tank = true;

  const qtyMatch = norm.match(/(\d+(?:\.\d+)?)\s*(?:लिटर|liter|litre|ltr|l\b)/);
  if (qtyMatch) result.qty_l = Number(qtyMatch[1]);

  const rateMatch = norm.match(/(?:दर|rate|भाव|@)\s*(?:₹|रुपये|rs\.?)?\s*(\d+(?:\.\d+)?)/) ||
    norm.match(/(\d+(?:\.\d+)?)\s*(?:रुपये|rs\.?|\/l)?\s*(?:दर|rate|भाव)/);
  if (rateMatch) result.rate = Number(rateMatch[1]);

  const amtMatch = norm.match(/(?:रुपये|₹|rs\.?|amount|रक्कम|एकूण|total)\s*(\d+(?:\.\d+)?)/) ||
    norm.match(/(\d+(?:\.\d+)?)\s*(?:रुपये|रुपयांचं|रुपयांचे|rs\b|rupees)/);
  if (amtMatch && (!rateMatch || Number(amtMatch[1]) !== result.rate)) {
    result.amount = Number(amtMatch[1]);
  }

  const odoMatch = norm.match(/(?:मीटर|meter|odo|ओडो|किमी|km)\s*(\d+(?:\.\d+)?)/) ||
    norm.match(/(\d+(?:\.\d+)?)\s*(?:किमी|km|किलोमीटर)/);
  if (odoMatch) result.odo_km = Number(odoMatch[1]);

  // Place hint: "कल्याणला ..." / "पुण्याला ..." / "to Pune"
  const placeMr = text.match(/([ऀ-ॿA-Za-z]+)(?:ला|मध्ये|जवळ|वरून)/);
  if (placeMr && !/पेट्रोल|रुपय|लिटर|मीटर|गाडी|बाईक/.test(placeMr[1])) {
    result.place = placeMr[1];
  } else {
    const placeEn = text.match(/(?:to|at|from|in)\s+([A-Za-z][A-Za-z\s]{1,20})/i);
    if (placeEn) result.place = placeEn[1].trim();
  }

  if (result.qty_l && result.rate && !result.amount) {
    result.amount = Math.round(result.qty_l * result.rate * 100) / 100;
  }
  return result;
}

// ---------- Requests of one signed-in person, inside their own database ----------
export async function handleUserRequest(request, env) {
  const path = new URL(request.url).pathname;
  if (!["POST", "PUT", "PATCH"].includes(request.method.toUpperCase()) || !LEDGER.test(path)) return respond(request, env);
  try {
    return await once(request, env, path, (again) => respond(again, env, true));
  } catch (err) {
    return failed(path, request.method, err);
  }
}

function failed(path, method, err) {
  if (err instanceof ClaudeError) {
    logEvent("claude_error", { path, status: err.status });
    return errRes(err.userMessage, 502);
  }
  if (err instanceof SyntaxError) return errRes("Invalid request.");
  if (err instanceof RangeError && err.message === "too large") return errRes("That is too large.", 413);
  logEvent("worker_error", { path, method, error: String(err?.message || err).slice(0, 160) });
  return errRes("Internal server error. Please try again.", 500);
}

/** [strict]: a failure is passed on, so that nothing of the change is kept. */
async function respond(request, env, strict = false) {
    const url = new URL(request.url);
    const path = url.pathname;
    const method = request.method.toUpperCase();
    // Keeps parts of an answer until the records they come from change (user_data.js).
    env.part ??= (_name, _deps, make) => make();

    try {
      if (path === "/api/sufi" || path.startsWith("/api/sufi/")) return await handleSufi(request, env, path, method);
      if ((env.ownerKeys || env.admin === false) && (path.startsWith("/api/integrations") || path === "/api/ai/settings")) {
        return errRes("Only the owner of My Bike can see or change API keys.", 403);
      }

      // ---------- Search over everything recorded ----------
      if (path === "/api/search" && method === "GET") {
        const bikeId = url.searchParams.get("bike_id") || "";
        const text = toAsciiDigits(url.searchParams.get("q") || "").trim().toLowerCase().slice(0, 60);
        if (!text) return jsonRes({ ok: true, results: [] });
        const like = `%${text.replace(/[\\%_]/g, (c) => `\\${c}`)}%`;
        const find = async (sql, fields) => {
          const where = fields.map((f) => `LOWER(COALESCE(${f}, '')) LIKE ? ESCAPE '\\'`).join(" OR ");
          const res = await env.DB.prepare(sql.replace("{match}", `(${where})`)).bind(bikeId, ...fields.map(() => like)).all();
          return res.results || [];
        };
        const [rides, fuel, bills, exps, income, docs, svcs] = await Promise.all([
          find("SELECT * FROM rides WHERE bike_id = ? AND {match} ORDER BY start_at DESC LIMIT 12", ["start_place", "end_place", "note", "business_date", "ride_purpose", "stops_json"]),
          find("SELECT * FROM fuel_logs WHERE bike_id = ? AND {match} ORDER BY filled_at DESC LIMIT 8", ["pump_name", "place", "note", "business_date", "CAST(amount_paise / 100 AS TEXT)"]),
          find(`SELECT b.*, (SELECT GROUP_CONCAT(item_name, ', ') FROM maintenance_items WHERE bill_id = b.id) AS item_names
                FROM maintenance_bills b WHERE b.bike_id = ? AND {match} ORDER BY b.business_date DESC LIMIT 8`,
            ["b.vendor_name", "b.note", "b.business_date", "(SELECT GROUP_CONCAT(item_name, ' ') FROM maintenance_items WHERE bill_id = b.id)", "CAST(b.total_paise / 100 AS TEXT)"]),
          find("SELECT * FROM ride_expenses WHERE bike_id = ? AND {match} ORDER BY business_date DESC LIMIT 8", ["category", "note", "business_date", "CAST(amount_paise / 100 AS TEXT)"]),
          find("SELECT * FROM income_entries WHERE bike_id = ? AND {match} ORDER BY received_at DESC LIMIT 8", ["source", "note", "business_date", "CAST(amount_paise / 100 AS TEXT)"]),
          find("SELECT * FROM documents WHERE bike_id = ? AND is_current = 1 AND {match} LIMIT 8", ["title", "doc_type", "issuer", "note"]),
          find("SELECT * FROM service_schedules WHERE bike_id = ? AND status != 'completed' AND {match} LIMIT 8", ["title", "note"]),
        ]);
        const results = [
          ...await Promise.all(rides.map(async (r) => ({
            kind: "ride", id: r.id, date: r.business_date, trip_no: await getTripNo(env, r), distance_m: r.distance_m,
            title: [r.start_place, r.end_place].filter(Boolean).join(" → ") || "Trip",
          }))),
          ...fuel.map((f) => ({ kind: "fuel", id: f.id, date: f.business_date, title: f.pump_name || "Petrol", amount_paise: f.amount_paise })),
          ...bills.map((b) => ({ kind: "maintenance", id: b.id, date: b.business_date, title: b.vendor_name || "Maintenance", detail: b.item_names, amount_paise: b.total_paise })),
          ...exps.map((e) => ({ kind: "expense", id: e.id, date: e.business_date, title: e.category, detail: e.note, amount_paise: e.amount_paise })),
          ...income.map((i) => ({ kind: "income", id: i.id, date: i.business_date, title: i.source, detail: i.note, amount_paise: i.amount_paise })),
          ...docs.map((d) => ({ kind: "document", id: d.id, date: d.expiry_date, title: d.title, detail: d.doc_type })),
          ...svcs.map((v) => ({ kind: "service", id: v.id, date: v.due_date, title: v.title })),
        ];
        return jsonRes({ ok: true, results });
      }

      // ---------- Private R2 Media ----------
      if (path === "/api/media/upload" && method === "POST") {
        const ct = request.headers.get("Content-Type") || "";
        let fileBuf, mimeType = "image/jpeg", category = "other", bikeId = null, uploadId = null;
        if (ct.includes("multipart/form-data")) {
          const form = await request.formData();
          const file = form.get("file");
          if (!file || typeof file === "string") return errRes("No file received.");
          mimeType = file.type || "image/jpeg";
          category = String(form.get("category") || "other");
          bikeId = form.get("bike_id") ? String(form.get("bike_id")) : null;
          uploadId = form.get("upload_id");
          fileBuf = await file.arrayBuffer();
        } else {
          const body = await request.json();
          if (!body.data_base64) return errRes("File data is empty.");
          mimeType = body.mime_type || "image/jpeg";
          category = body.category || "other";
          bikeId = body.bike_id || null;
          uploadId = body.upload_id;
          const b64 = body.data_base64.includes(",") ? body.data_base64.split(",")[1] : body.data_base64;
          const bin = atob(b64);
          const arr = new Uint8Array(bin.length);
          for (let i = 0; i < bin.length; i++) arr[i] = bin.charCodeAt(i);
          fileBuf = arr.buffer;
        }
        if (fileBuf.byteLength > MAX_MEDIA_BYTES) return errRes("File must be smaller than 10 MB.", 413);
        if (!fileBuf.byteLength) return errRes("File data is empty.");
        const kind = fileKind(fileBuf);
        if (!kind) return errRes("Only photos and PDF files can be saved.", 415);
        const ext = kind[1];
        mimeType = kind[0];
        const safeCat = category.replace(/[^a-z_]/gi, "").toLowerCase() || "other";
        // A photo sent again after a lost answer replaces itself.
        const id = /^[0-9a-f-]{36}$/i.test(uploadId || "") ? String(uploadId).toLowerCase() : crypto.randomUUID();
        const key = `${safeCat}/${id}.${ext}`;
        await env.MEDIA.put(key, fileBuf, { httpMetadata: { contentType: mimeType } });
        await env.DB.prepare(
          "INSERT OR REPLACE INTO media_files (key, bike_id, category, mime_type, size_bytes, created_at) VALUES (?, ?, ?, ?, ?, ?)"
        ).bind(key, bikeId, safeCat, mimeType, fileBuf.byteLength, nowIso()).run();
        return jsonRes({ ok: true, key, mime_type: mimeType, size_bytes: fileBuf.byteLength }, 201);
      }

      if (path.startsWith("/api/media/") && method === "GET") {
        const key = decodeURIComponent(path.slice("/api/media/".length));
        if (!key || key.includes("..")) return errRes("Invalid file key.", 400);
        const obj = await env.MEDIA.get(key);
        if (!obj) return errRes("File not found.", 404);
        const headers = new Headers();
        obj.writeHttpMetadata(headers);
        headers.set("Cache-Control", "private, max-age=3600");
        headers.set("X-Content-Type-Options", "nosniff");
        // Opened by itself it can neither run nor load anything.
        headers.set("Content-Security-Policy", "default-src 'none'; img-src 'self'; style-src 'unsafe-inline'; sandbox");
        headers.set("Cross-Origin-Resource-Policy", "same-origin");
        return new Response(obj.body, { headers });
      }

      // ---------- API & Integrations Vault (Masked only, AES-256-GCM encrypted) ----------
      if (path === "/api/integrations" && method === "GET") {
        const masterConfigured = !!(env.CREDENTIALS_MASTER_KEY && env.CREDENTIALS_MASTER_KEY.length >= 16);
        const month = todayIst().slice(0, 7);
        const out = [];
        for (const [id, def] of Object.entries(INTEGRATION_DEFS)) {
          // Earlier app versions know only keys of one piece.
          if (def.parts && !url.searchParams.has("all")) continue;
          const row = await getIntegrationRow(env, id);
          const envFallback = !!(env[def.envFallback] && String(env[def.envFallback]).trim().length > 0);
          const hasVaultKey = !!(row && row.encrypted_key_b64 && row.iv_b64);
          const configured = hasVaultKey || envFallback;
          const status = row?.enabled === 0
            ? "disabled"
            : (row?.status && row.status !== "not_configured"
                ? row.status
                : (configured ? (def.requiresApkRebuild ? "pending_update" : "connected") : "not_configured"));
          out.push({
            id,
            label: def.label,
            parts: def.parts,
            configured,
            source: hasVaultKey ? "vault" : (envFallback ? "worker_secret" : "none"),
            masked_key: row?.masked_key || (envFallback ? maskApiKey(env[def.envFallback]) : null),
            enabled: row ? row.enabled === 1 : true,
            status,
            requires_apk_rebuild: def.requiresApkRebuild,
            model_id: id === "anthropic" ? claudeModel(row?.model_id) : null,
            available_models: id === "anthropic" ? CLAUDE_MODELS : [],
            monthly_limit: row?.monthly_limit ?? 500,
            used_this_month: (row?.usage_month === month) ? (row?.used_this_month ?? 0) : 0,
            last_tested_at: row?.last_tested_at || null,
            last_error: row?.last_error || null,
            updated_at: row?.updated_at || null,
          });
        }
        return jsonRes({ ok: true, master_key_configured: masterConfigured, integrations: out });
      }

      // One Google Maps Platform key usually serves all three services: test each and
      // keep the key for the ones that accept it.
      if (path === "/api/integrations/google" && method === "PUT") {
        if (!hasStepUp(request)) {
          return needStepUp();
        }
        if (!(await importMasterKey(env))) return errRes("The server cannot store keys yet.", 503, { needs_master_key: true });
        const body = await request.json();
        const rawKey = String(body.api_key || "").trim();
        const ids = Object.keys(INTEGRATION_DEFS).filter((k) => k.startsWith("google_"));
        const fmtErr = validateKeyFormat(ids[0], rawKey);
        if (fmtErr) return errRes(fmtErr, 400);
        const services = await Promise.all(ids.map(async (id) => ({
          id, label: INTEGRATION_DEFS[id].label, ...(await probeIntegrationKey(id, rawKey, null)),
        })));
        const ts = nowIso();
        const stmts = [];
        for (const r of services.filter((x) => x.ok)) {
          const enc = await encryptSecret(env, rawKey);
          stmts.push(env.DB.prepare(`INSERT INTO integrations
            (id, encrypted_key_b64, iv_b64, masked_key, enabled, status, last_tested_at, last_error, updated_at)
            VALUES (?, ?, ?, ?, 1, 'connected', ?, NULL, ?)
            ON CONFLICT(id) DO UPDATE SET encrypted_key_b64 = excluded.encrypted_key_b64, iv_b64 = excluded.iv_b64,
              masked_key = excluded.masked_key, enabled = 1, status = 'connected', last_tested_at = excluded.last_tested_at,
              last_error = NULL, updated_at = excluded.updated_at`)
            .bind(r.id, enc.encrypted_key_b64, enc.iv_b64, maskApiKey(rawKey), ts, ts));
        }
        if (stmts.length > 0) await env.DB.batch(stmts);
        logEvent("google_key_updated", { accepted: services.filter((x) => x.ok).map((x) => x.id) });
        if (stmts.length === 0) {
          return errRes(services[0].error || "Google did not accept this key.", 422, { services });
        }
        return jsonRes({ ok: true, services });
      }

      if (path.match(/^\/api\/integrations\/[^/]+$/) && method === "PUT") {
        const id = path.split("/")[3];
        const def = INTEGRATION_DEFS[id];
        if (!def) return errRes("Unknown integration.", 404);
        if (!hasStepUp(request)) {
          return needStepUp();
        }
        if (!env.CREDENTIALS_MASTER_KEY || env.CREDENTIALS_MASTER_KEY.length < 16) {
          return jsonRes({
            ok: false,
            needs_master_key: true,
            error: "CREDENTIALS_MASTER_KEY secret is not configured on bike-api Worker. Configure it before saving encrypted API keys.",
          }, 503);
        }
        const body = await request.json();
        const given = def.parts ? readParts(def, body) : null;
        const rawKey = given ? given.raw ?? "" : String(body.api_key || "").trim();
        const fmtErr = given ? given.error : validateKeyFormat(id, rawKey);
        if (fmtErr) return errRes(fmtErr, 400);

        const modelId = id === "anthropic" ? claudeModel(body.model_id) : null;
        // Validate replacement key BEFORE activating it — preserve existing working key if validation fails!
        const skipProbe = body.skip_probe === true;
        let testStatus = def.requiresApkRebuild ? "pending_update" : "connected";
        let testErr = null;
        if (!skipProbe) {
          const probe = await probeIntegrationKey(id, rawKey, modelId);
          // A good Resend key is kept while its domain is still being confirmed there; the
          // e-mails go through it as soon as that is done.
          if (id === "resend" && probe.status === "error") testErr = probe.error;
          else if (!probe.ok) {
            return jsonRes({
              ok: false,
              validation_failed: true,
              error: probe.error || "API key validation failed. Existing working key was preserved.",
            }, 422);
          }
          testStatus = probe.status;
        }

        const enc = await encryptSecret(env, rawKey);
        const masked = given?.masked ?? maskApiKey(rawKey);
        const ts = nowIso();
        const existing = await getIntegrationRow(env, id);
        await env.DB.prepare(`INSERT OR REPLACE INTO integrations (
          id, encrypted_key_b64, iv_b64, masked_key, enabled, model_id,
          monthly_limit, used_this_month, usage_month, status, last_tested_at, last_error, updated_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`).bind(
          id, enc.encrypted_key_b64, enc.iv_b64, masked,
          existing ? existing.enabled : 1,
          modelId || existing?.model_id || def.defaultModel,
          parseNum(body.monthly_limit) ?? existing?.monthly_limit ?? 500,
          existing?.used_this_month ?? 0,
          existing?.usage_month ?? todayIst().slice(0, 7),
          testStatus,
          skipProbe ? (existing?.last_tested_at ?? null) : ts,
          testErr,
          ts
        ).run();
        logEvent("integration_key_updated", { id, status: testStatus });
        return jsonRes({ ok: true, id, masked_key: masked, status: testStatus, problem: testErr, updated_at: ts });
      }

      if (path.match(/^\/api\/integrations\/[^/]+\/toggle$/) && method === "POST") {
        const id = path.split("/")[3];
        if (!INTEGRATION_DEFS[id]) return errRes("Unknown integration.", 404);
        if (!hasStepUp(request)) {
          return needStepUp();
        }
        const body = await request.json();
        const enabled = body.enabled ? 1 : 0;
        const ts = nowIso();
        const existing = await getIntegrationRow(env, id);
        if (existing) {
          await env.DB.prepare("UPDATE integrations SET enabled = ?, updated_at = ? WHERE id = ?").bind(enabled, ts, id).run();
        } else {
          await env.DB.prepare("INSERT INTO integrations (id, enabled, status, updated_at) VALUES (?, ?, 'not_configured', ?)").bind(id, enabled, ts).run();
        }
        return jsonRes({ ok: true, id, enabled: enabled === 1 });
      }

      if (path.match(/^\/api\/integrations\/[^/]+\/test$/) && method === "POST") {
        const id = path.split("/")[3];
        const def = INTEGRATION_DEFS[id];
        if (!def) return errRes("Unknown integration.", 404);
        const resolved = await getIntegrationSecret(env, id);
        const probe = await probeIntegrationKey(id, resolved.key, resolved.row?.model_id || def.defaultModel);
        const ts = nowIso();
        const existing = await getIntegrationRow(env, id);
        if (existing) {
          await env.DB.prepare("UPDATE integrations SET status = ?, last_tested_at = ?, last_error = ?, updated_at = ? WHERE id = ?")
            .bind(probe.status, ts, probe.error, ts, id).run();
        }
        return jsonRes({ ok: probe.ok, id, status: probe.status, error: probe.error, tested_at: ts }, probe.ok ? 200 : 422);
      }

      if (path.match(/^\/api\/integrations\/[^/]+$/) && method === "DELETE") {
        const id = path.split("/")[3];
        if (!INTEGRATION_DEFS[id]) return errRes("Unknown integration.", 404);
        if (!hasStepUp(request)) {
          return needStepUp();
        }
        await env.DB.prepare("DELETE FROM integrations WHERE id = ?").bind(id).run();
        logEvent("integration_key_removed", { id });
        return jsonRes({ ok: true, id });
      }

      // ---------- AI Status, Settings, OCR, Voice & Analysis ----------
      if (path === "/api/ai/status" && method === "GET") {
        const q = await getAiQuota(env);
        return jsonRes({ ok: true, ...q });
      }

      if (path === "/api/ai/settings" && method === "PUT") {
        const body = await request.json();
        const existing = await getIntegrationRow(env, "anthropic");
        const modelId = body.model_id && CLAUDE_MODELS.some((m) => m.id === body.model_id)
          ? body.model_id
          : claudeModel(existing?.model_id);
        const monthlyLimit = Math.max(10, Math.min(10000, Math.round(parseNum(body.monthly_limit) ?? existing?.monthly_limit ?? 500)));
        const enabled = body.enabled === undefined ? (existing ? existing.enabled : 1) : (body.enabled ? 1 : 0);
        const ts = nowIso();
        if (existing) {
          await env.DB.prepare("UPDATE integrations SET model_id = ?, monthly_limit = ?, enabled = ?, updated_at = ? WHERE id = 'anthropic'")
            .bind(modelId, monthlyLimit, enabled, ts).run();
        } else {
          await env.DB.prepare("INSERT INTO integrations (id, model_id, monthly_limit, enabled, status, updated_at) VALUES ('anthropic', ?, ?, ?, 'not_configured', ?)")
            .bind(modelId, monthlyLimit, enabled, ts).run();
        }
        return jsonRes({ ok: true, model_id: modelId, monthly_limit: monthlyLimit, enabled: enabled === 1 });
      }

      if (path === "/api/ai/ocr" && method === "POST") {
        const q = await getAiQuota(env);
        if (!q.enabled) {
          return jsonRes({ ok: false, error: "AI features are disabled in Settings > AI Assistant." }, 403);
        }
        if (!q.claude_configured) {
          return jsonRes({
            ok: false,
            error: "Claude API key is not configured yet. Add it in Settings > API & Integrations.",
            needs_claude_key: true,
          }, 503);
        }
        if (q.used_this_month >= q.monthly_limit) {
          return errRes(`Monthly AI limit (${q.monthly_limit}) reached. Please enter values manually.`, 429);
        }
        if (q.used >= q.limit) {
          return errRes(`Daily AI limit (${q.limit}) reached. Please enter values manually.`, 429);
        }
        const body = await request.json();
        const task = body.task || "meter"; // a key of OCR_TASKS
        const no = env.may?.(task === "document" ? "doc_scan" : "ocr");
        if (no) return no;
        let mediaType = body.mime_type || "image/jpeg";
        let b64 = body.data_base64 || "";
        if (b64.includes(",")) {
          const m = b64.match(/^data:([^;]+);base64,/);
          if (m) mediaType = m[1];
          b64 = b64.split(",")[1];
        }
        if (!b64 && body.media_key) {
          const obj = await env.MEDIA.get(body.media_key);
          if (!obj) return errRes("Photo not found.", 404);
          mediaType = obj.httpMetadata?.contentType || "image/jpeg";
          const bytes = new Uint8Array(await obj.arrayBuffer());
          let bin = "";
          for (let i = 0; i < bytes.length; i += 0x8000) bin += String.fromCharCode(...bytes.subarray(i, i + 0x8000));
          b64 = btoa(bin);
        }
        if (!b64) return errRes("No photo provided.");

        const contentBlock = mediaType === "application/pdf"
          ? { type: "document", source: { type: "base64", media_type: "application/pdf", data: b64 } }
          : { type: "image", source: { type: "base64", media_type: mediaType, data: b64 } };

        const spec = OCR_TASKS[task] || OCR_TASKS.meter;
        const aiResp = await callClaude(
          env,
          [{ role: "user", content: [contentBlock, { type: "text", text: spec.prompt }] }],
          "You read photos for a motorcycle log app. Report only what is visible; never guess a value.",
          { schema: spec.schema }
        );
        const parsed = extractJsonObject(aiResp.text);
        await bumpAiQuota(env, q.today, q.used, `ocr_${task}`, aiResp.model, !!parsed);
        logEvent("ai_ocr", { task, ok: !!parsed });
        if (!parsed) return errRes("Could not read image. Please retake photo or enter manually.", 422);
        return jsonRes({ ok: true, task, data: parsed, model: aiResp.model, requires_confirmation: true });
      }

      if (path === "/api/ai/parse-voice" && method === "POST") {
        const body = await request.json();
        const transcript = String(body.transcript || "").trim();
        if (!transcript) return errRes("Voice text is empty.");
        const q = await getAiQuota(env);
        if (!body.without_ai && q.claude_configured && q.enabled && q.used < q.limit && q.used_this_month < q.monthly_limit) {
          try {
            const aiResp = await callClaude(
              env,
              [{
                role: "user",
                content: `Voice note from a motorcycle rider, in Marathi, Hindi or English:\n<note>${transcript}</note>\nFill the fields it mentions and use null for the rest. Money earned with the bike is "income"; parking, toll and similar are "expense".`,
              }],
              "Understand Marathi spoken numbers (अडीच=2.5, दीड=1.5, साडे पाच=5.5).",
              { schema: VOICE_SCHEMA }
            );
            await bumpAiQuota(env, q.today, q.used, "voice_parse", aiResp.model, true);
            const parsed = extractJsonObject(aiResp.text);
            if (parsed) return jsonRes({ ok: true, data: { ...parsed, transcript, source: "claude", requires_confirmation: true } });
          } catch (e) {
            logEvent("ai_voice_fallback", { err: String(e.message).slice(0, 80) });
          }
        }
        return jsonRes({ ok: true, data: { ...parseVoiceLocally(transcript), requires_confirmation: true } });
      }

      if (path === "/api/ai/analyze" && method === "POST") {
        const q = await getAiQuota(env);
        if (!q.enabled || !q.claude_configured) {
          return jsonRes({
            ok: false,
            needs_claude_key: !q.claude_configured,
            error: "Configure Anthropic Claude API in Settings > API & Integrations for AI analysis.",
          }, 503);
        }
        if (q.used_this_month >= q.monthly_limit) {
          return errRes(`Monthly AI limit (${q.monthly_limit}) reached.`, 429);
        }
        const body = await request.json();
        const topic = ["expenses", "mileage", "profitability", "maintenance"].includes(body.topic) ? body.topic : "expenses";
        const lang = LANGUAGES.has(body.language) ? body.language : "English";
        const bikeId = body.bike_id || null;
        const bikeFilter = bikeId ? "AND bike_id = ?" : "";
        const args = bikeId ? [bikeId] : [];
        const month = todayIst().slice(0, 7);

        const [ridesR, fuelR, billsR, jobsR, svcR] = await Promise.all([
          env.DB.prepare(`SELECT COUNT(*) AS cnt, COALESCE(SUM(distance_m),0) AS dist_m, COALESCE(SUM(est_fuel_cost_paise),0) AS est_fuel_p FROM rides WHERE status != 'open' AND business_date LIKE ? ${bikeFilter}`).bind(month + "%", ...args).first(),
          env.DB.prepare(`SELECT COUNT(*) AS cnt, COALESCE(SUM(qty_ml),0) AS qty_ml, COALESCE(SUM(amount_paise),0) AS amt_p FROM fuel_logs WHERE business_date LIKE ? ${bikeFilter}`).bind(month + "%", ...args).first(),
          env.DB.prepare(`SELECT COUNT(*) AS cnt, COALESCE(SUM(total_paise),0) AS amt_p FROM maintenance_bills WHERE business_date LIKE ? ${bikeFilter}`).bind(month + "%", ...args).first(),
          env.DB.prepare(`SELECT COUNT(*) AS cnt, COALESCE(SUM(net_receipts_paise),0) AS rcpt_p, COALESCE(SUM(net_earnings_paise),0) AS net_p FROM ride_jobs WHERE business_date LIKE ? ${bikeFilter}`).bind(month + "%", ...args).first(),
          env.DB.prepare(`SELECT title, due_date, status FROM service_schedules WHERE status != 'completed' ${bikeFilter} LIMIT 5`).bind(...args).all(),
        ]);

        const snapshot = {
          month,
          topic,
          rides: ridesR?.cnt || 0,
          distance_km: Math.round(((ridesR?.dist_m || 0) / 1000) * 10) / 10,
          fuel_litres: Math.round(((fuelR?.qty_ml || 0) / 1000) * 100) / 100,
          fuel_spend_rs: Math.round((fuelR?.amt_p || 0) / 100),
          maintenance_rs: Math.round((billsR?.amt_p || 0) / 100),
          jobs_count: jobsR?.cnt || 0,
          gross_net_receipts_rs: Math.round((jobsR?.rcpt_p || 0) / 100),
          net_work_earnings_rs: Math.round((jobsR?.net_p || 0) / 100),
          pending_services: (svcR?.results || []).map((s) => ({ title: s.title, due_date: s.due_date })),
        };

        const sysPrompt = `You are the My Bike motorcycle assistant. Give concise, practical advice in simple, everyday ${lang}, in its own script (max 4 bullet points), based strictly on the provided metrics. Never invent numbers.`;
        const aiResp = await callClaude(
          env,
          [{ role: "user", content: `Analyze topic "${topic}" using this real monthly summary JSON:\n${JSON.stringify(snapshot)}` }],
          sysPrompt,
          { effort: "medium" }
        );
        await bumpAiQuota(env, q.today, q.used, `analyze_${topic}`, aiResp.model, !!aiResp.text);
        if (!aiResp.text) return errRes("Claude could not answer this time. Try again.", 502);
        return jsonRes({ ok: true, topic, lang, model: aiResp.model, analysis: aiResp.text, snapshot });
      }

      // ---------- Bikes (Asset Master) ----------
      if (path === "/api/bikes" && method === "GET") {
        const res = await env.DB.prepare("SELECT * FROM bikes WHERE is_active = 1 ORDER BY created_at ASC").all();
        const bikes = res.results || [];
        const enriched = [];
        for (const b of bikes) {
          const latest = await getLatestReading(env, b.id);
          const openRide = await getOpenRide(env, b.id);
          const gpsRow = await env.DB.prepare(
            "SELECT COALESCE(SUM(gps_distance_m), 0) AS gps_sum FROM rides WHERE bike_id = ? AND status != 'open' AND gps_distance_m IS NOT NULL"
          ).bind(b.id).first();
          const latestOdoM = latest ? latest.odo_m : (b.meter_working === 0 ? null : b.initial_odo_m);
          enriched.push({
            ...b,
            latest_odo_m: latestOdoM,
            total_gps_m: gpsRow?.gps_sum || 0,
            virtual_odo_m: (b.virtual_odo_base_m !== null && b.virtual_odo_base_m !== undefined)
              ? (b.virtual_odo_base_m + (gpsRow?.gps_sum || 0))
              : null,
            open_ride: openRide,
          });
        }
        return jsonRes({ ok: true, bikes: enriched });
      }

      if (path === "/api/bikes" && method === "POST") {
        const body = await request.json();
        const name = String(body.name || "").trim();
        if (!name) return errRes("Please enter a bike name.");
        const id = uid("bike");
        const ts = nowIso();
        const distanceMode = ["gps_only", "odo_only", "both"].includes(body.distance_mode) ? body.distance_mode : "both";
        const meterWorking = distanceMode === "gps_only" ? 0 : (body.meter_working === false || body.meter_working === 0 ? 0 : 1);
        const hasInitOdo = body.initial_odo_km !== undefined && body.initial_odo_km !== "" && body.initial_odo_km !== null;
        const initOdoM = hasInitOdo ? (kmToM(body.initial_odo_km) ?? 0) : 0;
        const tankCapMl = body.tank_capacity_l !== undefined && body.tank_capacity_l !== "" && body.tank_capacity_l !== null ? lToMl(body.tank_capacity_l) : null;
        const initFuelMl = body.initial_fuel_l !== undefined && body.initial_fuel_l !== "" && body.initial_fuel_l !== null ? lToMl(body.initial_fuel_l) : null;
        const expMileage = parseNum(body.expected_mileage_kmpl);
        const defaultFuelPricePaise = body.default_fuel_price !== undefined && body.default_fuel_price !== "" && body.default_fuel_price !== null ? rsToPaise(body.default_fuel_price) : null;
        const virtualOdoBaseM = body.virtual_odo_base_km !== undefined && body.virtual_odo_base_km !== "" && body.virtual_odo_base_km !== null ? kmToM(body.virtual_odo_base_km) : null;
        const purchasePricePaise = body.purchase_price !== undefined && body.purchase_price !== "" && body.purchase_price !== null ? rsToPaise(body.purchase_price) : null;
        const businessDate = body.purchase_date || todayIst();

        const stmts = [
          env.DB.prepare(`INSERT INTO bikes (
            id, name, brand, model, reg_number, bike_type, tank_capacity_ml, initial_odo_m,
            initial_fuel_ml, expected_mileage_kmpl, purchase_date, showroom, purchase_price_paise,
            warranty_end_date, photo_key, distance_mode, meter_working, default_fuel_price_paise,
            virtual_odo_base_m, owner_id, is_active, created_at, updated_at
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'owner', 1, ?, ?)`).bind(
            id, name, body.brand || null, body.model || null,
            body.reg_number ? String(body.reg_number).toUpperCase().trim() : null,
            body.bike_type || "motorcycle", tankCapMl, initOdoM, initFuelMl, expMileage,
            body.purchase_date || null, body.showroom || null, purchasePricePaise,
            body.warranty_end_date || null, body.photo_key || null,
            distanceMode, meterWorking, defaultFuelPricePaise, virtualOdoBaseM, ts, ts
          ),
        ];

        // Only create an initial reading row when a real odometer baseline is supplied.
        // Never invent a dummy reading for GPS-only / broken-meter setup.
        if (meterWorking === 1 && (hasInitOdo || distanceMode === "odo_only")) {
          stmts.push(
            env.DB.prepare(`INSERT INTO readings (
              id, bike_id, odo_m, reading_at, business_date, source, photo_key, note, created_at, updated_at
            ) VALUES (?, ?, ?, ?, ?, 'initial', ?, 'Opening reading', ?, ?)`).bind(
              uid("rdg"), id, initOdoM, ts, businessDate, body.meter_photo_key || null, ts, ts
            )
          );
        }

        if (body.first_service_date || body.first_service_km) {
          stmts.push(
            env.DB.prepare(`INSERT INTO service_schedules (
              id, bike_id, title, service_type, due_date, due_odo_m, warn_days_before, warn_km_before, status, created_at, updated_at
            ) VALUES (?, ?, 'First Service', 'regular', ?, ?, 7, 100, 'active', ?, ?)`).bind(
              uid("svc"), id, body.first_service_date || null,
              body.first_service_km ? kmToM(body.first_service_km) : null, ts, ts
            )
          );
        }
        await env.DB.batch(stmts);
        const resp = { ok: true, id, bike: await env.DB.prepare("SELECT * FROM bikes WHERE id = ?").bind(id).first() };
        return jsonRes(resp, 201);
      }

      // Where the bike was left, said by hand: the place itself, or only a word about it.
      if (/^\/api\/bikes\/[^/]+\/parked$/.test(path) && method === "PUT") {
        const id = path.split("/")[3], body = await request.json();
        const bike = await env.DB.prepare("SELECT id, parked_json FROM bikes WHERE id = ?").bind(id).first();
        if (!bike) return errRes("This bike is not in your account.", 404);
        const lat = parseNum(body.lat), lng = parseNum(body.lng), at = new Date(body.at || Date.now());
        if (lat === null || lng === null || Math.abs(lat) > 90 || Math.abs(lng) > 180) return errRes("Say where the bike is.");
        if (Number.isNaN(at.getTime()) || at.getTime() > Date.now() + 6e5) return errRes("Check the time.");
        const word = (v, n) => (typeof v === "string" && v.trim() ? v.trim().slice(0, n) : null);
        const parked = { lat, lng, at: at.toISOString(), place: word(body.place, 160), note: word(body.note, 120) };
        // What a phone without internet said late does not replace what is newer.
        const was = safeJsonParse(bike.parked_json, null);
        if (!was || was.at <= parked.at) {
          await env.DB.prepare("UPDATE bikes SET parked_json = ?, updated_at = ? WHERE id = ?").bind(JSON.stringify(parked), nowIso(), id).run();
        }
        return jsonRes({ ok: true, parked: !was || was.at <= parked.at ? parked : was });
      }

      // What petrol may cost in a month; nothing takes the limit away.
      // What is really in the tank, said by the rider, for example after it went to reserve.
      if (/^\/api\/bikes\/[^/]+\/fuel$/.test(path) && method === "PUT") {
        const body = await request.json(), bike = await env.DB.prepare("SELECT * FROM bikes WHERE id = ?").bind(path.split("/")[3]).first();
        if (!bike) return errRes("Bike not found.", 404);
        const ml = body.litres === null || body.litres === "" ? null : lToMl(body.litres);
        if (ml === null || !Number.isFinite(ml) || ml < 0) return errRes("Enter the litres.");
        if (ml > (bike.tank_capacity_ml || 60000)) return errRes("That is more than fits into the tank.", 422);
        // Sent later from a phone without internet: it was true where the bike stood then.
        const sent = Date.parse(body.at), at = Number.isFinite(sent) && sent <= Date.now() ? new Date(sent).toISOString() : nowIso();
        const now = await getCurrentOdoM(env, bike, await getLatestReading(env, bike.id));
        const since = await env.DB.prepare("SELECT COALESCE(SUM(distance_m), 0) AS m FROM rides WHERE bike_id = ? AND status != 'open' AND start_at > ?").bind(bike.id, at).first();
        await env.DB.prepare("UPDATE bikes SET seen_fuel_ml = ?, seen_fuel_odo_m = ?, seen_fuel_at = ?, updated_at = ? WHERE id = ?")
          .bind(ml, Math.max(0, now - (since?.m || 0)), at, nowIso(), bike.id).run();
        return jsonRes({ ok: true, seen_fuel_ml: ml, seen_fuel_at: at });
      }

      if (/^\/api\/bikes\/[^/]+\/budget$/.test(path) && method === "PUT") {
        const id = path.split("/")[3], { rs } = await request.json(), none = rs === null || rs === undefined || rs === "";
        const paise = none ? null : rsToPaise(rs);
        if (!none && !(paise >= 100 && paise <= 1e8)) return errRes("Enter an amount for a month.");
        const r = await env.DB.prepare("UPDATE bikes SET fuel_budget_paise = ?, updated_at = ? WHERE id = ?").bind(paise, nowIso(), id).run();
        if (!r.meta?.changes) return errRes("This bike is not in your account.", 404);
        return jsonRes({ ok: true, fuel_budget_paise: paise });
      }

      if (path.startsWith("/api/bikes/") && method === "PUT") {
        const id = path.split("/")[3];
        const existing = await env.DB.prepare("SELECT * FROM bikes WHERE id = ?").bind(id).first();
        if (!existing) return errRes("Bike not found.", 404);
        const body = await request.json();
        const tankCapMl = body.tank_capacity_l !== undefined ? (body.tank_capacity_l === "" || body.tank_capacity_l === null ? null : lToMl(body.tank_capacity_l)) : existing.tank_capacity_ml;
        const initFuelMl = body.initial_fuel_l !== undefined ? (body.initial_fuel_l === "" || body.initial_fuel_l === null ? null : lToMl(body.initial_fuel_l)) : existing.initial_fuel_ml;
        const expMileage = body.expected_mileage_kmpl !== undefined ? parseNum(body.expected_mileage_kmpl) : existing.expected_mileage_kmpl;
        const distanceMode = body.distance_mode !== undefined && ["gps_only", "odo_only", "both"].includes(body.distance_mode)
          ? body.distance_mode
          : existing.distance_mode;
        const meterWorking = body.meter_working !== undefined
          ? (body.meter_working === false || body.meter_working === 0 ? 0 : 1)
          : existing.meter_working;
        const defaultFuelPricePaise = body.default_fuel_price !== undefined
          ? (body.default_fuel_price === "" || body.default_fuel_price === null ? null : rsToPaise(body.default_fuel_price))
          : existing.default_fuel_price_paise;
        const virtualOdoBaseM = body.virtual_odo_base_km !== undefined
          ? (body.virtual_odo_base_km === "" || body.virtual_odo_base_km === null ? null : kmToM(body.virtual_odo_base_km))
          : existing.virtual_odo_base_m;
        await env.DB.prepare(`UPDATE bikes SET
          name = ?, brand = ?, model = ?, reg_number = ?, bike_type = ?, tank_capacity_ml = ?,
          initial_fuel_ml = ?, expected_mileage_kmpl = ?, purchase_date = ?, showroom = ?,
          purchase_price_paise = ?, warranty_end_date = ?, photo_key = ?,
          distance_mode = ?, meter_working = ?, default_fuel_price_paise = ?, virtual_odo_base_m = ?,
          updated_at = ?
          WHERE id = ?`).bind(
          body.name ? String(body.name).trim() : existing.name,
          body.brand !== undefined ? body.brand : existing.brand,
          body.model !== undefined ? body.model : existing.model,
          body.reg_number !== undefined ? (body.reg_number ? String(body.reg_number).toUpperCase().trim() : null) : existing.reg_number,
          body.bike_type || existing.bike_type,
          tankCapMl, initFuelMl, expMileage,
          body.purchase_date !== undefined ? body.purchase_date : existing.purchase_date,
          body.showroom !== undefined ? body.showroom : existing.showroom,
          body.purchase_price !== undefined ? (body.purchase_price === "" || body.purchase_price === null ? null : rsToPaise(body.purchase_price)) : existing.purchase_price_paise,
          body.warranty_end_date !== undefined ? body.warranty_end_date : existing.warranty_end_date,
          body.photo_key !== undefined ? body.photo_key : existing.photo_key,
          distanceMode, meterWorking, defaultFuelPricePaise, virtualOdoBaseM,
          nowIso(), id
        ).run();
        return jsonRes({ ok: true, bike: await env.DB.prepare("SELECT * FROM bikes WHERE id = ?").bind(id).first() });
      }

      if (path.startsWith("/api/bikes/") && method === "DELETE") {
        const id = path.split("/")[3];
        await env.DB.prepare("UPDATE bikes SET is_active = 0, updated_at = ? WHERE id = ?").bind(nowIso(), id).run();
        return jsonRes({ ok: true });
      }

      // ---------- Dashboard (Home / आज tab) ----------
      if (path === "/api/dashboard" && method === "GET") {
        const today = todayIst();
        const [bikes, alerts, ai, conflicts, upcoming, ask] = await Promise.all([
          env.part("bikes", ["*|bikes|*"], async () => (await env.DB.prepare("SELECT * FROM bikes WHERE is_active = 1 ORDER BY created_at ASC").all()).results || []),
          env.part("alerts", ALERT_DEPS, () => buildAlerts(env)),
          env.part("ai", ["-|config|*", "-|integrations|*", DAY], () => getAiQuota(env)),
          env.part("conflicts", ["-|conflicts|*"], async () => (await env.DB.prepare("SELECT COUNT(*) AS cnt FROM sync_conflicts WHERE resolved = 0").first())?.cnt || 0),
          env.part("upcoming", ALERT_DEPS, () => buildUpcoming(env)),
          env.part("ask", ["-|journeys|*"], () => openJourneys(env)),
          env.part("thin", [DAY], () => thinJourneys(env, today)),
        ]);
        if (bikes.length === 0) {
          return jsonRes({ ok: true, bikes: [], selected_bike: null, alerts, alert_count: alerts.length, open_conflicts_count: conflicts, ai, today });
        }

        const reqBikeId = url.searchParams.get("bike_id");
        const bike = bikes.find((b) => b.id === reqBikeId) || bikes[0];
        const monthPrefix = today.slice(0, 7);
        const month = during(monthPrefix);
        /** One query on one kind of record, in all months or only in this one. */
        const of = (name, module, period, sql, { all = false, args = [], day = false } = {}) => env.part(
          `dash:${name}:${bike.id}${period === "*" ? "" : `:${period}`}`, [`${bike.id}|${module}|${period}`, ...(day ? [DAY] : [])], async () => {
            const q = env.DB.prepare(sql).bind(bike.id, ...args);
            return all ? (await q.all()).results || [] : (await q.first()) || {};
          });
        const inMonth = (name, module, sql) => of(name, module, monthPrefix, `${sql} WHERE bike_id = ? AND ${DURING}`, { args: month });

        const [place, todayRides, lastTrip, monthRides, monthFuel, monthMaint, monthJobs, todayJobs, monthIncome, todayIncome, monthOther, monthPapers,
          fuelLogs, life, recRides, recFuel, recBills, meterDays] = await Promise.all([
          env.part(`dash:place:${bike.id}`, [`${bike.id}|bikes|*`, `${bike.id}|readings|*`, `${bike.id}|rides|*`, `${bike.id}|shares|*`], async () => {
            const latest = await getLatestReading(env, bike.id);
            const open = await getOpenRide(env, bike.id);
            return {
              latest, current: await getCurrentOdoM(env, bike, latest),
              open: open ? { ...open, trip_no: await getTripNo(env, open) } : null,
              share: await shareOf(env.DB, bike.id),
            };
          }),
          of("today", "rides", monthPrefix, "SELECT * FROM rides WHERE bike_id = ? AND business_date = ? ORDER BY start_at DESC, id DESC", { all: true, args: [today], day: true })
            .then(tripRows),
          of("last", "rides", "*", "SELECT id, business_date, end_place, start_at, end_at, end_lat, end_lng FROM rides WHERE bike_id = ? AND status != 'open' ORDER BY start_at DESC LIMIT 1"),
          inMonth("m-rides", "rides", "SELECT COALESCE(SUM(CASE WHEN status != 'open' THEN distance_m END), 0) AS total_m, COUNT(CASE WHEN status != 'open' THEN 1 END) AS cnt FROM rides"),
          inMonth("m-fuel", "fuel", "SELECT COALESCE(SUM(amount_paise), 0) AS amt, COALESCE(SUM(qty_ml), 0) AS qty FROM fuel_logs"),
          inMonth("m-maint", "bills", "SELECT COALESCE(SUM(total_paise), 0) AS amt FROM maintenance_bills"),
          inMonth("m-jobs", "jobs", "SELECT COALESCE(SUM(net_earnings_paise), 0) AS net_earn, COALESCE(SUM(net_receipts_paise), 0) AS net_rcpt, COALESCE(SUM(tolls_paise + parking_paise + other_cost_paise), 0) AS costs FROM ride_jobs"),
          of("t-jobs", "jobs", monthPrefix, "SELECT COALESCE(SUM(net_earnings_paise), 0) AS net_earn, COALESCE(SUM(net_receipts_paise), 0) AS net_rcpt FROM ride_jobs WHERE bike_id = ? AND business_date = ?", { args: [today], day: true }),
          inMonth("m-income", "income", "SELECT COALESCE(SUM(amount_paise), 0) AS p FROM income_entries"),
          of("t-income", "income", monthPrefix, "SELECT COALESCE(SUM(amount_paise), 0) AS p FROM income_entries WHERE bike_id = ? AND business_date = ?", { args: [today], day: true }),
          inMonth("m-other", "expenses", "SELECT COALESCE(SUM(amount_paise), 0) AS p FROM ride_expenses"),
          of("m-papers", "documents", "*", PAPER_COSTS, { args: [`${monthPrefix}-01`, `${monthPrefix}-31`], day: true }),
          of("fuel", "fuel", "*", "SELECT * FROM fuel_logs WHERE bike_id = ? ORDER BY COALESCE(odo_m, -1) DESC, filled_at DESC", { all: true }),
          getLifetime(env, bike.id),
          of("r-rides", "rides", "*", "SELECT id, 'ride' AS kind, business_date, start_at AS ts, start_odo_m, end_odo_m, distance_m, gps_distance_m, distance_source, ride_purpose, start_place, end_place, status, close_method FROM rides WHERE bike_id = ? ORDER BY start_at DESC LIMIT 5", { all: true }),
          of("r-fuel", "fuel", "*", "SELECT id, 'fuel' AS kind, business_date, filled_at AS ts, odo_m, qty_ml, amount_paise, pump_name, is_full_tank FROM fuel_logs WHERE bike_id = ? ORDER BY filled_at DESC LIMIT 5", { all: true }),
          of("r-bills", "bills", "*", "SELECT id, 'bill' AS kind, business_date, created_at AS ts, odo_m, total_paise, vendor_name FROM maintenance_bills WHERE bike_id = ? ORDER BY created_at DESC LIMIT 5", { all: true }),
          env.part(`dash:meter:${bike.id}`, [`${bike.id}|bikes|*`, `${bike.id}|readings|*`, `${bike.id}|rides|*`, "-|journeys|*", DAY], () => meterOf(env, bike, today)),
        ]);
        const latestReading = place.latest;
        const latestOdoM = latestReading ? latestReading.odo_m : (bike.meter_working === 0 ? null : bike.initial_odo_m);
        const currentOdoM = place.current;
        const todayCompletedM = todayRides
          .filter((r) => r.status !== "open" && r.distance_m !== null && r.distance_m !== undefined)
          .reduce((s, r) => s + r.distance_m, 0);
        const todayEstFuelPaise = todayRides.reduce((s, r) => s + (r.est_fuel_cost_paise || 0), 0);
        const totalGpsM = life.gps_m;
        const virtualOdoM = (bike.virtual_odo_base_m !== null && bike.virtual_odo_base_m !== undefined)
          ? (bike.virtual_odo_base_m + totalGpsM)
          : null;
        const fuelAnalytics = computeFuelAnalytics(bike, fuelLogs, currentOdoM);
        const activity = [...recRides, ...recFuel, ...recBills]
          .sort((a, b) => (b.ts || "").localeCompare(a.ts || ""))
          .slice(0, 6);

        const bikeAlerts = alerts.filter((a) => a.bike_id === bike.id);
        return jsonRes({
          ok: true,
          today,
          bikes,
          selected_bike: bike,
          latest_reading: latestReading,
          latest_odo_m: latestOdoM,
          current_odo_m: currentOdoM,
          lifetime: life.lifetime,
          today_income_paise: todayJobs.net_rcpt + todayIncome.p,
          // Whatever month is open in Trips.
          today_trips: todayRides,
          last_trip: lastTrip.id ? lastTrip : null,
          parked: place.open ? null : parkedAt(bike, lastTrip),
          total_gps_m: totalGpsM,
          virtual_odo_m: virtualOdoM,
          open_ride: place.open,
          share: place.share && { ...place.share, url: place.share.token && `${new URL(request.url).origin}/ride#${place.share.token}`, token: undefined },
          today_completed_m: todayCompletedM,
          today_ride_count: todayRides.length,
          today_est_fuel_paise: todayEstFuelPaise,
          today_net_earnings_paise: todayJobs.net_earn,
          today_net_receipts_paise: todayJobs.net_rcpt,
          month_summary: {
            month: monthPrefix,
            distance_m: monthRides.total_m,
            rides: monthRides.cnt,
            fuel_paise: monthFuel.amt,
            fuel_ml: monthFuel.qty,
            maint_paise: monthMaint.amt,
            other_paise: monthOther.p + monthPapers.p + monthJobs.costs,
            income_paise: monthJobs.net_rcpt + monthIncome.p,
            net_earnings_paise: monthJobs.net_earn,
            net_receipts_paise: monthJobs.net_rcpt,
          },
          fuel_analytics: fuelAnalytics,
          meter: meterDays,
          bike_alerts: bikeAlerts,
          alerts,
          upcoming,
          ask,
          signs: signsOf(bike, monthFuel.amt, monthPrefix, fuelAnalytics.cycles, today),
          // How many answers of My Bike have not been read.
          answers: env.answers?.() ?? null,
          alert_count: alerts.length,
          open_conflicts_count: conflicts,
          recent_activity: activity,
          ai,
        });
      }

      // ---------- Rides (GPS-only, Odometer-only, Both + Auto-Rollover) ----------
      if (path === "/api/rides/start" && method === "POST") {
        const body = await request.json();
        const bikeId = body.bike_id;
        if (!bikeId) return errRes("Please select a bike.");
        const bike = await env.DB.prepare("SELECT * FROM bikes WHERE id = ?").bind(bikeId).first();
        if (!bike) return errRes("Bike not found.", 404);

        const clientRideId = body.client_ride_id ? String(body.client_ride_id).trim() : null;
        if (clientRideId) {
          const dup = await env.DB.prepare("SELECT * FROM rides WHERE client_ride_id = ?").bind(clientRideId).first();
          if (dup) {
            return jsonRes({ ok: true, mode: "deduplicated", ride: dup, idempotent_replay: true }, 200);
          }
        }

        const hasOdoInput = body.odo_km !== undefined && body.odo_km !== null && String(body.odo_km).trim() !== "";
        const distanceMode = ["gps_only", "odo_only", "both"].includes(body.distance_mode)
          ? body.distance_mode
          : (hasOdoInput ? (bike.distance_mode === "both" ? "both" : "odo_only") : (bike.distance_mode || "gps_only"));
        const ridePurpose = ["personal", "rapido", "other_work"].includes(body.ride_purpose) ? body.ride_purpose : "personal";

        let odoM = null;
        if (hasOdoInput) {
          odoM = kmToM(body.odo_km);
          if (odoM === null || odoM < 0) return errRes("Please enter a valid odometer reading.");
        } else if (distanceMode === "odo_only") {
          return errRes("Please enter a valid odometer reading.");
        }

        const latest = await getLatestReading(env, bikeId);
        const minOdoM = latest ? latest.odo_m : (bike.meter_working === 0 ? null : bike.initial_odo_m);
        if (odoM !== null && minOdoM !== null && odoM < minOdoM) {
          return errRes(`Reading cannot be lower than last reading (${(minOdoM / 1000).toFixed(1)} km).`, 422, {
            min_odo_m: minOdoM,
          });
        }

        const ts = body.at || nowIso();
        const businessDate = body.business_date || toIstDateStr(ts);
        const openRide = await getOpenRide(env, bikeId);
        const mode = body.mode || "auto"; // auto | rollover | keep_open
        if (openRide?.rider_name) return errRes(`${openRide.rider_name} has this vehicle now. End that trip first.`, 409, { shared: true });

        if (openRide && mode === "auto") {
          const prevDistM = (odoM !== null && openRide.start_odo_m !== null && openRide.start_odo_m !== undefined)
            ? (odoM - openRide.start_odo_m)
            : (openRide.gps_distance_m ?? null);
          return jsonRes({
            ok: false,
            needs_rollover_confirm: true,
            open_ride: openRide,
            proposed_odo_m: odoM,
            proposed_date: businessDate,
            prev_distance_m: prevDistM,
            is_different_day: openRide.business_date !== businessDate,
          }, 409);
        }

        let readingId = null;
        const stmts = [];
        if (odoM !== null) {
          readingId = uid("rdg");
          stmts.push(
            env.DB.prepare(`INSERT INTO readings (
              id, bike_id, odo_m, reading_at, business_date, source, ocr_raw_value, photo_key, note, created_at, updated_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`).bind(
              readingId, bikeId, odoM, ts, businessDate,
              body.source || "manual", body.ocr_raw_value || null, body.photo_key || null,
              body.note || null, ts, ts
            )
          );
        }

        if (openRide && mode === "keep_open") {
          if (body.place) {
            const stops = safeJsonParse(openRide.stops_json, []);
            stops.push({ name: body.place, time: ts, note: body.note || "", odo_m: odoM });
            stmts.push(
              env.DB.prepare("UPDATE rides SET stops_json = ?, updated_at = ? WHERE id = ?")
                .bind(JSON.stringify(stops), ts, openRide.id)
            );
          }
          if (stmts.length > 0) await env.DB.batch(stmts);
          const resp = { ok: true, mode: "keep_open", reading_id: readingId, ride: await env.DB.prepare("SELECT * FROM rides WHERE id = ?").bind(openRide.id).first() };
          return jsonRes(resp);
        }

        let closedRide = null;
        if (openRide && mode === "rollover") {
          const prevOdoDistM = (odoM !== null && openRide.start_odo_m !== null && openRide.start_odo_m !== undefined)
            ? (odoM - openRide.start_odo_m)
            : null;
          const prevDistM = prevOdoDistM !== null ? prevOdoDistM : (openRide.gps_distance_m ?? null);
          const prevSource = prevOdoDistM !== null ? "odo" : (openRide.gps_distance_m !== null ? "gps" : "unknown");
          stmts.push(
            env.DB.prepare(`UPDATE rides SET
              end_reading_id = ?, end_odo_m = ?, end_at = NULL, end_time_known = 0,
              distance_m = ?, odo_distance_m = ?, distance_source = ?,
              status = 'auto_closed', close_method = 'rollover', version = version + 1, updated_at = ?
              WHERE id = ? AND status = 'open'`).bind(readingId, odoM, prevDistM, prevOdoDistM, prevSource, ts, openRide.id)
          );
          closedRide = { id: openRide.id, business_date: openRide.business_date, distance_m: prevDistM };
        }

        const newRideId = uid("ride");
        stmts.push(
          env.DB.prepare(`INSERT INTO rides (
            id, bike_id, owner_id, client_ride_id, business_date, ride_purpose, distance_mode,
            start_reading_id, start_odo_m, start_at, start_place,
            distance_source, planned_distance_m, planned_duration_sec, planned_polyline,
            start_lat, start_lng, track_state,
            status, stops_json, note, version, created_at, updated_at
          ) VALUES (?, ?, 'owner', ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'open', '[]', ?, 1, ?, ?)`).bind(
            newRideId, bikeId, clientRideId, businessDate, ridePurpose, distanceMode,
            readingId, odoM, ts, body.place || null,
            distanceMode === "gps_only" ? "gps" : "odo",
            parseNum(body.planned_distance_m), parseNum(body.planned_duration_sec), body.planned_polyline || null,
            parseNum(body.start_lat), parseNum(body.start_lng),
            body.track_state || (distanceMode === "odo_only" ? "manual" : "recording"),
            body.note || null, ts, ts
          )
        );
        try {
          await env.DB.batch(stmts);
        } catch (err) {
          if (String(err?.message || "").includes("UNIQUE constraint failed")) {
            const existingOpen = await getOpenRide(env, bikeId);
            return errRes("A ride is already open for this bike.", 409, { open_ride: existingOpen });
          }
          throw err;
        }

        const newRide = await env.DB.prepare("SELECT * FROM rides WHERE id = ?").bind(newRideId).first();
        const gapM = (!openRide && odoM !== null && minOdoM !== null && odoM > minOdoM && latest && latest.source !== "initial")
          ? (odoM - minOdoM)
          : 0;
        const resp = {
          ok: true,
          mode: closedRide ? "rollover" : "started",
          reading_id: readingId,
          closed_ride: closedRide,
          ride: newRide,
          unrecorded_gap_m: gapM,
        };
        return jsonRes(resp, 201);
      }

      // A trip nobody started in the app: only how far it was. Petrol and its cost follow from that.
      if (path === "/api/rides/add" && method === "POST") {
        const made = await addRide(env, await request.json());
        return made.error ? errRes(made.error, made.status) : jsonRes({ ok: true, ...made }, 201);
      }

      if (path.startsWith("/api/meter")) {
        const answer = await handleMeter({
          env, path, method, request, url, today: todayIst(),
          tools: { json: jsonRes, error: errRes, uid, dayOf: toIstDateStr, addRide: (b) => addRide(env, b), audit: (...a) => logAudit(env, ...a) },
        });
        if (answer) return answer;
      }

      if (path.startsWith("/api/journeys")) {
        const answer = await handleJourneys({
          env, path, method, request, url, today: todayIst(),
          tools: { json: jsonRes, error: errRes, uid, dayOf: toIstDateStr, addRide: (b, track) => addRide(env, b, track), removeRide: (r) => removeRide(env, r) },
        });
        if (answer) return answer;
      }

      if (path === "/api/rides/usual" && method === "GET") {
        return jsonRes({ ok: true, routes: await usualRoutes(env, url.searchParams.get("bike_id") || "", nowIso()) });
      }

      if (path.match(/^\/api\/rides\/[^/]+$/) && method === "GET") {
        const rideId = path.split("/")[3];
        const ride = await env.DB.prepare("SELECT * FROM rides WHERE id = ?").bind(rideId).first();
        if (!ride) return errRes("Ride not found.", 404);
        const [jobsR, expR, fuelR, traceR, auditR] = await Promise.all([
          env.DB.prepare("SELECT * FROM ride_jobs WHERE ride_id = ? ORDER BY created_at ASC").bind(rideId).all(),
          env.DB.prepare("SELECT * FROM ride_expenses WHERE ride_id = ? ORDER BY created_at ASC").bind(rideId).all(),
          env.DB.prepare("SELECT * FROM fuel_logs WHERE ride_id = ? ORDER BY filled_at ASC").bind(rideId).all(),
          env.DB.prepare("SELECT COUNT(*) AS chunks, COALESCE(SUM(point_count), 0) AS points FROM route_traces WHERE ride_id = ?").bind(rideId).first(),
          env.DB.prepare("SELECT * FROM audit_logs WHERE entity_type = 'ride' AND entity_id = ? ORDER BY created_at DESC LIMIT 25").bind(rideId).all(),
        ]);
        const way = ride.track_polyline && ride.status === "closed" && !ride.rider_name
          ? mend(ride.track_polyline, await otherLines(env.DB, rideId), onlyHoles(ride.track_polyline, ride.gap_count)) : null;
        return jsonRes({
          ok: true,
          ride: {
            ...ride, idle_sec: stoodOf(ride), way: way && { lines: way.lines, guesses: way.guesses }, trip_no: await getTripNo(env, ride), stops: safeJsonParse(ride.stops_json, []),
            stats: safeJsonParse(ride.stats_json, null), usual: await usualFor(env, ride),
          },
          jobs: jobsR.results || [],
          expenses: expR.results || [],
          fuel_logs: fuelR.results || [],
          trace_backup: { chunks: traceR?.chunks || 0, points: traceR?.points || 0 },
          audit_logs: auditR.results || [],
        });
      }

      if (path.match(/^\/api\/rides\/[^/]+\/stop$/) && method === "POST") {
        const rideId = path.split("/")[3];
        const ride = await env.DB.prepare("SELECT * FROM rides WHERE id = ?").bind(rideId).first();
        if (!ride) return errRes("Ride not found.", 404);
        const body = await request.json();
        const place = String(body.name || body.place || "").trim();
        if (!place) return errRes("Enter a place name.");
        const stops = safeJsonParse(ride.stops_json, []);
        stops.push({ name: place, time: body.time || nowIso(), note: body.note || "", lat: parseNum(body.lat), lng: parseNum(body.lng) });
        await env.DB.prepare("UPDATE rides SET stops_json = ?, version = version + 1, updated_at = ? WHERE id = ?")
          .bind(JSON.stringify(stops), nowIso(), rideId).run();
        return jsonRes({ ok: true, ride: await env.DB.prepare("SELECT * FROM rides WHERE id = ?").bind(rideId).first() });
      }

      if (path.match(/^\/api\/rides\/[^/]+\/close$/) && method === "POST") {
        const rideId = path.split("/")[3];
        const ride = await env.DB.prepare("SELECT * FROM rides WHERE id = ?").bind(rideId).first();
        if (!ride) return errRes("Ride not found.", 404);
        if (ride.status !== "open") {
          const resp = { ok: true, ride: { ...ride, trip_no: await getTripNo(env, ride) }, already_closed: true, distance_m: ride.distance_m };
          return jsonRes(resp, 200);
        }
        const body = await request.json();
        const bike = await env.DB.prepare("SELECT * FROM bikes WHERE id = ?").bind(ride.bike_id).first();
        // Someone else had the vehicle: what their phone recorded counts, not this one.
        const lent = await closingOf(env.DB, rideId, body.at || nowIso());
        if (lent) Object.assign(body, lent.figures, body.distance_source === "manual_review" ? { distance_source: "manual_review" } : {});
        const hasOdoInput = body.odo_km !== undefined && body.odo_km !== null && String(body.odo_km).trim() !== "";
        let gpsDistM = body.gps_distance_m !== undefined && body.gps_distance_m !== null ? Math.max(0, Math.round(parseNum(body.gps_distance_m) ?? 0)) : ride.gps_distance_m;
        // Where the phone had no position the way was longer than a straight line (way.js).
        // Versions before 3.19.2 did not even count that.
        let guessM = null;
        if (!lent && gpsDistM && typeof body.track_polyline === "string" && body.track_polyline.length <= 200000) {
          const way = mend(body.track_polyline, await otherLines(env.DB, rideId), onlyHoles(body.track_polyline, body.gap_count));
          gpsDistM += way.longer_m + (body.holes_counted ? 0 : way.holes_m);
          guessM = way.guess_m || null;
        }
        body.idle_sec = stoodOf({ idle_sec: parseNum(body.idle_sec), elapsed_sec: parseNum(body.elapsed_sec), moving_sec: parseNum(body.moving_sec), paused_sec: parseNum(body.paused_sec) });

        let odoM = null;
        if (hasOdoInput) {
          odoM = kmToM(body.odo_km);
          if (odoM === null) return errRes("Enter a valid closing reading.");
          if (ride.start_odo_m !== null && ride.start_odo_m !== undefined && odoM < ride.start_odo_m) {
            return errRes(`Closing reading cannot be lower than start (${(ride.start_odo_m / 1000).toFixed(1)} km).`, 422);
          }
          const latest = await getLatestReading(env, ride.bike_id);
          if (latest && odoM < latest.odo_m) {
            return errRes(`Closing reading cannot be lower than last reading (${(latest.odo_m / 1000).toFixed(1)} km).`, 422);
          }
        } else if (ride.distance_mode === "odo_only") {
          return errRes("Enter a valid closing reading.");
        }

        const odoDistM = (odoM !== null && ride.start_odo_m !== null && ride.start_odo_m !== undefined)
          ? (odoM - ride.start_odo_m)
          : null;

        // Authoritative distance selection: in Both mode default to verified odo_distance_m unless rider explicitly picked GPS/manual
        let distanceSource = body.distance_source || null;
        let finalDistM = null;
        if (distanceSource === "manual_review" && body.manual_distance_km !== undefined) {
          finalDistM = kmToM(body.manual_distance_km);
        } else if (distanceSource === "gps" && gpsDistM !== null && gpsDistM !== undefined) {
          finalDistM = gpsDistM;
        } else if (odoDistM !== null) {
          finalDistM = odoDistM;
          distanceSource = "odo";
        } else if (gpsDistM !== null && gpsDistM !== undefined) {
          finalDistM = gpsDistM;
          distanceSource = "gps";
        } else {
          finalDistM = null;
          distanceSource = "unknown";
        }

        const fuelLogsRes = await env.DB.prepare("SELECT * FROM fuel_logs WHERE bike_id = ? ORDER BY filled_at DESC").bind(ride.bike_id).all();
        const fa = computeFuelAnalytics(bike || {}, fuelLogsRes.results || [], odoM);
        const rateThen = rateAt(fuelLogsRes.results || [], bike || {}, ride.start_at);
        const mileageUsed = parseNum(body.mileage_used_kmpl) ?? fa.active_mileage_kmpl;
        const fuelPriceUsed = body.fuel_price_used_paise !== undefined && body.fuel_price_used_paise !== null
          ? Math.round(parseNum(body.fuel_price_used_paise))
          : (body.fuel_price_rs !== undefined && body.fuel_price_rs !== "" ? rsToPaise(body.fuel_price_rs) : rateThen);
        const mileageBasis = body.mileage_basis || fa.mileage_basis;
        const { est_fuel_ml: estFuelMl, est_fuel_cost_paise: estFuelCostPaise } = computeFuelForDistance(finalDistM, mileageUsed, fuelPriceUsed);

        const ts = body.at || nowIso();
        const closeDate = toIstDateStr(ts);
        const closeMethod = body.close_method || (closeDate > ride.business_date ? "overnight_closed" : (distanceSource === "gps" ? "gps_end" : "manual"));
        let readingId = null;
        const stmts = [];
        if (odoM !== null) {
          readingId = uid("rdg");
          stmts.push(
            env.DB.prepare(`INSERT INTO readings (
              id, bike_id, odo_m, reading_at, business_date, source, ocr_raw_value, photo_key, note, created_at, updated_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`).bind(
              readingId, ride.bike_id, odoM, ts, closeDate,
              body.source || "manual", body.ocr_raw_value || null, body.photo_key || null,
              body.note || null, ts, ts
            )
          );
        }
        stmts.push(
          env.DB.prepare(`UPDATE rides SET
            end_reading_id = ?, end_odo_m = ?, end_at = ?, end_time_known = 1, end_place = ?,
            distance_m = ?, gps_distance_m = ?, odo_distance_m = ?, distance_source = ?,
            track_quality = ?, end_lat = ?, end_lng = ?,
            elapsed_sec = ?, moving_sec = ?, idle_sec = ?, paused_sec = ?, gap_count = ?, track_state = 'closed',
            mileage_used_kmpl = ?, fuel_price_used_paise = ?, mileage_basis = ?,
            est_fuel_ml = ?, est_fuel_cost_paise = ?,
            status = 'closed', close_method = ?, note = COALESCE(?, note),
            ride_purpose = COALESCE(?, ride_purpose), start_place = COALESCE(start_place, ?), track_polyline = COALESCE(?, track_polyline),
            start_lat = COALESCE(start_lat, ?), start_lng = COALESCE(start_lng, ?), stats_json = COALESCE(?, stats_json),
            version = version + 1, updated_at = ?
            WHERE id = ?`).bind(
            readingId, odoM, ts, body.place || ride.end_place || null,
            finalDistM, gpsDistM ?? null, odoDistM, distanceSource,
            body.track_quality || ride.track_quality || null,
            parseNum(body.end_lat), parseNum(body.end_lng),
            parseNum(body.elapsed_sec), parseNum(body.moving_sec), parseNum(body.idle_sec), parseNum(body.paused_sec),
            parseNum(body.gap_count) ?? ride.gap_count ?? 0,
            mileageUsed, fuelPriceUsed, mileageBasis,
            estFuelMl, estFuelCostPaise,
            closeMethod, body.note || null,
            ["personal", "rapido", "other_work"].includes(body.ride_purpose) ? body.ride_purpose : null,
            body.start_place || null,
            typeof body.track_polyline === "string" && body.track_polyline.length <= 200000 ? body.track_polyline : null,
            parseNum(body.start_lat), parseNum(body.start_lng), cleanStats(body.stats),
            ts, rideId
          )
        );
        if (lent) stmts.push(...lent.after);
        else if (guessM) stmts.push(env.DB.prepare("UPDATE rides SET gap_m = ? WHERE id = ?").bind(guessM, rideId));
        await env.DB.batch(stmts);
        const updated = await env.DB.prepare("SELECT * FROM rides WHERE id = ?").bind(rideId).first();
        await settleByTrip(env, updated);
        updated.trip_no = await getTripNo(env, updated);
        updated.stats = safeJsonParse(updated.stats_json, null);
        updated.usual = await usualFor(env, updated);
        const resp = { ok: true, ride: updated, distance_m: finalDistM, gps_distance_m: gpsDistM, odo_distance_m: odoDistM, distance_source: distanceSource };
        return jsonRes(resp);
      }

      if (path.match(/^\/api\/rides\/[^/]+$/) && method === "DELETE") {
        const rideId = path.split("/")[3];
        const ride = await env.DB.prepare("SELECT * FROM rides WHERE id = ?").bind(rideId).first();
        if (!ride) return jsonRes({ ok: true });
        await removeRide(env, ride);
        return jsonRes({ ok: true });
      }

      if (path.match(/^\/api\/rides\/[^/]+\/sync-summary$/) && method === "POST") {
        const rideId = path.split("/")[3];
        const ride = await env.DB.prepare("SELECT * FROM rides WHERE id = ?").bind(rideId).first();
        if (!ride) return errRes("Ride not found.", 404);
        const body = await request.json();
        const clientVersion = parseNum(body.expected_version);
        if (clientVersion !== null && clientVersion !== ride.version) {
          await env.DB.prepare(`INSERT INTO sync_conflicts (
            id, owner_id, entity_type, entity_id, server_version, client_version, server_json, client_json, resolved, created_at
          ) VALUES (?, 'owner', 'ride', ?, ?, ?, ?, ?, 0, ?)`).bind(
            uid("cnf"), rideId, ride.version, clientVersion, JSON.stringify(ride), JSON.stringify(body), nowIso()
          ).run();
          return errRes("Ride was updated on another device. Review conflict.", 409, { conflict: true, server_ride: ride });
        }
        const ts = nowIso();
        await env.DB.prepare(`UPDATE rides SET
          gps_distance_m = COALESCE(?, gps_distance_m),
          elapsed_sec = COALESCE(?, elapsed_sec),
          moving_sec = COALESCE(?, moving_sec),
          idle_sec = COALESCE(?, idle_sec),
          paused_sec = COALESCE(?, paused_sec),
          gap_count = COALESCE(?, gap_count),
          track_quality = COALESCE(?, track_quality),
          track_state = COALESCE(?, track_state),
          version = version + 1, updated_at = ?
          WHERE id = ?`).bind(
          parseNum(body.gps_distance_m), parseNum(body.elapsed_sec), parseNum(body.moving_sec),
          parseNum(body.idle_sec), parseNum(body.paused_sec), parseNum(body.gap_count),
          body.track_quality || null, body.track_state || null, ts, rideId
        ).run();
        return jsonRes({ ok: true, ride: await env.DB.prepare("SELECT * FROM rides WHERE id = ?").bind(rideId).first() });
      }

      if (path.match(/^\/api\/rides\/[^/]+\/correct$/) && method === "PUT") {
        const rideId = path.split("/")[3];
        const ride = await env.DB.prepare("SELECT * FROM rides WHERE id = ?").bind(rideId).first();
        if (!ride) return errRes("Ride not found.", 404);
        const body = await request.json();
        const clientVersion = parseNum(body.expected_version);
        if (clientVersion !== null && clientVersion !== ride.version) {
          await env.DB.prepare(`INSERT INTO sync_conflicts (
            id, owner_id, entity_type, entity_id, server_version, client_version, server_json, client_json, resolved, created_at
          ) VALUES (?, 'owner', 'ride', ?, ?, ?, ?, ?, 0, ?)`).bind(
            uid("cnf"), rideId, ride.version, clientVersion, JSON.stringify(ride), JSON.stringify(body), nowIso()
          ).run();
          return errRes("Ride changed on another device. Review conflict.", 409, { conflict: true, server_ride: ride });
        }
        const newEndM = body.end_odo_km !== undefined ? (body.end_odo_km === null || body.end_odo_km === "" ? null : kmToM(body.end_odo_km)) : ride.end_odo_m;
        const newStartM = body.start_odo_km !== undefined ? (body.start_odo_km === null || body.start_odo_km === "" ? null : kmToM(body.start_odo_km)) : ride.start_odo_m;
        if (newEndM !== null && newStartM !== null && newEndM < newStartM) return errRes("Closing reading cannot be lower than start.");
        const newOdoDistM = (newEndM !== null && newStartM !== null) ? (newEndM - newStartM) : null;
        const newGpsDistM = body.gps_distance_m !== undefined ? parseNum(body.gps_distance_m) : ride.gps_distance_m;
        const newSource = body.distance_source || (newOdoDistM !== null ? "odo" : ride.distance_source);
        const newDistM = body.distance_m !== undefined
          ? parseNum(body.distance_m)
          : (newSource === "gps" ? newGpsDistM : (newOdoDistM !== null ? newOdoDistM : newGpsDistM));
        const ts = nowIso();
        const reason = String(body.reason || "Manual edit").trim();
        const stmts = [
          env.DB.prepare(`UPDATE rides SET
            start_odo_m = ?, end_odo_m = ?, distance_m = ?, odo_distance_m = ?, gps_distance_m = ?, distance_source = ?,
            ride_purpose = ?, start_place = ?, end_place = ?,
            note = ?, is_corrected = 1, correction_note = ?, version = version + 1, updated_at = ?
            WHERE id = ?`).bind(
            newStartM, newEndM, newDistM, newOdoDistM, newGpsDistM, newSource,
            body.ride_purpose && ["personal", "rapido", "other_work"].includes(body.ride_purpose) ? body.ride_purpose : ride.ride_purpose,
            body.start_place !== undefined ? body.start_place : ride.start_place,
            body.end_place !== undefined ? body.end_place : ride.end_place,
            body.note !== undefined ? body.note : ride.note,
            reason, ts, rideId
          ),
        ];
        if (body.correction_mode === "linked" && ride.end_reading_id && newEndM !== null) {
          const nextRide = await env.DB.prepare(
            "SELECT * FROM rides WHERE start_reading_id = ? AND id != ?"
          ).bind(ride.end_reading_id, rideId).first();
          if (nextRide) {
            stmts.push(
              env.DB.prepare(`UPDATE rides SET start_odo_m = ?, distance_m = CASE WHEN end_odo_m IS NOT NULL THEN end_odo_m - ? ELSE NULL END, odo_distance_m = CASE WHEN end_odo_m IS NOT NULL THEN end_odo_m - ? ELSE NULL END, is_corrected = 1, correction_note = ?, version = version + 1, updated_at = ? WHERE id = ?`)
                .bind(newEndM, newEndM, newEndM, reason, ts, nextRide.id)
            );
          }
          stmts.push(env.DB.prepare("UPDATE readings SET odo_m = ?, updated_at = ? WHERE id = ?").bind(newEndM, ts, ride.end_reading_id));
        }
        await env.DB.batch(stmts);
        const after = await env.DB.prepare("SELECT * FROM rides WHERE id = ?").bind(rideId).first();
        await logAudit(env, "ride", rideId, "correct", ride, after, reason);
        return jsonRes({ ok: true, ride: after });
      }

      // ---------- Opt-in Encrypted Route Trace Chunks (Private R2) ----------
      if (path.match(/^\/api\/rides\/[^/]+\/trace-chunk$/) && method === "POST") {
        const rideId = path.split("/")[3];
        const ride = await env.DB.prepare("SELECT id, bike_id FROM rides WHERE id = ?").bind(rideId).first();
        if (!ride) return errRes("Ride not found.", 404);
        const body = await request.json();
        const chunkIndex = Math.max(0, Math.floor(parseNum(body.chunk_index) ?? 0));
        const b64 = String(body.ciphertext_base64 || "");
        if (!b64) return errRes("Missing encrypted trace chunk.");
        if (b64.length > 2 * 1024 * 1024) return errRes("Trace chunk exceeds 2 MB limit.", 413);
        const bin = atob(b64);
        const arr = new Uint8Array(bin.length);
        for (let i = 0; i < bin.length; i++) arr[i] = bin.charCodeAt(i);
        const key = `traces/${rideId}/chunk_${chunkIndex}.enc`;
        await env.MEDIA.put(key, arr.buffer, { httpMetadata: { contentType: "application/octet-stream" } });
        const id = uid("trc");
        await env.DB.prepare(`INSERT OR REPLACE INTO route_traces (
          id, ride_id, bike_id, owner_id, chunk_index, object_key, point_count, byte_size, encryption_algo, checksum_sha256, created_at
        ) VALUES (?, ?, ?, 'owner', ?, ?, ?, ?, ?, ?, ?)`).bind(
          id, rideId, ride.bike_id, chunkIndex, key,
          parseNum(body.point_count) ?? 0, arr.byteLength,
          body.encryption_algo || "AES-256-GCM", body.checksum_sha256 || null, nowIso()
        ).run();
        return jsonRes({ ok: true, id, chunk_index: chunkIndex, byte_size: arr.byteLength }, 201);
      }

      if (path.match(/^\/api\/rides\/[^/]+\/trace$/) && method === "DELETE") {
        const rideId = path.split("/")[3];
        const chunks = await env.DB.prepare("SELECT object_key FROM route_traces WHERE ride_id = ?").bind(rideId).all();
        for (const c of (chunks.results || [])) {
          if (env.MEDIA?.delete) await env.MEDIA.delete(c.object_key);
        }
        await env.DB.batch([
          env.DB.prepare("DELETE FROM route_traces WHERE ride_id = ?").bind(rideId),
          env.DB.prepare("UPDATE rides SET trace_deleted_at = ?, planned_polyline = NULL, track_polyline = NULL, updated_at = ? WHERE id = ?").bind(nowIso(), nowIso(), rideId),
        ]);
        return jsonRes({ ok: true, deleted_chunks: (chunks.results || []).length });
      }

      // ---------- Paid Ride Jobs (Rapido / Other work) ----------
      if (path.match(/^\/api\/rides\/[^/]+\/jobs$/) && method === "GET") {
        const rideId = path.split("/")[3];
        const res = await env.DB.prepare("SELECT * FROM ride_jobs WHERE ride_id = ? ORDER BY created_at ASC").bind(rideId).all();
        return jsonRes({ ok: true, jobs: res.results || [] });
      }

      if (path.match(/^\/api\/rides\/[^/]+\/jobs$/) && method === "POST") {
        const rideId = path.split("/")[3];
        const ride = await env.DB.prepare("SELECT * FROM rides WHERE id = ?").bind(rideId).first();
        if (!ride) return errRes("Ride not found.", 404);
        const body = await request.json();
        const clientId = body.client_id ? String(body.client_id).trim() : null;
        if (clientId) {
          const dup = await env.DB.prepare("SELECT * FROM ride_jobs WHERE client_id = ?").bind(clientId).first();
          if (dup) return jsonRes({ ok: true, id: dup.id, job: dup, idempotent_replay: true }, 200);
        }
        const bike = await env.DB.prepare("SELECT * FROM bikes WHERE id = ?").bind(ride.bike_id).first();
        const fuelLogs = await env.DB.prepare("SELECT * FROM fuel_logs WHERE bike_id = ? ORDER BY filled_at DESC").bind(ride.bike_id).all();
        const fa = computeFuelAnalytics(bike || {}, fuelLogs.results || [], ride.end_odo_m ?? ride.start_odo_m);

        const mileageUsed = parseNum(body.mileage_used_kmpl) ?? ride.mileage_used_kmpl ?? fa.active_mileage_kmpl;
        const fuelPriceUsed = body.fuel_price_used_paise !== undefined && body.fuel_price_used_paise !== null
          ? Math.round(parseNum(body.fuel_price_used_paise))
          : (body.fuel_price_rs !== undefined && body.fuel_price_rs !== "" ? rsToPaise(body.fuel_price_rs) : (ride.fuel_price_used_paise ?? fa.active_fuel_price_paise));

        const isNetPayout = body.is_net_payout ? 1 : 0;
        const grossPaise = body.gross_fare_paise !== undefined ? Math.round(parseNum(body.gross_fare_paise) ?? 0) : (rsToPaise(body.gross_fare ?? 0) ?? 0);
        const tipsPaise = body.tips_paise !== undefined ? Math.round(parseNum(body.tips_paise) ?? 0) : (rsToPaise(body.tips ?? 0) ?? 0);
        const incentivePaise = body.incentive_paise !== undefined ? Math.round(parseNum(body.incentive_paise) ?? 0) : (rsToPaise(body.incentive ?? 0) ?? 0);
        const deductionsPaise = body.deductions_paise !== undefined ? Math.round(parseNum(body.deductions_paise) ?? 0) : (rsToPaise(body.deductions ?? 0) ?? 0);
        const tollsPaise = body.tolls_paise !== undefined ? Math.round(parseNum(body.tolls_paise) ?? 0) : (rsToPaise(body.tolls ?? 0) ?? 0);
        const parkingPaise = body.parking_paise !== undefined ? Math.round(parseNum(body.parking_paise) ?? 0) : (rsToPaise(body.parking ?? 0) ?? 0);
        const otherCostPaise = body.other_cost_paise !== undefined ? Math.round(parseNum(body.other_cost_paise) ?? 0) : (rsToPaise(body.other_cost ?? 0) ?? 0);
        const cashPaise = body.cash_received_paise !== undefined ? Math.round(parseNum(body.cash_received_paise) ?? 0) : (rsToPaise(body.cash_received ?? 0) ?? 0);
        const pickupM = body.pickup_m !== undefined ? Math.round(parseNum(body.pickup_m) ?? 0) : (kmToM(body.pickup_km ?? 0) ?? 0);
        const paidM = body.paid_m !== undefined ? Math.round(parseNum(body.paid_m) ?? 0) : (kmToM(body.paid_km ?? 0) ?? 0);
        const emptyReturnM = body.empty_return_m !== undefined ? Math.round(parseNum(body.empty_return_m) ?? 0) : (kmToM(body.empty_return_km ?? 0) ?? 0);

        const econ = computeJobEconomics({
          gross_fare_paise: grossPaise,
          tips_paise: tipsPaise,
          incentive_paise: incentivePaise,
          deductions_paise: deductionsPaise,
          tolls_paise: tollsPaise,
          parking_paise: parkingPaise,
          other_cost_paise: otherCostPaise,
          pickup_m: pickupM,
          paid_m: paidM,
          empty_return_m: emptyReturnM,
        }, mileageUsed, fuelPriceUsed);

        const jobId = uid("job");
        const ts = nowIso();
        await env.DB.prepare(`INSERT INTO ride_jobs (
          id, ride_id, bike_id, owner_id, client_id, platform, business_date,
          gross_fare_paise, is_net_payout, tips_paise, incentive_paise, deductions_paise,
          tolls_paise, parking_paise, other_cost_paise, cash_received_paise,
          pickup_m, paid_m, empty_return_m, wait_sec, duration_sec,
          mileage_used_kmpl, fuel_price_used_paise, est_fuel_ml, est_fuel_cost_paise,
          net_receipts_paise, net_earnings_paise, payment_mode, screenshot_key,
          started_at, ended_at, note, created_at, updated_at
        ) VALUES (?, ?, ?, 'owner', ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`).bind(
          jobId, rideId, ride.bike_id, clientId,
          body.platform || ride.ride_purpose || "rapido",
          body.business_date || ride.business_date,
          grossPaise, isNetPayout, tipsPaise, incentivePaise, deductionsPaise,
          tollsPaise, parkingPaise, otherCostPaise, cashPaise,
          pickupM, paidM, emptyReturnM,
          Math.max(0, Math.round(parseNum(body.wait_sec) ?? 0)),
          Math.max(0, Math.round(parseNum(body.duration_sec) ?? 0)),
          mileageUsed, fuelPriceUsed, econ.est_fuel_ml, econ.est_fuel_cost_paise,
          econ.net_receipts_paise, econ.net_earnings_paise,
          body.payment_mode || "UPI", body.screenshot_key || null,
          body.started_at || null, body.ended_at || null, body.note || null, ts, ts
        ).run();

        // Check whether job legs exceed recorded ride distance (warn only, never block)
        const sumJobs = await env.DB.prepare(
          "SELECT COALESCE(SUM(pickup_m + paid_m + empty_return_m), 0) AS work_m, COALESCE(SUM(net_receipts_paise), 0) AS rcpt, COALESCE(SUM(deductions_paise), 0) AS ded, COALESCE(SUM(tolls_paise + parking_paise + other_cost_paise), 0) AS direct_cost, COALESCE(SUM(net_earnings_paise), 0) AS net_earn FROM ride_jobs WHERE ride_id = ?"
        ).bind(rideId).first();
        await env.DB.prepare(
          "UPDATE rides SET gross_receipts_paise = ?, deductions_paise = ?, direct_expenses_paise = ?, net_earnings_paise = ?, updated_at = ? WHERE id = ?"
        ).bind(sumJobs?.rcpt || 0, sumJobs?.ded || 0, sumJobs?.direct_cost || 0, sumJobs?.net_earn ?? null, ts, rideId).run();

        const created = await env.DB.prepare("SELECT * FROM ride_jobs WHERE id = ?").bind(jobId).first();
        const exceedsRide = ride.distance_m !== null && ride.distance_m !== undefined && (sumJobs?.work_m || 0) > ride.distance_m;
        const resp = { ok: true, id: jobId, job: created, economics: econ, exceeds_ride_distance: exceedsRide };
        return jsonRes(resp, 201);
      }

      if (path.match(/^\/api\/rides\/[^/]+\/jobs\/[^/]+$/) && method === "DELETE") {
        const parts = path.split("/");
        const rideId = parts[3];
        const jobId = parts[5];
        await env.DB.prepare("DELETE FROM ride_jobs WHERE id = ? AND ride_id = ?").bind(jobId, rideId).run();
        const sumJobs = await env.DB.prepare(
          "SELECT COALESCE(SUM(net_receipts_paise), 0) AS rcpt, COALESCE(SUM(deductions_paise), 0) AS ded, COALESCE(SUM(tolls_paise + parking_paise + other_cost_paise), 0) AS direct_cost, SUM(net_earnings_paise) AS net_earn FROM ride_jobs WHERE ride_id = ?"
        ).bind(rideId).first();
        await env.DB.prepare(
          "UPDATE rides SET gross_receipts_paise = ?, deductions_paise = ?, direct_expenses_paise = ?, net_earnings_paise = ?, updated_at = ? WHERE id = ?"
        ).bind(sumJobs?.rcpt || 0, sumJobs?.ded || 0, sumJobs?.direct_cost || 0, sumJobs?.net_earn ?? null, nowIso(), rideId).run();
        return jsonRes({ ok: true });
      }

      // ---------- Ride Direct Expenses ----------
      if (path.match(/^\/api\/rides\/[^/]+\/expenses$/) && method === "POST") {
        const rideId = path.split("/")[3];
        const ride = await env.DB.prepare("SELECT * FROM rides WHERE id = ?").bind(rideId).first();
        if (!ride) return errRes("Ride not found.", 404);
        const body = await request.json();
        const amountPaise = body.amount_paise !== undefined ? Math.round(parseNum(body.amount_paise) ?? 0) : (rsToPaise(body.amount) ?? 0);
        if (!amountPaise || amountPaise <= 0) return errRes("Expense amount must be greater than zero.");
        const dup = body.client_id ? await env.DB.prepare("SELECT * FROM ride_expenses WHERE client_id = ?").bind(body.client_id).first() : null;
        if (dup) return jsonRes({ ok: true, id: dup.id, expense: dup, idempotent_replay: true });
        const id = uid("exp");
        const ts = nowIso();
        await env.DB.prepare(`INSERT INTO ride_expenses (
          id, ride_id, bike_id, owner_id, client_id, category, amount_paise, business_date, payment_mode, receipt_photo_key, note, created_at, updated_at
        ) VALUES (?, ?, ?, 'owner', ?, ?, ?, ?, ?, ?, ?, ?, ?)`).bind(
          id, rideId, ride.bike_id, body.client_id || null,
          body.category || "other", amountPaise, body.business_date || ride.business_date,
          body.payment_mode || "UPI", body.receipt_photo_key || null, body.note || null, ts, ts
        ).run();
        return jsonRes({ ok: true, id, expense: await env.DB.prepare("SELECT * FROM ride_expenses WHERE id = ?").bind(id).first() }, 201);
      }

      if (path.match(/^\/api\/rides\/[^/]+\/expenses\/[^/]+$/) && method === "DELETE") {
        const parts = path.split("/");
        await env.DB.prepare("DELETE FROM ride_expenses WHERE id = ? AND ride_id = ?").bind(parts[5], parts[3]).run();
        return jsonRes({ ok: true });
      }

      // ---------- Trips of a month, a page at a time, with the figures of the whole month ----------
      if (path === "/api/history" && method === "GET" && url.searchParams.has("page")) {
        const bikeId = url.searchParams.get("bike_id") || "";
        const month = url.searchParams.get("month") || todayIst().slice(0, 7);
        return jsonRes({ ok: true, month, ...(await tripPage(env, bikeId, month, url.searchParams.get("page"), url.searchParams.get("after"))) });
      }

      // ---------- History as earlier app versions read it: everything of a month ----------
      if (path === "/api/history" && method === "GET") {
        const bikeId = url.searchParams.get("bike_id");
        const month = url.searchParams.get("month") || "";
        const where = [bikeId && "bike_id = ?", month && DURING].filter(Boolean).join(" AND ") || "1=1";
        const args = [...(bikeId ? [bikeId] : []), ...(month ? during(month) : [])];
        const most = (n) => (month ? "" : ` LIMIT ${n}`);
        const list = (table, module, sql) => env.part(`days:${module}:${bikeId || "*"}:${month}`, [`${bikeId || "*"}|${module}|${month || "*"}`],
          async () => (await env.DB.prepare(`SELECT * FROM ${table} WHERE ${where} ORDER BY business_date DESC, ${sql}`).bind(...args).all()).results || []);
        const [rides, fuel, bills, expenses] = await Promise.all([
          list("rides", "rides", `start_at DESC, id DESC${most(600)}`).then(tripRows),
          list("fuel_logs", "fuel", `filled_at DESC${most(200)}`),
          list("maintenance_bills", "bills", `created_at DESC${most(200)}`),
          list("ride_expenses", "expenses", `created_at DESC${most(200)}`),
        ]);

        const byDate = {};
        const push = (d, item) => { (byDate[d] ||= []).push(item); };
        for (const r of rides) push(r.business_date, r);
        for (const f of fuel) push(f.business_date, { kind: "fuel", ...f });
        for (const b of bills) push(b.business_date, { kind: "bill", ...b });
        for (const e of expenses) push(e.business_date, { kind: "expense", ...e });

        const groups = Object.keys(byDate).sort((a, b) => b.localeCompare(a)).map((date) => ({
          date,
          items: byDate[date],
          total_distance_m: byDate[date].filter((x) => x.kind === "ride" && x.distance_m).reduce((s, x) => s + x.distance_m, 0),
          total_spend_paise: byDate[date].reduce((s, x) => s + (x.kind === "fuel" ? x.amount_paise : x.kind === "bill" ? x.total_paise : x.kind === "expense" ? x.amount_paise : 0), 0),
        }));
        return jsonRes({ ok: true, groups });
      }

      // ---------- Trips by month ----------
      if (path === "/api/trips/months" && method === "GET") {
        const bikeId = url.searchParams.get("bike_id") || "";
        const res = await env.DB.prepare(
          `SELECT substr(business_date, 1, 7) AS month, COUNT(*) AS trips, COUNT(DISTINCT business_date) AS days,
             COALESCE(SUM(distance_m), 0) AS distance_m, COALESCE(SUM(est_fuel_cost_paise), 0) AS fuel_cost_paise
           FROM rides WHERE bike_id = ? AND status != 'open' GROUP BY month ORDER BY month DESC`
        ).bind(bikeId).all();
        return jsonRes({ ok: true, months: res.results || [] });
      }

      // ---------- Transactions: all money in and out, in one list ----------
      if (path === "/api/transactions" && method === "GET") {
        const bikeId = url.searchParams.get("bike_id") || "";
        const month = url.searchParams.get("month") || "";
        const q = (table, module, sql, { period = month, args = month ? during(month) : [], and = month ? `AND ${DURING}` : "" } = {}) => env.part(
          `money:${table}:${bikeId}:${month}`, [`${bikeId}|${module}|${period || "*"}`],
          async () => (await env.DB.prepare(sql.replace("{}", and)).bind(bikeId, ...args).all()).results || []);
        const [fuel, bills, items, exps, docs, jobs, income] = await Promise.all([
          q("fuel_logs", "fuel", "SELECT * FROM fuel_logs WHERE bike_id = ? {}"),
          q("maintenance_bills", "bills", "SELECT * FROM maintenance_bills WHERE bike_id = ? {}"),
          q("maintenance_items", "bills", "SELECT * FROM maintenance_items WHERE bike_id = ? {} ORDER BY created_at ASC, rowid ASC"),
          q("ride_expenses", "expenses", "SELECT * FROM ride_expenses WHERE bike_id = ? {}"),
          // Its date is worked out from two columns, so no index helps.
          q("documents", "documents", "SELECT * FROM documents WHERE bike_id = ? AND " + PAPER_DATE + " LIKE ? AND cost_paise > 0", { period: "*", args: [`${month}%`] }),
          q("ride_jobs", "jobs", "SELECT * FROM ride_jobs WHERE bike_id = ? {}"),
          q("income_entries", "income", "SELECT * FROM income_entries WHERE bike_id = ? {}"),
        ]);
        const photos = (...keys) => keys.filter(Boolean);
        const itemsOf = Map.groupBy(items, (i) => i.bill_id);
        const entries = [
          ...fuel.map((f) => ({
            id: f.id, kind: "fuel", direction: "out", date: f.business_date, at: f.filled_at, amount_paise: f.amount_paise,
            title: f.pump_name || "Petrol", qty_ml: f.qty_ml, rate_paise: f.rate_paise, is_full_tank: f.is_full_tank,
            odo_m: f.odo_m, note: f.note, photos: photos(f.receipt_photo_key, f.pump_photo_key, f.meter_photo_key),
          })),
          ...bills.map((b) => ({
            id: b.id, kind: "maintenance", direction: "out", date: b.business_date, at: b.created_at, amount_paise: b.total_paise,
            title: b.vendor_name || "Maintenance", labour_paise: b.labour_paise, discount_paise: b.discount_paise,
            other_charges_paise: b.other_charges_paise, odo_m: b.odo_m, note: b.note, photos: photos(b.bill_photo_key),
            items: (itemsOf.get(b.id) || []).map((i) => ({
              name: i.item_name, qty: i.qty, unit_rate_paise: i.unit_rate_paise, total_paise: i.line_total_paise,
              warranty_end_date: i.warranty_end_date,
            })),
          })),
          ...exps.map((e) => ({
            id: e.id, kind: "expense", direction: "out", date: e.business_date, at: e.created_at, amount_paise: e.amount_paise,
            title: e.category, note: e.note, ride_id: e.ride_id, photos: photos(e.receipt_photo_key),
          })),
          ...docs.map((d) => ({
            id: d.id, kind: "document", direction: "out", date: (d.issue_date || d.created_at).slice(0, 10), at: d.created_at,
            amount_paise: d.cost_paise, title: d.title, note: d.note, photos: photos(d.file_key),
          })),
          ...jobs.map((j) => ({
            id: j.id, kind: "job", direction: "in", date: j.business_date, at: j.created_at, amount_paise: j.net_receipts_paise,
            title: j.platform, note: j.note, ride_id: j.ride_id, photos: photos(j.screenshot_key),
          })),
          ...income.map((i) => ({
            id: i.id, kind: "income", direction: "in", date: i.business_date, at: i.received_at, amount_paise: i.amount_paise,
            title: i.source, note: i.note, ride_id: i.ride_id, photos: photos(i.photo_key),
          })),
        ].sort((a, b) => b.date.localeCompare(a.date) || String(b.at).localeCompare(String(a.at)));
        const sum = (rows, key) => rows.reduce((t, r) => t + (r[key] || 0), 0);
        const other = sum(exps, "amount_paise") + sum(docs, "cost_paise") + jobs.reduce((t, j) => t + j.tolls_paise + j.parking_paise + j.other_cost_paise, 0);
        const totals = {
          fuel_paise: sum(fuel, "amount_paise"), maint_paise: sum(bills, "total_paise"), other_paise: other,
          income_paise: sum(jobs, "net_receipts_paise") + sum(income, "amount_paise"),
        };
        totals.spent_paise = totals.fuel_paise + totals.maint_paise + totals.other_paise;
        return jsonRes({ ok: true, month, entries, totals });
      }

      // ---------- Entries that may have been saved twice. Only shown; nothing is removed. ----------
      if (path === "/api/duplicates" && method === "GET") {
        return jsonRes({ ok: true, groups: await lookAlikes(env, url.searchParams.get("bike_id") || "") });
      }

      if (path === "/api/income" && method === "POST") {
        const body = await request.json();
        const source = String(body.source || "").trim().slice(0, 80);
        const amount = rsToPaise(body.amount);
        if (!source) return errRes("Enter where the money came from.");
        if (!amount || amount <= 0) return errRes("Enter the amount.");
        const bike = await env.DB.prepare("SELECT id FROM bikes WHERE id = ?").bind(body.bike_id || "").first();
        if (!bike) return errRes("Bike not found.", 404);
        const clientId = body.client_id ? String(body.client_id) : null;
        const dup = clientId ? await env.DB.prepare("SELECT id FROM income_entries WHERE client_id = ?").bind(clientId).first() : null;
        if (dup) return jsonRes({ ok: true, id: dup.id, idempotent_replay: true });
        const ts = nowIso();
        const at = body.received_at || ts;
        const id = uid("inc");
        await env.DB.prepare(`INSERT INTO income_entries
          (id, bike_id, client_id, ride_id, source, amount_paise, business_date, received_at, payment_mode, photo_key, note, created_at, updated_at)
          VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`).bind(
          id, bike.id, clientId, body.ride_id || null, source, amount, body.business_date || toIstDateStr(at), at,
          body.payment_mode || "UPI", body.photo_key || null, body.note || null, ts, ts
        ).run();
        return jsonRes({ ok: true, id }, 201);
      }

      if (path.startsWith("/api/income/") && method === "DELETE") {
        await env.DB.prepare("DELETE FROM income_entries WHERE id = ?").bind(path.split("/")[3]).run();
        return jsonRes({ ok: true });
      }

      if (path === "/api/income/sources" && method === "GET") {
        const res = await env.DB.prepare(
          "SELECT source, COUNT(*) AS n FROM income_entries GROUP BY source ORDER BY n DESC, MAX(created_at) DESC LIMIT 12"
        ).all();
        return jsonRes({ ok: true, sources: (res.results || []).map((r) => r.source) });
      }

      // Bike expenses that need no trip: parking, washing, accessories, fines.
      if (path === "/api/expenses" && method === "POST") {
        const body = await request.json();
        const amount = rsToPaise(body.amount);
        if (!amount || amount <= 0) return errRes("Enter the amount.");
        const bike = await env.DB.prepare("SELECT id FROM bikes WHERE id = ?").bind(body.bike_id || "").first();
        if (!bike) return errRes("Bike not found.", 404);
        const clientId = body.client_id ? String(body.client_id) : null;
        const dup = clientId ? await env.DB.prepare("SELECT id FROM ride_expenses WHERE client_id = ?").bind(clientId).first() : null;
        if (dup) return jsonRes({ ok: true, id: dup.id, idempotent_replay: true });
        const ts = nowIso();
        const id = uid("exp");
        await env.DB.prepare(`INSERT INTO ride_expenses
          (id, ride_id, bike_id, client_id, category, amount_paise, business_date, payment_mode, receipt_photo_key, note, created_at, updated_at)
          VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`).bind(
          id, body.ride_id || null, bike.id, clientId, String(body.category || "other").trim().slice(0, 60) || "other", amount,
          body.business_date || todayIst(), body.payment_mode || "UPI", body.receipt_photo_key || null, body.note || null, ts, ts
        ).run();
        return jsonRes({ ok: true, id }, 201);
      }

      if (path.startsWith("/api/expenses/") && method === "DELETE") {
        await env.DB.prepare("DELETE FROM ride_expenses WHERE id = ?").bind(path.split("/")[3]).run();
        return jsonRes({ ok: true });
      }

      // ---------- Fuel Logs (nullable odo_m for GPS-only bikes) ----------
      if (path === "/api/fuel" && method === "GET") {
        const bikeId = url.searchParams.get("bike_id");
        const month = url.searchParams.get("month") || "";
        const bike = bikeId ? await env.DB.prepare("SELECT * FROM bikes WHERE id = ?").bind(bikeId).first() : null;
        const sql = bikeId
          ? `SELECT * FROM fuel_logs WHERE bike_id = ? ${month ? "AND business_date LIKE ?" : ""} ORDER BY business_date DESC, COALESCE(odo_m, -1) DESC, filled_at DESC`
          : `SELECT * FROM fuel_logs ${month ? "WHERE business_date LIKE ?" : ""} ORDER BY business_date DESC, filled_at DESC${month ? "" : " LIMIT 200"}`;
        const args = [...(bikeId ? [bikeId] : []), ...(month ? [month + "%"] : [])];
        const logsRes = await env.DB.prepare(sql).bind(...args).all();
        const logs = logsRes.results || [];
        let analytics = null;
        if (bike) {
          const allLogs = await env.DB.prepare("SELECT * FROM fuel_logs WHERE bike_id = ? ORDER BY filled_at DESC").bind(bike.id).all();
          const latest = await getLatestReading(env, bike.id);
          const latestOdo = latest ? latest.odo_m : (bike.meter_working === 0 ? null : bike.initial_odo_m);
          analytics = computeFuelAnalytics(bike, allLogs.results || [], latestOdo);
        }
        return jsonRes({ ok: true, fuel_logs: logs, analytics });
      }

      if (path === "/api/fuel" && method === "POST") {
        const body = await request.json();
        const bikeId = body.bike_id;
        const bike = await env.DB.prepare("SELECT * FROM bikes WHERE id = ?").bind(bikeId).first();
        if (!bike) return errRes("Bike not found.", 404);

        // Someone who uses the vehicle too (people.js), when they paid.
        const paidBy = body.paid_by ? (await env.DB.prepare("SELECT id FROM people WHERE id = ? AND bike_id = ?").bind(String(body.paid_by), bike.id).first())?.id ?? null : null;
        const clientId = body.client_id ? String(body.client_id).trim() : null;
        if (clientId) {
          const dup = await env.DB.prepare("SELECT * FROM fuel_logs WHERE client_id = ?").bind(clientId).first();
          if (dup) return jsonRes({ ok: true, id: dup.id, fuel_log: dup, idempotent_replay: true }, 200);
        }

        const hasOdoInput = body.odo_km !== undefined && body.odo_km !== null && String(body.odo_km).trim() !== "";
        const odoM = hasOdoInput ? kmToM(body.odo_km) : null;
        if (hasOdoInput && (odoM === null || odoM < 0)) return errRes("Enter a valid odometer reading.");
        if (!hasOdoInput && !body.paid_by && bike.distance_mode === "odo_only") return errRes("Enter a valid odometer reading.");

        let qtyMl = lToMl(body.qty_l);
        let ratePaise = rsToPaise(body.rate);
        let amountPaiseInput = (body.amount !== undefined && body.amount !== "" && body.amount !== null) ? rsToPaise(body.amount) : null;

        // Derive the third value from any two provided fuel inputs (rounded once to paise/mL)
        if (!qtyMl && ratePaise && ratePaise > 0 && amountPaiseInput && amountPaiseInput > 0) {
          qtyMl = Math.round((amountPaiseInput / ratePaise) * 1000);
        } else if (!ratePaise && qtyMl && qtyMl > 0 && amountPaiseInput && amountPaiseInput > 0) {
          ratePaise = Math.round(amountPaiseInput / (qtyMl / 1000));
        }

        if (!qtyMl || qtyMl <= 0) return errRes("Fuel quantity must be greater than zero.");
        if (!ratePaise || ratePaise <= 0) return errRes("Enter the fuel rate per litre.");
        if (bike.tank_capacity_ml && qtyMl > bike.tank_capacity_ml * 1.1) {
          return errRes(`Fuel qty exceeds tank size (${(bike.tank_capacity_ml / 1000).toFixed(1)} L). Please verify.`, 422);
        }
        const computedAmountPaise = Math.round((qtyMl / 1000) * ratePaise);
        const amountPaise = amountPaiseInput !== null ? amountPaiseInput : computedAmountPaise;
        const ts = body.filled_at || nowIso();
        const businessDate = body.business_date || toIstDateStr(ts);
        const openRide = await getOpenRide(env, bikeId);
        const rideId = body.ride_id || (openRide ? openRide.id : null);
        const fuelId = uid("fuel");
        const sentTotalM = parseNum(body.gps_total_m);
        await firstReading(env, bikeId, odoM, ts);
        const latestReading = await getLatestReading(env, bikeId);
        // With the meter read every day the distance between two fills is known without a reading at the pump.
        const daily = odoM === null && !!(await env.DB.prepare("SELECT 1 AS x FROM readings WHERE bike_id = ? AND source IN ('day_start', 'day_close') AND reading_at > ? LIMIT 1").bind(bikeId, new Date(Date.parse(ts) - 36 * 3600e3).toISOString()).first());
        // Without a meter reading the fill is placed by the distance tracked so far.
        const positionM = odoM !== null ? null : (sentTotalM ?? await getCurrentOdoM(env, bike, latestReading));
        const distanceBasis = odoM !== null ? "odo" : "gps_estimate";

        if (body.pump_name) {
          await upsertVendor(env, body.pump_name, "pump", null, body.place || null);
        }

        const stmts = [];
        let readingId = null;
        if (odoM !== null) {
          readingId = uid("rdg");
          stmts.push(
            env.DB.prepare(`INSERT INTO readings (
              id, bike_id, odo_m, reading_at, business_date, source, photo_key, note, created_at, updated_at
            ) VALUES (?, ?, ?, ?, ?, 'refuel', ?, ?, ?, ?)`).bind(
              readingId, bikeId, odoM, ts, businessDate, body.meter_photo_key || null, "Refuel reading", ts, ts
            )
          );
        }
        stmts.push(
          env.DB.prepare(`INSERT INTO fuel_logs (
            id, bike_id, owner_id, ride_id, reading_id, odo_m, gps_total_m, distance_basis, est_cycle_coverage,
            business_date, filled_at, pump_name, place,
            qty_ml, rate_paise, computed_amount_paise, amount_paise, amount_diff_reason,
            is_full_tank, payment_mode, meter_photo_key, pump_photo_key, receipt_photo_key,
            note, client_id, paid_by, created_at, updated_at
          ) VALUES (?, ?, 'owner', ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`).bind(
            fuelId, bikeId, rideId, readingId, odoM, positionM, distanceBasis,
            body.est_cycle_coverage || (odoM !== null || daily ? "complete" : "unknown"),
            businessDate, ts, body.pump_name || null, body.place || null, qtyMl, ratePaise,
            computedAmountPaise, amountPaise, body.amount_diff_reason || null, body.is_full_tank ? 1 : 0,
            body.payment_mode || "UPI", body.meter_photo_key || null, body.pump_photo_key || null,
            body.receipt_photo_key || null, body.note || null, clientId, paidBy, ts, ts
          )
        );
        await env.DB.batch(stmts);
        await repriceRides(env, bikeId, businessDate, ts);
        const created = await env.DB.prepare("SELECT * FROM fuel_logs WHERE id = ?").bind(fuelId).first();
        const resp = { ok: true, id: fuelId, fuel_log: created, ride_kept_open: !!openRide };
        return jsonRes(resp, 201);
      }

      if (path.startsWith("/api/fuel/") && method === "DELETE") {
        const id = path.split("/")[3];
        const log = await env.DB.prepare("SELECT * FROM fuel_logs WHERE id = ?").bind(id).first();
        if (log) {
          await env.DB.batch([
            env.DB.prepare("DELETE FROM fuel_logs WHERE id = ?").bind(id),
            // Its odometer reading goes with it, so a mistyped one can be corrected.
            env.DB.prepare("DELETE FROM readings WHERE id = ? AND source = 'refuel'").bind(log.reading_id || ""),
          ]);
          await repriceRides(env, log.bike_id, log.business_date, log.filled_at || "");
        }
        return jsonRes({ ok: true });
      }

      // ---------- Auto-built Vendors & Items ----------
      if (path === "/api/vendors" && method === "GET") {
        const q = normName(url.searchParams.get("q") || "");
        const type = url.searchParams.get("type") || "";
        const res = await env.DB.prepare(
          `SELECT * FROM vendors WHERE 1=1 ${q ? "AND normalized_name LIKE ?" : ""} ${type ? "AND vendor_type = ?" : ""} ORDER BY use_count DESC, last_used_at DESC LIMIT 100`
        ).bind(...(q ? [`%${q}%`] : []), ...(type ? [type] : [])).all();
        return jsonRes({ ok: true, vendors: res.results || [] });
      }

      if (path === "/api/vendors" && method === "POST") {
        const body = await request.json();
        const id = await upsertVendor(env, body.name, body.vendor_type || "garage", body.phone, body.place);
        if (!id) return errRes("Enter vendor name.");
        return jsonRes({ ok: true, id, vendor: await env.DB.prepare("SELECT * FROM vendors WHERE id = ?").bind(id).first() }, 201);
      }

      if (path === "/api/items" && method === "GET") {
        const q = normName(url.searchParams.get("q") || "");
        const res = await env.DB.prepare(
          `SELECT * FROM items ${q ? "WHERE normalized_name LIKE ?" : ""} ORDER BY use_count DESC, last_used_at DESC LIMIT 150`
        ).bind(...(q ? [`%${q}%`] : [])).all();
        return jsonRes({ ok: true, items: res.results || [] });
      }

      if (path === "/api/items" && method === "POST") {
        const body = await request.json();
        const id = await upsertItem(env, body.name, body.category || "part", body.default_brand, body.last_rate ? rsToPaise(body.last_rate) : null);
        if (!id) return errRes("Enter item name.");
        return jsonRes({ ok: true, id, item: await env.DB.prepare("SELECT * FROM items WHERE id = ?").bind(id).first() }, 201);
      }

      // ---------- Maintenance & Parts Bills ----------
      if (path === "/api/maintenance" && method === "GET") {
        const bikeId = url.searchParams.get("bike_id");
        const month = url.searchParams.get("month") || "";
        const sql = bikeId
          ? `SELECT * FROM maintenance_bills WHERE bike_id = ? ${month ? "AND business_date LIKE ?" : ""} ORDER BY business_date DESC, created_at DESC`
          : `SELECT * FROM maintenance_bills ${month ? "WHERE business_date LIKE ?" : ""} ORDER BY business_date DESC, created_at DESC${month ? "" : " LIMIT 200"}`;
        const args = [...(bikeId ? [bikeId] : []), ...(month ? [month + "%"] : [])];
        const billsRes = await env.DB.prepare(sql).bind(...args).all();
        const bills = billsRes.results || [];
        const itemsRes = await env.DB.prepare(
          `SELECT * FROM maintenance_items WHERE bill_id IN (SELECT id FROM (${sql})) ORDER BY business_date DESC`
        ).bind(...args).all();
        const byBill = {};
        for (const it of (itemsRes.results || [])) (byBill[it.bill_id] ||= []).push(it);
        const full = bills.map((b) => ({ ...b, items: byBill[b.id] || [] }));
        return jsonRes({ ok: true, bills: full });
      }

      if (path === "/api/maintenance" && method === "POST") {
        const body = await request.json();
        const bikeId = body.bike_id;
        if (!bikeId) return errRes("Please select a bike.");
        if (!(await env.DB.prepare("SELECT 1 FROM bikes WHERE id = ?").bind(bikeId).first())) return errRes("Bike not found.", 404);
        const rawItems = Array.isArray(body.items) ? body.items.filter((i) => i && String(i.item_name || "").trim()) : [];
        const clientId = body.client_id ? String(body.client_id).trim() : null;
        const dup = clientId ? await env.DB.prepare("SELECT id, total_paise FROM maintenance_bills WHERE client_id = ?").bind(clientId).first() : null;
        if (dup) return jsonRes({ ok: true, id: dup.id, total_paise: dup.total_paise, idempotent_replay: true });
        if (rawItems.length === 0 && !parseNum(body.labour) && !parseNum(body.other_charges)) {
          return errRes("Add at least one part or labour charge.");
        }
        const ts = nowIso();
        const businessDate = body.business_date || todayIst();
        const odoM = body.odo_km !== undefined && body.odo_km !== "" && body.odo_km !== null ? kmToM(body.odo_km) : null;
        const vendorId = body.vendor_name ? await upsertVendor(env, body.vendor_name, "garage", body.vendor_phone || null, body.vendor_place || null) : null;

        let partsTotalPaise = 0;
        const itemRows = [];
        for (const it of rawItems) {
          const qty = parseNum(it.qty) ?? 1;
          const unitRatePaise = rsToPaise(it.unit_rate ?? 0) ?? 0;
          const lineTotalPaise = Math.round(qty * unitRatePaise);
          partsTotalPaise += lineTotalPaise;
          const itemId = await upsertItem(env, it.item_name, it.category || "part", it.brand || null, unitRatePaise || null);
          const warrantyMonths = parseNum(it.warranty_months);
          const warrantyEnd = warrantyMonths ? addDays(businessDate, Math.round(warrantyMonths * 30)) : null;
          itemRows.push({
            id: uid("mit"), itemId, name: String(it.item_name).trim(), brand: it.brand || null,
            part_number: it.part_number || null, qty, unitRatePaise, lineTotalPaise,
            warrantyMonths, warrantyEnd,
          });
        }

        const labourPaise = rsToPaise(body.labour ?? 0) ?? 0;
        const otherPaise = rsToPaise(body.other_charges ?? 0) ?? 0;
        const discountPaise = rsToPaise(body.discount ?? 0) ?? 0;
        const totalPaise = Math.max(0, partsTotalPaise + labourPaise + otherPaise - discountPaise);
        const billId = uid("bill");

        await firstReading(env, bikeId, odoM, ts);
        const stmts = [
          env.DB.prepare(`INSERT INTO maintenance_bills (
            id, bike_id, vendor_id, vendor_name, business_date, odo_m, bill_number, bill_photo_key,
            labour_paise, other_charges_paise, discount_paise, parts_total_paise, total_paise,
            is_service, service_schedule_id, payment_mode, note, client_id, created_at, updated_at
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`).bind(
            billId, bikeId, vendorId, body.vendor_name ? String(body.vendor_name).trim() : null,
            businessDate, odoM, body.bill_number || null, body.bill_photo_key || null,
            labourPaise, otherPaise, discountPaise, partsTotalPaise, totalPaise,
            body.is_service ? 1 : 0, body.service_schedule_id || null,
            body.payment_mode || "UPI", body.note || null, clientId, ts, ts
          ),
        ];

        for (const r of itemRows) {
          stmts.push(
            env.DB.prepare(`INSERT INTO maintenance_items (
              id, bill_id, bike_id, item_id, item_name, brand, part_number, qty, unit_rate_paise,
              line_total_paise, warranty_months, warranty_end_date, business_date, odo_m, created_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`).bind(
              r.id, billId, bikeId, r.itemId, r.name, r.brand, r.part_number, r.qty, r.unitRatePaise,
              r.lineTotalPaise, r.warrantyMonths, r.warrantyEnd, businessDate, odoM, ts
            )
          );
        }

        if (odoM !== null) {
          stmts.push(
            env.DB.prepare(`INSERT INTO readings (
              id, bike_id, odo_m, reading_at, business_date, source, note, created_at, updated_at
            ) VALUES (?, ?, ?, ?, ?, 'service', 'Maintenance entry', ?, ?)`).bind(uid("rdg"), bikeId, odoM, ts, businessDate, ts, ts)
          );
        }

        // If completing a scheduled service
        if (body.service_schedule_id) {
          const svc = await env.DB.prepare("SELECT * FROM service_schedules WHERE id = ?").bind(body.service_schedule_id).first();
          if (svc) {
            stmts.push(
              env.DB.prepare(`UPDATE service_schedules SET status = 'completed', last_completed_date = ?, last_completed_odo_m = ?, last_bill_id = ?, updated_at = ? WHERE id = ?`)
                .bind(businessDate, odoM, billId, ts, svc.id)
            );
            if (svc.interval_days || svc.interval_km) {
              stmts.push(
                env.DB.prepare(`INSERT INTO service_schedules (
                  id, bike_id, title, service_type, due_date, due_odo_m, interval_days, interval_km,
                  warn_days_before, warn_km_before, status, created_at, updated_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'active', ?, ?)`).bind(
                  uid("svc"), svc.bike_id, svc.title, svc.service_type,
                  svc.interval_days ? addDays(businessDate, svc.interval_days) : null,
                  (svc.interval_km && odoM !== null) ? (odoM + svc.interval_km * 1000) : null,
                  svc.interval_days, svc.interval_km, svc.warn_days_before, svc.warn_km_before, ts, ts
                )
              );
            }
          }
        }

        await env.DB.batch(stmts);
        const resp = { ok: true, id: billId, total_paise: totalPaise };
        return jsonRes(resp, 201);
      }

      if (path.startsWith("/api/maintenance/") && method === "DELETE") {
        const id = path.split("/")[3];
        const bill = await env.DB.prepare("SELECT * FROM maintenance_bills WHERE id = ?").bind(id).first();
        if (bill) {
          await env.DB.batch([
            env.DB.prepare("DELETE FROM maintenance_items WHERE bill_id = ?").bind(id),
            env.DB.prepare("DELETE FROM maintenance_bills WHERE id = ?").bind(id),
            env.DB.prepare("DELETE FROM readings WHERE bike_id = ? AND source = 'service' AND created_at = ?").bind(bill.bike_id, bill.created_at),
          ]);
        }
        return jsonRes({ ok: true });
      }

      // ---------- Government Documents ----------
      if (path === "/api/documents" && method === "GET") {
        const bikeId = url.searchParams.get("bike_id");
        const today = todayIst();
        const res = await env.DB.prepare(
          bikeId
            ? "SELECT * FROM documents WHERE bike_id = ? ORDER BY is_current DESC, expiry_date ASC, created_at DESC"
            : "SELECT * FROM documents ORDER BY is_current DESC, expiry_date ASC, created_at DESC"
        ).bind(...(bikeId ? [bikeId] : [])).all();
        const docs = (res.results || []).map((d) => ({ ...d, computed: evaluateDocStatus(d, today) }));
        return jsonRes({ ok: true, documents: docs });
      }

      if (path === "/api/documents" && method === "POST") {
        const body = await request.json();
        const bikeId = body.bike_id;
        if (!bikeId) return errRes("Please select a bike.");
        const docType = body.doc_type || "OTHER";
        const title = String(body.title || docType).trim();
        const ts = nowIso();
        const expiryDate = body.expiry_date || null;
        // A renewed paper takes the place of the old one, so it always fits.
        const renews = body.renew_from_id && (await env.DB.prepare("SELECT 1 FROM documents WHERE id = ? AND bike_id = ? AND is_current = 1").bind(body.renew_from_id, bikeId).first());
        // A newer paper retires those of its kind that have run out. Of a PUC only one counts at all,
        // so it also retires one that is still valid for a while, or has no date.
        const outdone = ["PUC", "INSURANCE", "RC"].includes(docType) && (docType === "PUC" || (expiryDate && expiryDate >= todayIst()))
          ? (await env.DB.prepare("SELECT id FROM documents WHERE bike_id = ?1 AND doc_type = ?2 AND is_current = 1 AND id <> ?3 AND (expiry_date < ?4 OR (?2 = 'PUC' AND (expiry_date IS NULL OR expiry_date <= ?5))) ORDER BY created_at DESC").bind(bikeId, docType, body.renew_from_id || "", todayIst(), expiryDate || todayIst()).all()).results || []
          : [];
        const no = renews || outdone.length ? null : env.may?.("documents");
        if (no) return no;
        const docId = uid("doc");
        const expiryStatus = body.expiry_status || (expiryDate ? "known" : "check_date");
        const stmts = [];

        for (const old of [body.renew_from_id, ...outdone.map((d) => d.id)].filter(Boolean)) {
          stmts.push(env.DB.prepare("UPDATE documents SET is_current = 0, updated_at = ? WHERE id = ?").bind(ts, old));
        }
        stmts.push(
          env.DB.prepare(`INSERT INTO documents (
            id, bike_id, doc_type, title, doc_number, vehicle_number_detected, issuer,
            issue_date, valid_from, expiry_date, expiry_status, cost_paise, file_key,
            back_file_key, file_mime, previous_doc_id, is_current, note, created_at, updated_at
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 1, ?, ?, ?)`).bind(
            docId, bikeId, docType, title, body.doc_number || null, body.vehicle_number_detected || null,
            body.issuer || null, body.issue_date || null, body.valid_from || null, expiryDate,
            expiryStatus, rsToPaise(body.cost ?? 0) ?? 0, body.file_key || null,
            body.back_file_key || null, body.file_mime || null, body.renew_from_id || outdone[0]?.id || null,
            body.note || null, ts, ts
          )
        );
        await env.DB.batch(stmts);
        return jsonRes({ ok: true, id: docId, document: await env.DB.prepare("SELECT * FROM documents WHERE id = ?").bind(docId).first() }, 201);
      }

      if (path.startsWith("/api/documents/") && method === "PUT") {
        const id = path.split("/")[3];
        const existing = await env.DB.prepare("SELECT * FROM documents WHERE id = ?").bind(id).first();
        if (!existing) return errRes("Document not found.", 404);
        const body = await request.json();
        const expiryDate = body.expiry_date !== undefined ? (body.expiry_date || null) : existing.expiry_date;
        const expiryStatus = body.expiry_status || (expiryDate ? "known" : "check_date");
        await env.DB.prepare(`UPDATE documents SET
          doc_type = ?, title = ?, doc_number = ?, issuer = ?, issue_date = ?, valid_from = ?,
          expiry_date = ?, expiry_status = ?, cost_paise = ?, note = ?, file_key = ?, vehicle_number_detected = ?, updated_at = ?
          WHERE id = ?`).bind(
          body.doc_type || existing.doc_type,
          body.title || existing.title,
          body.doc_number !== undefined ? body.doc_number : existing.doc_number,
          body.issuer !== undefined ? body.issuer : existing.issuer,
          body.issue_date !== undefined ? body.issue_date : existing.issue_date,
          body.valid_from !== undefined ? body.valid_from : existing.valid_from,
          expiryDate, expiryStatus,
          body.cost !== undefined ? (rsToPaise(body.cost) ?? 0) : existing.cost_paise,
          body.note !== undefined ? body.note : existing.note,
          body.file_key || existing.file_key, body.vehicle_number_detected || existing.vehicle_number_detected,
          nowIso(), id
        ).run();
        return jsonRes({ ok: true });
      }

      if (path.startsWith("/api/documents/") && method === "DELETE") {
        const id = path.split("/")[3];
        await env.DB.prepare("DELETE FROM documents WHERE id = ?").bind(id).run();
        return jsonRes({ ok: true });
      }

      // ---------- Saved Places & Google Routes (TWO_WHEELER) Proxy ----------
      if (path === "/api/places" && method === "GET") {
        const q = normName(url.searchParams.get("q") || "");
        const res = await env.DB.prepare(
          `SELECT * FROM saved_places WHERE owner_id = 'owner' ${q ? "AND LOWER(label) LIKE ?" : ""} ORDER BY use_count DESC, last_used_at DESC LIMIT 50`
        ).bind(...(q ? [`%${q}%`] : [])).all();
        return jsonRes({ ok: true, places: res.results || [] });
      }

      if (path === "/api/places" && method === "POST") {
        const body = await request.json();
        const label = String(body.label || "").trim();
        const lat = parseNum(body.lat);
        const lng = parseNum(body.lng);
        if (!label || lat === null || lng === null || lat < -90 || lat > 90 || lng < -180 || lng > 180) {
          return errRes("Enter a valid place name and coordinates.");
        }
        const id = uid("plc");
        const ts = nowIso();
        // There is one Home and one Work.
        if (["home", "work"].includes(body.kind)) await env.DB.prepare("DELETE FROM saved_places WHERE kind = ?").bind(body.kind).run();
        await env.DB.prepare(`INSERT INTO saved_places (
          id, owner_id, label, lat, lng, place_id, kind, use_count, last_used_at, created_at
        ) VALUES (?, 'owner', ?, ?, ?, ?, ?, 1, ?, ?)`).bind(
          id, label, lat, lng, body.place_id || null, body.kind || "saved", ts, ts
        ).run();
        return jsonRes({ ok: true, id, place: await env.DB.prepare("SELECT * FROM saved_places WHERE id = ?").bind(id).first() }, 201);
      }

      if (path.startsWith("/api/places/") && method === "DELETE") {
        const id = path.split("/")[3];
        await env.DB.prepare("DELETE FROM saved_places WHERE id = ? AND owner_id = 'owner'").bind(id).run();
        return jsonRes({ ok: true });
      }

      if (path === "/api/habits" && method === "GET") {
        const lat = parseNum(url.searchParams.get("lat")), lng = parseNum(url.searchParams.get("lng"));
        const at = url.searchParams.get("at");
        return jsonRes({
          ok: true,
          places: await learnPlaces(env, { here: lat === null || lng === null ? null : { lat, lng }, at: at && !Number.isNaN(Date.parse(at)) ? at : nowIso() }),
        });
      }

      // Text search, or with ?near=<type> the closest places of that type.
      if (path === "/api/places/search" && method === "GET") {
        const q = String(url.searchParams.get("q") || "").trim();
        const near = url.searchParams.get("near");
        const here = { lat: parseNum(url.searchParams.get("lat")), lng: parseNum(url.searchParams.get("lng")) };
        const placed = here.lat !== null && here.lng !== null;
        if (near && !(["gas_station", "car_repair", "parking", "hospital", "atm", "restaurant", "police"].includes(near) && placed)) return errRes("Choose what to look for, with your location on.");
        if (!q && !near) return errRes("Enter a search query.");
        const rl = await checkRateLimit(env, "places_owner", 25, 60);
        if (!rl.allowed) return errRes("Too many place searches. Please wait a minute.", 429);
        const resolved = await getIntegrationSecret(env, "google_places");
        if (!resolved.key || !resolved.enabled) {
          return jsonRes({ ok: false, needs_places_key: true, error: "Configure Google Places API in Settings > API & Integrations." }, 503);
        }
        const circle = (radius) => ({ circle: { center: { latitude: here.lat, longitude: here.lng }, radius } });
        // During a trip it matters whether a place is open and can be called. Google charges more for that.
        const more = near && url.searchParams.get("more") === "1" && !env.stopped?.includes("google.places_more");
        const resp = await fetch(`https://places.googleapis.com/v1/places:${near ? "searchNearby" : "searchText"}`, {
          method: "POST",
          headers: {
            "Content-Type": "application/json",
            "X-Goog-Api-Key": resolved.key,
            "X-Goog-FieldMask": "places.id,places.displayName,places.formattedAddress,places.location" + (more ? ",places.currentOpeningHours.openNow,places.rating,places.nationalPhoneNumber" : ""),
          },
          body: JSON.stringify(near
            ? { includedTypes: [near], maxResultCount: 12, rankPreference: "DISTANCE", languageCode: "en-IN", locationRestriction: circle(15000) }
            : { textQuery: q, maxResultCount: 8, languageCode: "en-IN", ...(placed ? { locationBias: circle(40000) } : {}) }),
        });
        if (!resp.ok) return errRes(`Places search failed (HTTP ${resp.status}).`, 502);
        env.meter?.add(more ? "google.places_more" : near ? "google.places_near" : "google.places_text");
        const data = await resp.json();
        const places = (data.places || []).map((p) => ({
          place_id: p.id,
          label: p.displayName?.text || p.formattedAddress || "",
          address: p.formattedAddress || "",
          lat: p.location?.latitude,
          lng: p.location?.longitude,
          distance_m: placed && p.location ? Math.round(haversineM(here.lat, here.lng, p.location.latitude, p.location.longitude)) : null,
          ...(more ? { open_now: p.currentOpeningHours?.openNow ?? null, rating: p.rating ?? null, phone: p.nationalPhoneNumber ?? null } : {}),
        }));
        return jsonRes({ ok: true, places });
      }

      // While someone types: names that begin like it, the closest first. Then where the picked one is.
      // One session is the typing and its pick, which Google counts together.
      if ((path === "/api/places/suggest" || path === "/api/places/pick") && method === "GET") {
        const p = url.searchParams, pick = path.endsWith("pick"), session = /^[\w-]{8,60}$/.test(p.get("session") || "") ? p.get("session") : null;
        const q = String(p.get("q") || "").trim().slice(0, 120), id = p.get("id") || "";
        if (pick ? !/^[\w-]{5,300}$/.test(id) : q.length < 2) return errRes("Enter a search query.");
        const rl = await checkRateLimit(env, "places_typing", 90, 60);
        if (!rl.allowed) return errRes("Too many place searches. Please wait a minute.", 429);
        const { key, enabled } = await getIntegrationSecret(env, "google_places");
        if (!key || !enabled) return jsonRes({ ok: false, needs_places_key: true, error: "Configure Google Places API in Settings > API & Integrations." }, 503);
        const lat = parseNum(p.get("lat")), lng = parseNum(p.get("lng")), here = lat === null || lng === null ? null : { latitude: lat, longitude: lng };
        const lang = ["mr", "hi", "ur"].includes(p.get("lang")) ? p.get("lang") : "en-IN";
        const resp = pick
          ? await fetch(`https://places.googleapis.com/v1/places/${id}?languageCode=${lang}${session ? `&sessionToken=${session}` : ""}`, { headers: { "X-Goog-Api-Key": key, "X-Goog-FieldMask": "id,location,formattedAddress" } })
          : await fetch("https://places.googleapis.com/v1/places:autocomplete", {
            method: "POST", headers: { "Content-Type": "application/json", "X-Goog-Api-Key": key },
            body: JSON.stringify({ input: q, languageCode: lang, regionCode: "IN", ...(session ? { sessionToken: session } : {}), ...(here ? { origin: here, locationBias: { circle: { center: here, radius: 40000 } } } : {}) }),
          });
        if (!resp.ok) return errRes(`Places search failed (HTTP ${resp.status}).`, 502);
        env.meter?.add(pick ? "google.places_pick" : "google.places_type");
        const d = await resp.json();
        if (pick) return d.location ? jsonRes({ ok: true, place: { place_id: id, lat: d.location.latitude, lng: d.location.longitude, address: d.formattedAddress || "" } }) : errRes("Location not found.", 404);
        return jsonRes({
          ok: true,
          places: (d.suggestions || []).map((s) => s.placePrediction).filter((x) => x?.placeId).map((x) => ({
            place_id: x.placeId, label: x.structuredFormat?.mainText?.text || x.text?.text || "", address: x.structuredFormat?.secondaryText?.text || "",
            distance_m: x.distanceMeters ?? null, sort: placeSort(x.types || []),
          })),
        });
      }

      if (path === "/api/geocode" && method === "GET") {
        const address = String(url.searchParams.get("address") || "").trim();
        if (!address) return errRes("Enter an address.");
        const resolved = await getIntegrationSecret(env, "google_geocoding");
        if (!resolved.key || !resolved.enabled) {
          return jsonRes({ ok: false, needs_geocoding_key: true, error: "Configure Google Geocoding API in Settings > API & Integrations." }, 503);
        }
        const resp = await fetch(`https://maps.googleapis.com/maps/api/geocode/json?address=${encodeURIComponent(address)}&key=${encodeURIComponent(resolved.key)}`);
        if (!resp.ok) return errRes(`Geocoding failed (HTTP ${resp.status}).`, 502);
        env.meter?.add("google.geocode");
        const data = await resp.json();
        const first = (data.results || [])[0];
        if (!first) return jsonRes({ ok: false, error: "Location not found." }, 404);
        return jsonRes({
          ok: true,
          address: first.formatted_address,
          lat: first.geometry?.location?.lat,
          lng: first.geometry?.location?.lng,
          place_id: first.place_id,
        });
      }

      if (path === "/api/routes/compute" && method === "POST") {
        const rl = await checkRateLimit(env, "routes_owner", 20, 60);
        if (!rl.allowed) {
          return errRes("Too many route requests. Please wait a minute and retry.", 429);
        }
        const routesResolved = await getIntegrationSecret(env, "google_routes");
        if (!routesResolved.enabled) {
          return errRes("Google Routes API is disabled in Settings > API & Integrations.", 403);
        }
        const routesKey = routesResolved.key || "";
        if (!routesKey) {
          return jsonRes({
            ok: false,
            needs_routes_key: true,
            error: "Google Routes API key is not configured. Add it in Settings > API & Integrations.",
          }, 503);
        }

        const body = await request.json();
        const oLat = parseNum(body.origin?.lat);
        const oLng = parseNum(body.origin?.lng);
        const dLat = parseNum(body.destination?.lat);
        const dLng = parseNum(body.destination?.lng);
        if ([oLat, oLng, dLat, dLng].some((v) => v === null)) {
          return errRes("Provide valid origin and destination coordinates.");
        }
        const intermediates = Array.isArray(body.intermediates)
          ? body.intermediates
              .map((w) => ({ lat: parseNum(w?.lat), lng: parseNum(w?.lng) }))
              .filter((w) => w.lat !== null && w.lng !== null)
              .slice(0, 5)
          : [];

        const fieldMask = "routes.duration,routes.staticDuration,routes.distanceMeters,routes.polyline.encodedPolyline,routes.routeLabels,routes.description,routes.warnings";
        // With [token], Google also returns what its guidance needs to follow exactly this way.
        const callRoutes = async (withVia, allowAlternatives, token = false) => {
          const payload = {
            origin: { location: { latLng: { latitude: oLat, longitude: oLng } } },
            destination: { location: { latLng: { latitude: dLat, longitude: dLng } } },
            travelMode: "TWO_WHEELER",
            routingPreference: token ? "TRAFFIC_AWARE_OPTIMAL" : "TRAFFIC_AWARE",
            computeAlternativeRoutes: allowAlternatives,
            languageCode: body.lang === "mr" ? "mr-IN" : "en-IN",
            units: "METRIC",
          };
          if (withVia && intermediates.length > 0) {
            payload.intermediates = intermediates.map((w) => ({
              via: true,
              location: { latLng: { latitude: w.lat, longitude: w.lng } },
            }));
          }
          const resp = await fetch("https://routes.googleapis.com/directions/v2:computeRoutes", {
            method: "POST",
            headers: {
              "Content-Type": "application/json",
              "X-Goog-Api-Key": routesKey,
              "X-Goog-FieldMask": token ? `${fieldMask},routes.routeToken` : fieldMask,
            },
            body: JSON.stringify(payload),
          });
          if (!resp.ok) {
            const errTxt = await resp.text().catch(() => "");
            throw new Error(`Routes API HTTP ${resp.status}: ${errTxt.slice(0, 140)}`);
          }
          env.meter?.add("google.routes");
          const data = await resp.json();
          return Array.isArray(data.routes) ? data.routes : [];
        };

        try {
          // Per specification: direct routes WITH alternatives, and via request SEPARATELY WITHOUT alternatives.
          const directRoutes = await callRoutes(false, true, env.navigation !== false).catch((err) => {
            logEvent("routes_token_refused", { err: String(err?.message || err).slice(0, 160) });
            return callRoutes(false, true);
          });
          const viaRoutes = intermediates.length > 0 ? await callRoutes(true, false) : [];
          const rawAll = [
            ...directRoutes.map((r) => ({ ...r, _kind: "direct" })),
            ...viaRoutes.map((r) => ({ ...r, _kind: "via" })),
          ];

          const parseDur = (d) => {
            if (!d) return null;
            const n = parseFloat(String(d).replace("s", ""));
            return Number.isFinite(n) ? Math.round(n) : null;
          };

          // Deduplicate by polyline hash / distance+duration signature
          const seen = new Set();
          const routes = [];
          for (const r of rawAll) {
            const distM = parseNum(r.distanceMeters);
            const durSec = parseDur(r.duration);
            const poly = r.polyline?.encodedPolyline || "";
            if (distM === null || durSec === null || !poly) continue;
            const sig = `${Math.round(distM / 50)}_${poly.slice(0, 24)}_${poly.slice(-24)}`;
            if (seen.has(sig)) continue;
            seen.add(sig);
            routes.push({
              id: `rt_${routes.length}`,
              kind: r._kind,
              distance_m: Math.round(distM),
              duration_sec: durSec,
              static_duration_sec: parseDur(r.staticDuration),
              traffic_available: r.staticDuration ? true : false,
              encoded_polyline: poly,
              route_token: r.routeToken || null,
              description: r.description || "",
              warnings: Array.isArray(r.warnings) ? r.warnings : [],
              route_labels: Array.isArray(r.routeLabels) ? r.routeLabels : [],
              badges: [],
            });
          }

          if (routes.length > 0) {
            const minDist = Math.min(...routes.map((x) => x.distance_m));
            const minDur = Math.min(...routes.map((x) => x.duration_sec));
            for (const x of routes) {
              if (x.distance_m === minDist) x.badges.push("shortest");
              if (x.duration_sec === minDur) x.badges.push("fastest");
            }
          }

          // Never archive Google route responses in D1 or R2. Return transiently with attribution metadata.
          return jsonRes({
            ok: true,
            travel_mode: "TWO_WHEELER",
            beta_warning: "Two-wheeler routing is in beta — obey road signs and local restrictions.",
            attribution: "Google Maps / Routes API",
            computed_at: nowIso(),
            routes,
          });
        } catch (err) {
          logEvent("routes_compute_error", { err: String(err?.message || err).slice(0, 120) });
          return errRes("Could not compute two-wheeler routes right now.", 502);
        }
      }

      if (path === "/api/routes/history" && method === "GET") {
        const oLat = parseNum(url.searchParams.get("olat"));
        const oLng = parseNum(url.searchParams.get("olng"));
        const dLat = parseNum(url.searchParams.get("dlat"));
        const dLng = parseNum(url.searchParams.get("dlng"));
        if ([oLat, oLng, dLat, dLng].some((v) => v === null)) {
          return errRes("Provide origin and destination coordinates.");
        }
        const rowsRes = await env.DB.prepare(
          "SELECT id, business_date, start_at, distance_m, elapsed_sec, moving_sec, est_fuel_cost_paise, start_lat, start_lng, end_lat, end_lng FROM rides WHERE status != 'open' AND start_lat IS NOT NULL AND end_lat IS NOT NULL AND distance_m IS NOT NULL ORDER BY start_at DESC LIMIT 200"
        ).all();
        const matches = (rowsRes.results || []).filter((r) =>
          haversineM(oLat, oLng, r.start_lat, r.start_lng) <= 600 &&
          haversineM(dLat, dLng, r.end_lat, r.end_lng) <= 600
        );
        if (matches.length < 3) {
          return jsonRes({
            ok: true,
            sample_count: matches.length,
            enough_history: false,
            message: "More comparable trips are needed (minimum 3) for a history-based suggestion.",
          });
        }
        const dists = matches.map((m) => m.distance_m).sort((a, b) => a - b);
        const durs = matches.map((m) => m.moving_sec ?? m.elapsed_sec).filter((v) => v !== null && v !== undefined).sort((a, b) => a - b);
        const costs = matches.map((m) => m.est_fuel_cost_paise).filter((v) => v !== null && v !== undefined).sort((a, b) => a - b);
        const median = (arr) => arr.length === 0 ? null : arr[Math.floor(arr.length / 2)];
        return jsonRes({
          ok: true,
          sample_count: matches.length,
          enough_history: true,
          typical_distance_m: median(dists),
          median_duration_sec: median(durs),
          median_fuel_cost_paise: median(costs),
          source: "rider_completed_history",
        });
      }

      // ---------- Sync Conflicts ----------
      if (path === "/api/sync/conflicts" && method === "GET") {
        const res = await env.DB.prepare("SELECT * FROM sync_conflicts WHERE owner_id = 'owner' ORDER BY created_at DESC LIMIT 50").all();
        return jsonRes({ ok: true, conflicts: res.results || [] });
      }

      if (path.match(/^\/api\/sync\/conflicts\/[^/]+\/resolve$/) && method === "POST") {
        const id = path.split("/")[4];
        const body = await request.json();
        await env.DB.prepare("UPDATE sync_conflicts SET resolved = 1, resolution = ?, resolved_at = ? WHERE id = ?")
          .bind(String(body.resolution || "kept_server"), nowIso(), id).run();
        return jsonRes({ ok: true });
      }

      // ---------- Service Schedules & Alerts ----------
      if (path === "/api/services" && method === "GET") {
        const bikeId = url.searchParams.get("bike_id");
        const today = todayIst();
        const res = await env.DB.prepare(
          bikeId
            ? "SELECT * FROM service_schedules WHERE bike_id = ? ORDER BY CASE status WHEN 'active' THEN 0 WHEN 'snoozed' THEN 1 ELSE 2 END, due_date ASC"
            : "SELECT * FROM service_schedules ORDER BY CASE status WHEN 'active' THEN 0 WHEN 'snoozed' THEN 1 ELSE 2 END, due_date ASC"
        ).bind(...(bikeId ? [bikeId] : [])).all();
        const latestCache = {};
        const out = [];
        for (const s of (res.results || [])) {
          if (latestCache[s.bike_id] === undefined) {
            const lr = await getLatestReading(env, s.bike_id);
            const b = await env.DB.prepare("SELECT initial_odo_m, virtual_odo_base_m, meter_working FROM bikes WHERE id = ?").bind(s.bike_id).first();
            latestCache[s.bike_id] = await getCurrentOdoM(env, { id: s.bike_id, ...b }, lr);
          }
          out.push({ ...s, computed: evaluateServiceStatus(s, latestCache[s.bike_id], today) });
        }
        return jsonRes({ ok: true, services: out });
      }

      if (path === "/api/services" && method === "POST") {
        const body = await request.json();
        if (!body.bike_id || !body.title) return errRes("Select a bike and enter service title.");
        const id = uid("svc");
        const ts = nowIso();
        await env.DB.prepare(`INSERT INTO service_schedules (
          id, bike_id, title, service_type, due_date, due_odo_m, interval_days, interval_km,
          warn_days_before, warn_km_before, status, note, created_at, updated_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'active', ?, ?, ?)`).bind(
          id, body.bike_id, String(body.title).trim(), body.service_type || "regular",
          body.due_date || null, body.due_odo_km ? kmToM(body.due_odo_km) : null,
          parseNum(body.interval_days), parseNum(body.interval_km),
          parseNum(body.warn_days_before) ?? 7, parseNum(body.warn_km_before) ?? 100,
          body.note || null, ts, ts
        ).run();
        return jsonRes({ ok: true, id }, 201);
      }

      if (path.match(/^\/api\/services\/[^/]+\/complete$/) && method === "POST") {
        const id = path.split("/")[3];
        const svc = await env.DB.prepare("SELECT * FROM service_schedules WHERE id = ?").bind(id).first();
        if (!svc) return errRes("Service schedule not found.", 404);
        const body = await request.json();
        const doneDate = body.completed_date || todayIst();
        const doneOdoM = body.completed_odo_km !== undefined && body.completed_odo_km !== "" && body.completed_odo_km !== null ? kmToM(body.completed_odo_km) : null;
        const ts = nowIso();
        const stmts = [
          env.DB.prepare("UPDATE service_schedules SET status = 'completed', last_completed_date = ?, last_completed_odo_m = ?, updated_at = ? WHERE id = ?")
            .bind(doneDate, doneOdoM, ts, id),
        ];
        if (svc.interval_days || svc.interval_km) {
          stmts.push(
            env.DB.prepare(`INSERT INTO service_schedules (
              id, bike_id, title, service_type, due_date, due_odo_m, interval_days, interval_km,
              warn_days_before, warn_km_before, status, created_at, updated_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'active', ?, ?)`).bind(
              uid("svc"), svc.bike_id, svc.title, svc.service_type,
              svc.interval_days ? addDays(doneDate, svc.interval_days) : null,
              (svc.interval_km && doneOdoM !== null) ? (doneOdoM + svc.interval_km * 1000) : null,
              svc.interval_days, svc.interval_km, svc.warn_days_before, svc.warn_km_before, ts, ts
            )
          );
        }
        await env.DB.batch(stmts);
        return jsonRes({ ok: true });
      }

      if (path.match(/^\/api\/services\/[^/]+\/snooze$/) && method === "POST") {
        const id = path.split("/")[3];
        const body = await request.json();
        const days = parseNum(body.days) ?? 3;
        await env.DB.prepare("UPDATE service_schedules SET status = 'snoozed', snoozed_until = ?, updated_at = ? WHERE id = ?")
          .bind(addDays(todayIst(), days), nowIso(), id).run();
        return jsonRes({ ok: true });
      }

      if (path.startsWith("/api/services/") && method === "DELETE") {
        const id = path.split("/")[3];
        await env.DB.prepare("DELETE FROM service_schedules WHERE id = ?").bind(id).run();
        return jsonRes({ ok: true });
      }

      if (path === "/api/alerts" && method === "GET") {
        const bikeId = url.searchParams.get("bike_id") || null;
        const alerts = await buildAlerts(env, bikeId);
        return jsonRes({ ok: true, alerts, count: alerts.length });
      }

      // ---------- Reports (daily | weekly | monthly | yearly | range) ----------
      if (path === "/api/reports" && method === "GET") {
        const bikeId = url.searchParams.get("bike_id");
        const period = url.searchParams.get("period") || "monthly";
        const today = todayIst();
        const [fromDate, toDate] = reportDates(url.searchParams, today);
        const span = `${fromDate}:${toDate}`;
        const spanDeps = monthsBetween(fromDate, toDate);
        const bikeKey = bikeId || "*";
        const bikeArgs = bikeId ? [bikeId] : [];
        const bikeFilter = bikeId ? "AND bike_id = ?" : "";
        const list = (table, module, order) => env.part(`report:${table}:${bikeKey}:${span}`, spanDeps.map((m) => `${bikeKey}|${module}|${m}`),
          async () => (await env.DB.prepare(`SELECT * FROM ${table} WHERE business_date >= ? AND business_date <= ? ${bikeFilter} ORDER BY ${order}`).bind(fromDate, toDate, ...bikeArgs).all()).results || []);
        const whole = (table, module, where, order) => env.part(`report:${table}:${bikeKey}`, [`${bikeKey}|${module}|*`],
          async () => (await env.DB.prepare(`SELECT * FROM ${table} WHERE ${where} ${bikeFilter} ORDER BY ${order}`).bind(...bikeArgs).all()).results || []);
        const [rideRows, fuelLogs, bills, mItems, allDocs, serviceRows, jobs, rideExpenses, incomeRows] = await Promise.all([
          list("rides", "rides", "business_date ASC, start_at ASC"),
          list("fuel_logs", "fuel", "business_date ASC, filled_at ASC"),
          list("maintenance_bills", "bills", "business_date ASC"),
          list("maintenance_items", "bills", "business_date ASC"),
          whole("documents", "documents", "1 = 1", "expiry_date ASC"),
          whole("service_schedules", "services", "status != 'completed'", "due_date ASC"),
          list("ride_jobs", "jobs", "business_date ASC, created_at ASC"),
          list("ride_expenses", "expenses", "business_date ASC, created_at ASC"),
          list("income_entries", "income", "business_date ASC"),
        ]);
        const rides = rideRows.map((r) => ({ ...r, stops: safeJsonParse(r.stops_json, []) }));
        const docRows = allDocs.filter((d) => d.is_current === 1);

        // Detect unrecorded gaps strictly between consecutive odometer-verified rides per bike
        let gapM = 0;
        const prevEndByBike = {};
        for (const r of rides) {
          if (r.start_odo_m !== null && r.start_odo_m !== undefined) {
            if (prevEndByBike[r.bike_id] !== undefined && r.start_odo_m > prevEndByBike[r.bike_id]) {
              gapM += (r.start_odo_m - prevEndByBike[r.bike_id]);
            }
          }
          if (r.end_odo_m !== null && r.end_odo_m !== undefined) prevEndByBike[r.bike_id] = r.end_odo_m;
        }

        const closedRides = rides.filter((r) => r.status !== "open");
        const totalDistanceM = closedRides.reduce((s, r) => s + (r.distance_m || 0), 0);
        const personalDistanceM = closedRides.filter((r) => (r.ride_purpose || "personal") === "personal").reduce((s, r) => s + (r.distance_m || 0), 0);
        const workRideDistanceM = closedRides.filter((r) => r.ride_purpose && r.ride_purpose !== "personal").reduce((s, r) => s + (r.distance_m || 0), 0);
        const totalEstFuelMl = closedRides.reduce((s, r) => s + (r.est_fuel_ml || 0), 0);
        const totalEstFuelPaise = closedRides.reduce((s, r) => s + (r.est_fuel_cost_paise || 0), 0);

        const jobWorkM = jobs.reduce((s, j) => s + (j.pickup_m || 0) + (j.paid_m || 0) + (j.empty_return_m || 0), 0);
        const jobPaidM = jobs.reduce((s, j) => s + (j.paid_m || 0), 0);
        const jobWorkSec = jobs.reduce((s, j) => s + (j.duration_sec || 0) + (j.wait_sec || 0), 0);
        const grossReceiptsPaise = jobs.reduce((s, j) => s + (j.gross_fare_paise || 0) + (j.tips_paise || 0) + (j.incentive_paise || 0), 0);
        const deductionsPaise = jobs.reduce((s, j) => s + (j.deductions_paise || 0), 0);
        const netReceiptsPaise = jobs.reduce((s, j) => s + (j.net_receipts_paise || 0), 0);
        const jobEstFuelPaise = jobs.reduce((s, j) => s + (j.est_fuel_cost_paise || 0), 0);
        const jobDirectCostPaise = jobs.reduce((s, j) => s + (j.tolls_paise || 0) + (j.parking_paise || 0) + (j.other_cost_paise || 0), 0);
        const netEarningsPaise = jobs.some((j) => j.net_earnings_paise !== null)
          ? jobs.reduce((s, j) => s + (j.net_earnings_paise || 0), 0)
          : null;
        const cashReceivedPaise = jobs.reduce((s, j) => s + (j.cash_received_paise || 0), 0);

        const totalFuelMl = fuelLogs.reduce((s, f) => s + f.qty_ml, 0);
        const totalFuelPaise = fuelLogs.reduce((s, f) => s + f.amount_paise, 0);
        const totalMaintPaise = bills.reduce((s, b) => s + b.total_paise, 0);
        const totalRideExpPaise = rideExpenses.reduce((s, e) => s + (e.amount_paise || 0), 0) + jobDirectCostPaise;
        const otherIncomePaise = incomeRows.reduce((s, i) => s + i.amount_paise, 0);
        // A replaced paper was paid for as well.
        const paperDate = (d) => String(d.issue_date || d.created_at || "").slice(0, 10);
        const docSpendPaise = allDocs.filter((d) => paperDate(d) >= fromDate && paperDate(d) <= toDate).reduce((s, d) => s + (d.cost_paise || 0), 0);
        const totalSpendPaise = totalFuelPaise + totalMaintPaise + docSpendPaise + totalRideExpPaise;
        const costPerKm = totalDistanceM > 0 ? Math.round((totalSpendPaise / (totalDistanceM / 1000))) / 100 : null;

        const workKm = jobWorkM > 0 ? jobWorkM / 1000 : (workRideDistanceM / 1000);
        const earnPerWorkKmPaise = (netEarningsPaise !== null && workKm > 0) ? Math.round(netEarningsPaise / workKm) : null;
        const earnPerPaidKmPaise = (netEarningsPaise !== null && jobPaidM > 0) ? Math.round(netEarningsPaise / (jobPaidM / 1000)) : null;
        const earnPerWorkHourPaise = (netEarningsPaise !== null && jobWorkSec > 0) ? Math.round(netEarningsPaise / (jobWorkSec / 3600)) : null;

        // Daily summary rows (reconciles directly with Trips & exports)
        const dailyMap = {};
        const touch = (d) => (dailyMap[d] ||= { date: d, rides: 0, distance_m: 0, personal_m: 0, work_m: 0, fuel_ml: 0, fuel_paise: 0, maint_paise: 0, ride_exp_paise: 0, net_earnings_paise: 0, places: [] });
        for (const r of rides) {
          const row = touch(r.business_date);
          row.rides++;
          if (r.status !== "open" && r.distance_m) {
            row.distance_m += r.distance_m;
            if ((r.ride_purpose || "personal") === "personal") row.personal_m += r.distance_m;
            else row.work_m += r.distance_m;
          }
          if (r.start_place) row.places.push(r.start_place);
          for (const st of r.stops) if (st.name) row.places.push(st.name);
          if (r.end_place) row.places.push(r.end_place);
        }
        for (const f of fuelLogs) {
          const row = touch(f.business_date);
          row.fuel_ml += f.qty_ml;
          row.fuel_paise += f.amount_paise;
        }
        for (const b of bills) {
          const row = touch(b.business_date);
          row.maint_paise += b.total_paise;
        }
        for (const e of rideExpenses) {
          const row = touch(e.business_date);
          row.ride_exp_paise += e.amount_paise || 0;
        }
        for (const j of jobs) {
          const row = touch(j.business_date);
          row.net_earnings_paise += j.net_earnings_paise || 0;
        }
        const daily = Object.values(dailyMap).sort((a, b) => a.date.localeCompare(b.date));

        // Wear of the bike per kilometre, once there is enough to tell it from.
        const life = bikeId ? (await getLifetime(env, bikeId)).lifetime : null;
        const upkeep = life && life.distance_m >= 500000 ? life.maint_paise / (life.distance_m / 1000) : 0;
        const work = workProfit({ rides, jobs, income: incomeRows, upkeep });

        let fuelAnalytics = null;
        if (bikeId) {
          const bike = await env.DB.prepare("SELECT * FROM bikes WHERE id = ?").bind(bikeId).first();
          if (bike) {
            const allFuel = await env.DB.prepare("SELECT * FROM fuel_logs WHERE bike_id = ? ORDER BY filled_at DESC").bind(bikeId).all();
            const lr = await getLatestReading(env, bikeId);
            fuelAnalytics = computeFuelAnalytics(bike, allFuel.results || [], lr ? lr.odo_m : (bike.meter_working === 0 ? null : bike.initial_odo_m));
          }
        }

        return jsonRes({
          ok: true,
          period, from: fromDate, to: toDate,
          summary: {
            total_rides: rides.length,
            total_distance_m: totalDistanceM,
            personal_distance_m: personalDistanceM,
            work_distance_m: workRideDistanceM,
            job_work_distance_m: jobWorkM,
            paid_distance_m: jobPaidM,
            unrecorded_gap_m: gapM,
            est_fuel_used_ml: totalEstFuelMl,
            est_fuel_used_paise: totalEstFuelPaise,
            job_est_fuel_paise: jobEstFuelPaise,
            gross_receipts_paise: grossReceiptsPaise,
            deductions_paise: deductionsPaise,
            net_receipts_paise: netReceiptsPaise,
            direct_expenses_paise: totalRideExpPaise,
            net_earnings_paise: netEarningsPaise,
            other_income_paise: otherIncomePaise,
            total_income_paise: netReceiptsPaise + otherIncomePaise,
            cash_received_paise: cashReceivedPaise,
            earn_per_work_km_paise: earnPerWorkKmPaise,
            earn_per_paid_km_paise: earnPerPaidKmPaise,
            earn_per_work_hour_paise: earnPerWorkHourPaise,
            total_fuel_ml: totalFuelMl,
            total_fuel_paise: totalFuelPaise,
            total_maint_paise: totalMaintPaise,
            total_ride_exp_paise: totalRideExpPaise,
            total_doc_paise: docSpendPaise,
            total_spend_paise: totalSpendPaise,
            cost_per_km_rs: costPerKm,
          },
          work,
          daily,
          rides,
          jobs,
          ride_expenses: rideExpenses,
          income: incomeRows,
          fuel_logs: fuelLogs,
          bills,
          maintenance_items: mItems,
          documents: docRows.map((d) => ({ ...d, computed: evaluateDocStatus(d, today) })),
          services: serviceRows,
          fuel_analytics: fuelAnalytics,
        });
      }

      // ---------- Full Backup JSON Export (v2) ----------
      if (path === "/api/backup/export" && method === "GET") {
        const dump = { exported_at: nowIso(), version: 2, media_bytes_included: false, data: {}, counts: {} };
        for (const t of BACKUP_TABLES) {
          const r = await env.DB.prepare(`SELECT * FROM ${t}`).all();
          // A link is as good as a key, so it does not go into a file.
          const rows = (r.results || []).map((x) => (t === "people" ? { ...x, token: null } : x));
          dump.data[t] = rows;
          dump.counts[t] = rows.length;
        }
        return new Response(JSON.stringify(dump, null, 2), {
          headers: {
            "Content-Type": "application/json; charset=utf-8",
            "Content-Disposition": `attachment; filename="my-bike-backup-${todayIst()}.json"`,
          },
        });
      }

      // ---------- Which photos of a backup are not here ----------
      if (path === "/api/media/missing" && method === "POST") {
        const { keys } = await request.json();
        if (!Array.isArray(keys)) return errRes("Invalid request.");
        const here = [];
        for (const key of keys.slice(0, 1000)) if (typeof key === "string" && !(await env.MEDIA.has(key))) here.push(key);
        return jsonRes({ ok: true, missing: here });
      }

      // ---------- Restore: adds what is missing and never changes what is there ----------
      if (path === "/api/backup/restore" && method === "POST") {
        const body = await request.json();
        const data = body.data;
        if (!data || typeof data !== "object") return errRes("Invalid backup format.");
        const summary = {};
        const add = async () => {
          for (const t of BACKUP_TABLES) {
            const rows = Array.isArray(data[t]) ? data[t] : [];
            summary[t] = { incoming: rows.length, inserted: 0 };
            if (!rows.length) continue;
            const known = new Set(((await env.DB.prepare(`PRAGMA table_info(${t})`).all()).results || []).map((c) => c.name));
            for (const row of rows) {
              if (!row || typeof row !== "object") continue;
              // Only plain values, and only in columns that exist.
              const cols = Object.keys(row).filter((k) => known.has(k) && (row[k] === null || ["string", "number"].includes(typeof row[k])));
              if (!cols.length) continue;
              const res = await env.DB.prepare(`INSERT OR IGNORE INTO ${t} (${cols.join(",")}) VALUES (${cols.map(() => "?").join(",")})`)
                .bind(...cols.map((k) => row[k])).run();
              if (res?.meta?.changes) summary[t].inserted++;
            }
          }
        };
        await add();
        // The preview does the same work and then takes all of it back.
        if (body.dry_run) return new Response(JSON.stringify({ ok: true, dry_run: true, summary }), { headers: { "Content-Type": "application/json", "X-Undo": "1" } });
        return jsonRes({ ok: true, dry_run: false, summary });
      }

      return errRes(`Unknown endpoint: ${method} ${path}`, 404);
    } catch (err) {
      if (strict) throw err;
      return failed(path, method, err);
    }
}
