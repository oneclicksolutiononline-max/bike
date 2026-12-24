// Lending a vehicle with a link. The owner makes the link; whoever has the vehicle opens it in
// a browser or in the app, starts one trip and is followed until the owner ends it. They can start and
// send positions, nothing else: ending is only possible from the owner's app, and the link is
// then over. How far it went is worked out here, not by the browser.
import { errRes, haversineM, jsonRes, logEvent, nowIso, parseNum, safeJsonParse, toIstDateStr, uid } from "./user_api.js";

/** One row for each link; positions as they came in, gone once the trip has ended and has its line. */
export const SHARE_SCHEMA = [
  `CREATE TABLE IF NOT EXISTS shares ( id TEXT PRIMARY KEY, bike_id TEXT NOT NULL, token TEXT NOT NULL, status TEXT NOT NULL DEFAULT 'waiting', rider_name TEXT, phone_key TEXT, ride_id TEXT, created_at TEXT NOT NULL, expires_at TEXT NOT NULL, started_at TEXT, ended_at TEXT, seen_at TEXT, signal TEXT NOT NULL DEFAULT 'ok', signal_at TEXT, way_json TEXT NOT NULL DEFAULT '{}', chunks INTEGER NOT NULL DEFAULT 0, link_gone INTEGER NOT NULL DEFAULT 0, person_id TEXT, FOREIGN KEY (bike_id) REFERENCES bikes(id) ON DELETE CASCADE )`,
  `CREATE UNIQUE INDEX IF NOT EXISTS idx_shares_one ON shares(bike_id) WHERE status IN ('waiting', 'riding')`,
  `CREATE INDEX IF NOT EXISTS idx_shares_ride ON shares(ride_id)`,
  `CREATE TABLE IF NOT EXISTS share_points ( share_id TEXT NOT NULL, seq INTEGER NOT NULL, points TEXT NOT NULL, PRIMARY KEY (share_id, seq) )`,
];

const WAIT_MS = 24 * 3600e3;
/** After this long without a word another phone may go on with the trip. */
const QUIET_MS = 2 * 60000;
const MOST_FIXES = 400;
const MOST_IN_A_MINUTE = 120;

const hex = (buf) => [...new Uint8Array(buf)].map((b) => b.toString(16).padStart(2, "0")).join("");
export const hashOf = async (token) => hex(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(`vehicle:${token}`)));
export const isToken = (t) => typeof t === "string" && /^[A-Za-z0-9_-]{22}$/.test(t);
export const newToken = () => btoa(String.fromCharCode(...crypto.getRandomValues(new Uint8Array(16)))).replaceAll("+", "-").replaceAll("/", "_").replaceAll("=", "");
export const cleanName = (v) => String(v ?? "").replace(/[\p{C}<>]/gu, "").replace(/\s+/g, " ").trim().slice(0, 40);

// ---------- How far it went ----------
// The same rules as in the app (GpsFixFilter): weak, old and impossible positions do not count,
// and standing still does not add up. A browser has more holes than the app, because it gets
// no position while the screen is off. Across a hole the straight line is added, the least it
// can have been, and kept apart so that it can be said.
const ACCURATE_M = 35, FASTEST = 45, HOLE_MS = 60000, HOLE_M = 200;

/** Takes [t, lat, lng, speed, accuracy] into the way so far; gives the positions to keep. */
export function take(way, fixes) {
  Object.assign(way, { m: way.m ?? 0, hole_m: way.hole_m ?? 0, holes: way.holes ?? 0, moving: way.moving ?? 0, idle: way.idle ?? 0, seg: way.seg ?? 0 });
  const kept = [];
  for (const [t, lat, lng, speed, acc] of fixes) {
    if (!(acc > 0 && acc <= ACCURATE_M)) continue;
    const last = way.last;
    const keep = () => { way.last = [t, lat, lng]; kept.push([t, lat, lng, speed, Math.round(acc), way.seg]); };
    if (!last) { keep(); continue; }
    const ms = t - last[0];
    if (ms <= 0) continue;
    const m = haversineM(last[1], last[2], lat, lng), pace = m / (ms / 1000);
    if (pace > FASTEST && m > 80) continue;
    if (ms > HOLE_MS && m > HOLE_M) {
      Object.assign(way, { holes: way.holes + 1, hole_m: way.hole_m + m, seg: way.seg + 1, stood: 0 });
      keep();
      continue;
    }
    if (m < Math.max(4, Math.min(12, acc * 0.45)) && ((speed !== null && speed < 0.7) || pace < 0.8)) { way.idle += ms - (way.stood ?? 0); way.stood = ms; continue; }
    way.m += m;
    if (pace >= 1 || speed >= 1) way.moving += ms - (way.stood ?? 0); else way.idle += ms - (way.stood ?? 0);
    way.stood = 0;
    keep();
  }
  return kept;
}

/** Leaves out what lies on a straight line anyway (Douglas and Peucker). */
function fewer(p, most = 6) {
  if (p.length < 3) return p;
  const cos = Math.cos((p[0][1] * Math.PI) / 180), x = (i) => p[i][2] * 111320 * cos, y = (i) => p[i][1] * 110540;
  const keep = new Uint8Array(p.length), todo = [[0, p.length - 1]];
  keep[0] = keep[p.length - 1] = 1;
  while (todo.length) {
    const [a, b] = todo.pop(), dx = x(b) - x(a), dy = y(b) - y(a), len = dx * dx + dy * dy;
    let worst = 0, at = -1;
    for (let i = a + 1; i < b; i++) {
      const s = len ? Math.min(1, Math.max(0, ((x(i) - x(a)) * dx + (y(i) - y(a)) * dy) / len)) : 0;
      const d = Math.hypot(x(i) - x(a) - s * dx, y(i) - y(a) - s * dy);
      if (d > worst) [worst, at] = [d, i];
    }
    if (worst > most) { keep[at] = 1; todo.push([a, at], [at, b]); }
  }
  return p.filter((_, i) => keep[i]);
}

export function encodeLine(points) {
  let out = "", la = 0, ln = 0;
  const put = (v) => { let n = v < 0 ? ~(v << 1) : v << 1; while (n >= 32) { out += String.fromCharCode((32 | (n & 31)) + 63); n >>= 5; } out += String.fromCharCode(n + 63); };
  for (const [, lat, lng] of points) {
    const a = Math.round(lat * 1e5), b = Math.round(lng * 1e5);
    put(a - la); put(b - ln);
    [la, ln] = [a, b];
  }
  return out;
}

const pieces = (points) => {
  const out = [];
  for (const p of points) (out.at(-1)?.[0][5] === p[5] ? out.at(-1) : out[out.push([]) - 1]).push(p);
  return out;
};

/** Highest and lowest speed, stops, and the speed along the way, as the app has them (TripStats). */
export function statsOf(points) {
  const way = [0], time = [0], speeds = points.filter((p) => p[3] !== null && p[4] <= 25 && p[3] <= FASTEST).map((p) => p[3] * 3.6);
  let stops = 0, max = null, slow = null;
  for (let i = 1; i < points.length; i++) {
    const a = points[i - 1], b = points[i], sec = (b[0] - a[0]) / 1000;
    if (a[5] !== b[5] || sec <= 0) continue;
    const m = haversineM(a[1], a[2], b[1], b[2]), stood = m / sec < 0.8;
    if (stood && sec >= 15) stops++;
    way.push(way.at(-1) + m);
    time.push(time.at(-1) + (stood ? 0 : sec));
  }
  // One wild reading is not a top speed: the middle of three counts.
  for (let i = 2; i < speeds.length; i++) max = Math.max(max ?? 0, [speeds[i - 2], speeds[i - 1], speeds[i]].sort((a, b) => a - b)[1]);
  for (let from = 0, to = 0; to < way.length; to++) {
    while (way[to] - way[from + (from < to ? 1 : 0)] >= 500) from++;
    const m = way[to] - way[from], sec = time[to] - time[from];
    if (m >= 500 && sec > 0) slow = Math.min(slow ?? Infinity, (m / sec) * 3.6);
  }
  const profile = [], all = way.at(-1);
  if (all >= 1000) {
    const parts = Math.min(48, Math.max(8, Math.floor(all / 250)));
    for (let n = 1, i = 0; n <= parts; n++) {
      const from = i;
      while (i < way.length - 1 && way[i] < (all * n) / parts) i++;
      const sec = time[i] - time[from];
      profile.push(sec <= 0 ? 0 : Math.round(Math.min(160, ((way[i] - way[from]) / sec) * 3.6) * 10) / 10);
    }
  }
  return { max_kmh: max, slow_kmh: slow, stops, profile };
}

// ---------- For the owner's records ----------
const open = (DB, bikeId) => DB.prepare("SELECT * FROM shares WHERE bike_id = ? AND status IN ('waiting', 'riding')").bind(bikeId).first();
const over = (s) => s.status === "waiting" && Date.parse(s.expires_at) <= Date.now();

/** What Home shows: only what changes seldom. */
export async function shareOf(DB, bikeId) {
  const s = await open(DB, bikeId);
  if (!s || over(s)) return null;
  return { id: s.id, status: s.status, rider_name: s.rider_name, token: s.status === "waiting" ? s.token : undefined, expires_at: s.expires_at, ride_id: s.ride_id, started_at: s.started_at, signal: s.signal, signal_at: s.signal_at };
}

export const endingOf = (DB, rideId, at) => [
  DB.prepare("DELETE FROM share_points WHERE share_id IN (SELECT id FROM shares WHERE ride_id = ?)").bind(rideId),
  DB.prepare("UPDATE shares SET status = 'ended', ended_at = ?, phone_key = NULL WHERE ride_id = ? AND status = 'riding'").bind(at, rideId),
];

/** The figures of a lent trip at its end, or null for a trip of the owner. */
export async function closingOf(DB, rideId, at) {
  const s = await DB.prepare("SELECT * FROM shares WHERE ride_id = ? AND status = 'riding'").bind(rideId).first();
  if (!s) return null;
  const rows = (await DB.prepare("SELECT points FROM share_points WHERE share_id = ? ORDER BY seq").bind(s.id).all()).results || [];
  const points = rows.flatMap((r) => JSON.parse(r.points)), way = safeJsonParse(s.way_json, {}), first = points[0] || way.first, last = points.at(-1) || way.first;
  return {
    figures: {
      gps_distance_m: Math.round((way.m || 0) + (way.hole_m || 0)), distance_source: "gps", odo_km: null,
      elapsed_sec: Math.max(0, Math.round((Date.parse(at) - Date.parse(s.started_at)) / 1000)),
      moving_sec: Math.round((way.moving || 0) / 1000), idle_sec: Math.round((way.idle || 0) / 1000), paused_sec: 0, gap_count: way.holes || 0,
      start_lat: first?.[1] ?? null, start_lng: first?.[2] ?? null, end_lat: last?.[1] ?? null, end_lng: last?.[2] ?? null,
      track_quality: way.holes ? "gaps" : "good", stats: statsOf(points), close_method: "owner_ended",
      track_polyline: pieces(points).filter((p) => p.length > 1).map((p) => encodeLine(fewer(p))).join(" "),
    },
    after: [DB.prepare("UPDATE rides SET gap_m = ? WHERE id = ?").bind(way.hole_m ? Math.round(way.hole_m) : null, rideId), ...endingOf(DB, rideId, nowIso())],
  };
}

// ---------- In the owner's object ----------
export class Shares {
  constructor(storage, accounts, people) {
    Object.assign(this, { sql: storage.sql, storage, accounts, people });
    this.minute = { at: 0, n: 0 };
  }
  one(query, ...a) { return this.sql.exec(query, ...a).toArray()[0] ?? null; }

  /** Links that are over are forgotten in the shared database too; what fails is tried next time. */
  async forget() {
    const gone = this.sql.exec("SELECT id, token FROM shares WHERE link_gone = 0 AND (status IN ('ended', 'cancelled') OR (status = 'waiting' AND expires_at <= ?))", nowIso()).toArray();
    for (const s of gone) {
      try {
        await this.accounts.prepare("DELETE FROM vehicle_links WHERE hash = ?").bind(await hashOf(s.token)).run();
        this.sql.exec("UPDATE shares SET link_gone = 1, status = CASE status WHEN 'waiting' THEN 'expired' ELSE status END WHERE id = ?", s.id).toArray();
      } catch (e) {
        logEvent("link_not_forgotten", { error: String(e?.message || e).slice(0, 120) });
      }
    }
  }

  /** What the owner asks, under /api/shares. */
  async owner(request, url, userId) {
    const path = url.pathname, method = request.method;
    if (path === "/api/shares/live" && method === "GET") return this.live(url);
    if (path === "/api/shares" && method === "POST") return this.lend(await request.json().catch(() => ({})), url, userId);
    const id = /^\/api\/shares\/([^/]+)\/cancel$/.exec(path)?.[1];
    if (id && method === "POST") {
      const s = this.one("SELECT * FROM shares WHERE id = ?", id);
      if (!s) return errRes("Not found", 404);
      if (s.status === "riding") return errRes("The trip has already started. End it instead.", 409);
      this.sql.exec("UPDATE shares SET status = 'cancelled', ended_at = ? WHERE id = ? AND status = 'waiting'", nowIso(), id).toArray();
      await this.forget();
      return jsonRes({ ok: true });
    }
    return errRes("Not found", 404);
  }

  async lend(body, url, userId) {
    const bike = this.one("SELECT id FROM bikes WHERE id = ? AND is_active = 1", String(body.bike_id || ""));
    if (!bike) return errRes("Bike not found.", 404);
    const name = cleanName(body.rider_name) || null;
    await this.forget();
    if (this.one("SELECT 1 FROM rides WHERE bike_id = ? AND status = 'open'", bike.id)) return errRes("A trip is still open on this vehicle. End it first.", 409);
    let s = this.one("SELECT * FROM shares WHERE bike_id = ? AND status = 'waiting'", bike.id);
    const until = new Date(Date.now() + WAIT_MS).toISOString();
    if (s) {
      // The same link again, so that asking twice does not make the first one useless.
      this.sql.exec("UPDATE shares SET rider_name = ?, expires_at = ? WHERE id = ?", name, until, s.id).toArray();
    } else {
      s = { id: uid("share"), token: newToken() };
      await this.accounts.prepare("INSERT INTO vehicle_links (hash, user_id, created_at) VALUES (?, ?, ?)").bind(await hashOf(s.token), userId, nowIso()).run();
      this.sql.exec("INSERT INTO shares (id, bike_id, token, rider_name, created_at, expires_at) VALUES (?, ?, ?, ?, ?, ?)", s.id, bike.id, s.token, name, nowIso(), until).toArray();
    }
    return jsonRes({ ok: true, share: { id: s.id, status: "waiting", rider_name: name, url: `${url.origin}/ride#${s.token}`, expires_at: until } }, 201);
  }

  /** The trip as it is now, with only the positions that the app does not have yet. */
  live(url) {
    const s = this.one("SELECT * FROM shares WHERE bike_id = ? AND status = 'riding'", url.searchParams.get("bike_id") || "");
    if (!s) return jsonRes({ ok: true, share: null });
    const from = url.searchParams.get("share") === s.id ? Math.max(0, Number(url.searchParams.get("after")) || 0) : 0;
    const rows = this.sql.exec("SELECT points FROM share_points WHERE share_id = ? AND seq >= ? ORDER BY seq", s.id, from).toArray();
    const way = safeJsonParse(s.way_json, {});
    return jsonRes({
      ok: true, after: s.chunks, whole: from === 0, now: nowIso(),
      points: rows.flatMap((r) => JSON.parse(r.points).map(([, lat, lng, , , seg]) => [lat, lng, seg])),
      share: {
        id: s.id, ride_id: s.ride_id, rider_name: s.rider_name, started_at: s.started_at, seen_at: s.seen_at, signal: s.signal, signal_at: s.signal_at,
        distance_m: Math.round((way.m || 0) + (way.hole_m || 0)), hole_m: Math.round(way.hole_m || 0), moving_sec: Math.round((way.moving || 0) / 1000),
        in_app: !!way.app, own: !!s.person_id, here: way.now ?? null,
      },
    });
  }

  // ---------- Whoever has the vehicle ----------
  /** Asked by worker.js, which has found out from the link whose object this is. */
  async rider(what, q) {
    const at = Math.floor(Date.now() / 60000);
    if (this.minute.at !== at) this.minute = { at, n: 0 };
    if (++this.minute.n > MOST_IN_A_MINUTE) return errRes("Too many requests. Please wait a minute.", 429);
    const s = this.one("SELECT * FROM shares WHERE token = ?", String(q.token || "")), p = s ? null : this.people.byToken(String(q.token || ""));
    if (p) return this.person(p, what, q, this.keyOf(q));
    if (!s || over(s) || !["waiting", "riding"].includes(s.status)) return errRes("This link is over.", 410, { gone: true });
    const key = this.keyOf(q);
    if (what === "state") return this.state(s, key, q.owner);
    if (!key) return errRes("Not found", 404);
    const fixes = this.fixesOf(s, q);
    if (what === "start") return this.start(s, key, q, fixes);
    if (what === "fixes") return this.go(s, key, q, fixes);
    return errRes("Not found", 404);
  }

  keyOf(q) { return typeof q.key === "string" && /^[A-Za-z0-9-]{16,64}$/.test(q.key) ? q.key : null; }

  /** The trip that someone with a link of their own is on now. */
  tripOf(person) { return this.one("SELECT * FROM shares WHERE person_id = ? AND status = 'riding'", person.id); }

  /** Someone who uses the vehicle again and again (people.js): the same trip, but any number of them. */
  async person(p, what, q, key) {
    const about = async (res) => {
      if (!res.ok) return res;
      return jsonRes({ ...(await res.json()), person: { name: p.name, ...this.people.account(p.id), entries: this.people.entries(p.id, 20) } });
    };
    const trip = this.tripOf(p);
    // For the state the trip that could be started is made up; it is saved only when it starts.
    const next = { id: uid("share"), bike_id: p.bike_id, person_id: p.id, status: "waiting", rider_name: p.name, way_json: "{}", chunks: 0, signal: "ok" };
    if (what === "state") return about(this.state(trip ?? next, key, q.owner));
    if (!key) return errRes("Not found", 404);
    if (what === "fixes") return trip ? this.go(trip, key, q, this.fixesOf(trip, q)) : errRes("The trip has ended.", 410, { gone: true, person: true });
    if (what !== "start") return errRes("Not found", 404);
    q = { ...q, name: p.name };
    if (trip) return about(this.start(trip, key, q, this.fixesOf(trip, q)));
    await this.forget();
    if (this.one("SELECT 1 FROM shares WHERE bike_id = ? AND status IN ('waiting', 'riding')", p.bike_id)) return errRes("Another trip is open on this vehicle. Ask the owner to end it.", 409, { busy: true });
    // Its token is never given to anyone; the link stays the person's own.
    this.sql.exec("INSERT INTO shares (id, bike_id, token, rider_name, person_id, created_at, expires_at) VALUES (?, ?, ?, ?, ?, ?, ?)", next.id, p.bike_id, `person:${next.id}`, p.name, p.id, nowIso(), new Date(Date.now() + WAIT_MS).toISOString()).toArray();
    const res = this.start(this.one("SELECT * FROM shares WHERE id = ?", next.id), key, q, this.fixesOf(next, q));
    if (!res.ok) this.sql.exec("DELETE FROM shares WHERE id = ?", next.id).toArray();
    return about(res);
  }

  fixesOf(s, q) {
    // Their clock can be wrong; what counts is how long ago something was.
    const shift = Date.now() - (parseNum(q.now) ?? Date.now()), first = s.started_at ? Date.parse(s.started_at) - 60000 : Date.now() - 120000;
    return (Array.isArray(q.fixes) ? q.fixes : []).slice(0, MOST_FIXES).flatMap((f) => {
      if (!Array.isArray(f)) return [];
      const [t, lat, lng, speed, acc] = f.map(parseNum);
      if (t === null || lat === null || lng === null || acc === null || Math.abs(lat) > 90 || Math.abs(lng) > 180) return [];
      const when = Math.round(t + shift);
      return when < first || when > Date.now() + 5000 ? [] : [[when, Math.round(lat * 1e6) / 1e6, Math.round(lng * 1e6) / 1e6, speed !== null && speed >= 0 && speed < 90 ? Math.round(speed * 100) / 100 : null, Math.max(1, acc)]];
    }).sort((a, b) => a[0] - b[0]);
  }

  state(s, key, owner) {
    const bike = this.one("SELECT name, reg_number FROM bikes WHERE id = ?", s.bike_id), way = safeJsonParse(s.way_json, {});
    const mine = s.status === "riding" && key !== null && s.phone_key === key;
    return jsonRes({
      ok: true, status: s.status, owner: owner || null, vehicle: bike?.name || "My Bike", number: bike?.reg_number || null, rider_name: s.rider_name,
      ...(s.status === "riding" ? { mine, quiet: Date.now() - Date.parse(s.seen_at || s.started_at) > QUIET_MS } : { busy: !!this.one("SELECT 1 FROM rides WHERE bike_id = ? AND status = 'open'", s.bike_id) }),
      ...(mine ? { started_at: s.started_at, now: nowIso(), distance_m: Math.round((way.m || 0) + (way.hole_m || 0)) } : {}),
    });
  }

  start(s, key, q, fixes) {
    if (s.status === "riding") {
      if (s.phone_key === key) return this.state(s, key, q.owner);
      // The page was closed and its memory lost, or the trip goes on with another phone.
      if (Date.now() - Date.parse(s.seen_at || s.started_at) <= QUIET_MS) return errRes("This trip is already running on another phone.", 409, { other: true });
      this.sql.exec("UPDATE shares SET phone_key = ? WHERE id = ?", key, s.id).toArray();
      return this.go({ ...s, phone_key: key }, key, q, fixes);
    }
    // Without a position there is no trip.
    const fix = fixes.filter((f) => f[4] <= 1000).at(-1);
    if (!fix) return errRes("Turn on location to start.", 422, { location: true });
    const bike = this.one("SELECT id FROM bikes WHERE id = ? AND is_active = 1", s.bike_id);
    if (!bike) return errRes("This link is over.", 410, { gone: true });
    if (this.one("SELECT 1 FROM rides WHERE bike_id = ? AND status = 'open'", s.bike_id)) return errRes("Another trip is open on this vehicle. Ask the owner to end it.", 409, { busy: true });
    const ts = nowIso(), rideId = uid("ride"), name = cleanName(q.name) || s.rider_name || "Someone else", way = { first: fix, now: [...fix] };
    const kept = take(way, [fix]);
    this.storage.transactionSync(() => {
      this.sql.exec(`INSERT INTO rides (id, bike_id, owner_id, client_ride_id, business_date, ride_purpose, distance_mode, start_at, distance_source, start_lat, start_lng, track_state, status, stops_json, rider_name, person_id, version, created_at, updated_at)
        VALUES (?, ?, 'owner', ?, ?, 'personal', 'gps_only', ?, 'gps', ?, ?, 'recording', 'open', '[]', ?, ?, 1, ?, ?)`, rideId, s.bike_id, s.id, toIstDateStr(ts), ts, fix[1], fix[2], name, s.person_id ?? null, ts, ts).toArray();
      this.sql.exec("UPDATE shares SET status = 'riding', rider_name = ?, phone_key = ?, ride_id = ?, started_at = ?, seen_at = ?, signal = 'ok', signal_at = ?, way_json = ?, chunks = ? WHERE id = ?", name, key, rideId, ts, ts, ts, JSON.stringify(way), kept.length ? 1 : 0, s.id).toArray();
      if (kept.length) this.sql.exec("INSERT INTO share_points (share_id, seq, points) VALUES (?, 0, ?)", s.id, JSON.stringify(kept)).toArray();
    });
    return this.state(this.one("SELECT * FROM shares WHERE id = ?", s.id), key, q.owner);
  }

  go(s, key, q, fixes) {
    if (s.status !== "riding") return errRes("The trip has not started.", 409);
    if (s.phone_key !== key) return errRes("This trip goes on with another phone.", 409, { other: true });
    const way = safeJsonParse(s.way_json, {}), ts = nowIso(), newest = fixes.filter((f) => f[0] > (way.now?.[0] ?? 0)).at(-1);
    const kept = take(way, fixes);
    if (newest) way.now = newest;
    // The page can still be open, or be closed, while the app on the same phone goes on.
    const inApp = way.app && Date.now() - way.app < 60000 && !q.app;
    if (q.app) way.app = Date.now();
    const signal = inApp ? s.signal : ["ok", "off", "closed"].includes(q.signal) ? q.signal : "ok";
    this.storage.transactionSync(() => {
      if (kept.length) this.sql.exec("INSERT INTO share_points (share_id, seq, points) VALUES (?, ?, ?)", s.id, s.chunks, JSON.stringify(kept)).toArray();
      this.sql.exec("UPDATE shares SET seen_at = ?, way_json = ?, chunks = ? WHERE id = ?", ts, JSON.stringify(way), s.chunks + (kept.length ? 1 : 0), s.id).toArray();
      if (signal !== s.signal) this.sql.exec("UPDATE shares SET signal = ?, signal_at = ? WHERE id = ?", signal, ts, s.id).toArray();
    });
    return jsonRes({ ok: true, status: "riding", in_app: !!inApp, distance_m: Math.round((way.m || 0) + (way.hole_m || 0)) });
  }
}
