// The meter of the vehicle, read when the day starts and when it ends.
//
// Every distance in the app sits on one scale: readings, fills, services and what was seen in the
// tank. A bike that was entered without its meter has a scale that began at 0. The first real
// reading moves that whole scale to where the meter stands, so nothing was "ridden" by it: trips,
// petrol and services stay as they are. From then on the meter says how far the bike has come, and
// what no trip accounts for is shown.

/** More than this beyond what the trips say is asked about: a wrong digit is more likely. */
const MUCH_M = 300e3;
/** A service is never planned further ahead than this, so such a number was read off the meter. */
const FAR_M = 20000e3;
const IST = 5.5 * 3600e3, FROM_HERE = "from_here";

const dayStart = (ymd) => Date.parse(`${ymd}T00:00:00Z`) - IST;
const iso = (ms) => new Date(ms).toISOString();
const one = (env, sql, ...args) => env.DB.prepare(sql).bind(...args).first();
const many = async (env, sql, ...args) => (await env.DB.prepare(sql).bind(...args).all()).results || [];

/** Whether anything but the start of the app's own counting has ever been read off the meter. */
const hasRead = async (env, bikeId) => !!(await one(env, "SELECT 1 AS x FROM readings WHERE bike_id = ? AND odo_m > 0 LIMIT 1", bikeId));

/** Where the scale stood at a moment: the reading before it and what was tracked since. */
async function standsAt(env, bike, at, but = "") {
  const prev = await one(env, "SELECT id, odo_m, reading_at FROM readings WHERE bike_id = ? AND reading_at < ? AND id <> ? ORDER BY reading_at DESC, odo_m DESC LIMIT 1", bike.id, at, but);
  const since = await one(env, `SELECT COALESCE(SUM(distance_m), 0) AS m FROM rides WHERE bike_id = ? AND status != 'open' AND distance_source != 'odo'
    AND distance_m IS NOT NULL AND start_at >= ? AND start_at < ?`, bike.id, prev?.reading_at ?? "", at);
  return { prev, m: (prev ? prev.odo_m : bike.virtual_odo_base_m ?? bike.initial_odo_m ?? 0) + (since?.m || 0) };
}

/** Moves everything before [at] by [d]. What was only placed by the distance until then moves up to [until]. */
function shift(env, bike, d, at, until, services) {
  const run = (sql, ...args) => env.DB.prepare(sql).bind(...args);
  const near = (c) => `${c} = CASE WHEN ${c} - ?1 > ${FAR_M} THEN ${c} ELSE ${c} + ?2 END`;
  return [
    run("UPDATE readings SET odo_m = odo_m + ? WHERE bike_id = ? AND reading_at < ?", d, bike.id, at),
    run("UPDATE rides SET start_odo_m = start_odo_m + ?1, end_odo_m = end_odo_m + ?1 WHERE bike_id = ?2 AND start_at < ?3 AND (start_odo_m IS NOT NULL OR end_odo_m IS NOT NULL)", d, bike.id, at),
    run("UPDATE fuel_logs SET odo_m = odo_m + ? WHERE bike_id = ? AND filled_at < ? AND odo_m IS NOT NULL", d, bike.id, at),
    run("UPDATE fuel_logs SET gps_total_m = gps_total_m + ? WHERE bike_id = ? AND filled_at < ? AND odo_m IS NULL AND gps_total_m IS NOT NULL", d, bike.id, until),
    ...["maintenance_bills", "maintenance_items"].map((t) => run(`UPDATE ${t} SET odo_m = odo_m + ? WHERE bike_id = ? AND created_at < ? AND odo_m IS NOT NULL`, d, bike.id, at)),
    run("UPDATE bikes SET initial_odo_m = initial_odo_m + ?1, virtual_odo_base_m = virtual_odo_base_m + ?1 WHERE id = ?2", d, bike.id),
    run("UPDATE bikes SET seen_fuel_odo_m = seen_fuel_odo_m + ? WHERE id = ? AND seen_fuel_at < ?", d, bike.id, until),
    ...(services === null ? [] : ["due_odo_m", "last_completed_odo_m"].map((c) =>
      run(`UPDATE service_schedules SET ${near(c)} WHERE bike_id = ?3 AND ${c} IS NOT NULL`, services, d, bike.id))),
  ];
}
/** The same for what was only placed after a reading that is corrected now. */
const moveAfter = (env, bikeId, d, from, until) => [
  env.DB.prepare("UPDATE fuel_logs SET gps_total_m = gps_total_m + ? WHERE bike_id = ? AND filled_at >= ? AND filled_at < ? AND odo_m IS NULL AND gps_total_m IS NOT NULL").bind(d, bikeId, from, until),
  env.DB.prepare("UPDATE bikes SET seen_fuel_odo_m = seen_fuel_odo_m + ? WHERE id = ? AND seen_fuel_at >= ? AND seen_fuel_at < ?").bind(d, bikeId, from, until),
];
const END = "9999";

/**
 * A meter reading typed with petrol or a bill, on a bike whose meter was never told: a big number
 * is where the meter stands, not a distance that was ridden since yesterday.
 */
export async function firstReading(env, bikeId, odoM, at) {
  const bike = odoM === null || await hasRead(env, bikeId) ? null : await one(env, "SELECT * FROM bikes WHERE id = ?", bikeId);
  if (!bike) return;
  const { m } = await standsAt(env, bike, at);
  if (odoM - m > 1000e3) await env.DB.batch(shift(env, bike, odoM - m, at, END, m));
}

/** Each day reading with what the meter and the trips say about the time since the one before it. */
async function withSince(env, bikeId, rows, before) {
  const out = [];
  let prev = before;
  for (const r of rows) {
    const shown = { id: r.id, kind: r.source === "day_start" ? "start" : "close", date: r.business_date, at: r.reading_at, odo_m: r.odo_m, from_here: r.note === FROM_HERE };
    if (prev && !shown.from_here) {
      const t = await one(env, "SELECT COALESCE(SUM(distance_m), 0) AS m, COUNT(*) AS n FROM rides WHERE bike_id = ? AND status != 'open' AND distance_m IS NOT NULL AND start_at >= ? AND start_at < ?", bikeId, prev.reading_at, r.reading_at);
      const w = await one(env, "SELECT COALESCE(SUM(distance_m), 0) AS m FROM journeys WHERE mode = 'ask' AND (bike_id IS NULL OR bike_id = ?) AND start_at >= ? AND start_at < ?", bikeId, prev.reading_at, r.reading_at);
      const meter = r.odo_m - prev.odo_m, off = meter - t.m;
      // A phone and a meter never agree to the metre, and many meters show whole kilometres only.
      const says = Math.abs(off) >= Math.max(1500, meter * 0.05);
      Object.assign(shown, { since: prev.reading_at, since_m: prev.odo_m, meter_m: meter, trips_m: t.m, trips: t.n, waiting_m: w.m, missing_m: says && off > 0 ? off : 0, over_m: says && off < 0 ? -off : 0 });
    }
    out.push(shown);
    prev = r;
  }
  return out;
}
const DAYS = "SELECT * FROM readings WHERE bike_id = ? AND source IN ('day_start', 'day_close')";
const beforeOf = (env, bikeId, at) => one(env, `${DAYS} AND reading_at < ? ORDER BY reading_at DESC LIMIT 1`, bikeId, at);
const single = async (env, r) => (await withSince(env, r.bike_id, [r], await beforeOf(env, r.bike_id, r.reading_at)))[0];

/** For Home: today's two readings, and the kilometres of the last days that are in no trip. */
export async function meterOf(env, bike, today) {
  const rows = (await many(env, `${DAYS} ORDER BY reading_at DESC LIMIT 5`, bike.id)).reverse();
  if (!rows.length) return { used: false, offer: bike.meter_working === 1 && bike.distance_mode !== "gps_only" };
  const all = await withSince(env, bike.id, rows, await beforeOf(env, bike.id, rows[0].reading_at));
  const recent = iso(dayStart(today) - 864e5).slice(0, 10), at = (k) => all.findLast((r) => r.date === today && r.kind === k) ?? null;
  return { used: true, last: all.at(-1), start: at("start"), close: at("close"), missing: all.findLast((r) => r.missing_m > 0 && r.date >= recent) ?? null };
}

/**
 * A trip added by hand after the day was closed was ridden before it, when the meter shows
 * kilometres that no trip has. Counted after it, the bike would have come that far twice.
 */
export async function beforeClose(env, bikeId, start, day, m) {
  const r = await one(env, `${DAYS} AND source = 'day_close' AND business_date = ? AND reading_at < ? ORDER BY reading_at DESC LIMIT 1`, bikeId, day, start);
  if (!r) return start;
  const s = await single(env, r);
  return (s.missing_m || 0) >= m * 0.8 ? iso(Math.max(Date.parse(s.since), Date.parse(r.reading_at) - 60e3)) : start;
}

export async function handleMeter({ env, path, method, request, url, today, tools }) {
  const { json, error, uid, dayOf, addRide, audit } = tools, now = () => iso(Date.now());

  if (path === "/api/meter" && method === "GET") {
    const bikeId = url.searchParams.get("bike_id") || "", q = url.searchParams.get("month") || "", month = /^\d{4}-\d{2}$/.test(q) ? q : today.slice(0, 7);
    const rows = await many(env, `${DAYS} AND substr(business_date, 1, 7) = ? ORDER BY reading_at`, bikeId, month);
    const first = await one(env, `${DAYS} ORDER BY reading_at LIMIT 1`, bikeId);
    return json({ ok: true, month, first_month: first?.business_date.slice(0, 7) ?? null, readings: await withSince(env, bikeId, rows, rows.length ? await beforeOf(env, bikeId, rows[0].reading_at) : null) });
  }

  if (path === "/api/meter" && method === "POST") {
    const b = await request.json(), bike = b.bike_id ? await one(env, "SELECT * FROM bikes WHERE id = ?", b.bike_id) : null;
    if (!bike) return error("Bike not found.", 404);
    const km = parseFloat(b.odo_km), kind = b.kind === "close" ? "close" : "start", odo = Math.round(km * 1000);
    if (!(km >= 0 && km < 1e6)) return error("Enter the number on the meter.");
    const sent = Date.parse(b.at), t = Number.isFinite(sent) && sent <= Date.now() ? sent : Date.now();
    const real = dayOf(iso(t)), date = /^\d{4}-\d{2}-\d{2}$/.test(b.date || "") ? b.date : real;
    if (Number.isNaN(Date.parse(date)) || date > real || dayStart(date) < t - 32 * 864e5) return error("Choose a day that has been.");
    // Said later for an earlier day. In the first hours of the night the day before is only just over.
    let at = iso(t);
    if (date < real) at = kind === "start" ? iso(dayStart(date)) : t - dayStart(real) < 4 * 3600e3 && dayStart(real) - dayStart(date) === 864e5 ? at : iso(dayStart(date) + 864e5 - 1000);
    const open = await one(env, "SELECT start_at FROM rides WHERE bike_id = ? AND status = 'open'", bike.id);
    if (open && open.start_at <= at) return error("End the trip first, then read the meter.", 422, { trip_open: true });

    const had = await one(env, `${DAYS} AND source = ? AND business_date = ?`, bike.id, `day_${kind}`, date);
    const known = await hasRead(env, bike.id), source = `day_${kind}`, ts = now();
    // Ridden on after closing: the same day ends later and further.
    const further = had && kind === "close" && at > had.reading_at && odo > had.odo_m
      && (had.note !== FROM_HERE || odo - (await standsAt(env, bike, at)).m < 1000 + (odo - had.odo_m) * 0.1);
    if (had && !further) at = had.reading_at;
    else if (kind === "start") {
      // The number of the morning, entered after the first trips.
      const from = iso(dayStart(date)), ride = await one(env, "SELECT start_at FROM rides WHERE bike_id = ? AND status != 'open' AND start_at >= ? AND start_at < ? ORDER BY start_at LIMIT 1", bike.id, from, at);
      const closed = await one(env, `${DAYS} AND source = 'day_close' AND business_date = ? AND reading_at <= ?`, bike.id, date, at);
      if (ride && known) {
        const early = iso(Date.parse(ride.start_at) - 1000);
        if (closed || Math.abs(odo - (await standsAt(env, bike, early)).m) < Math.abs(odo - (await standsAt(env, bike, at)).m)) at = early;
      } else if (closed) at = iso(Math.max(Date.parse(from), Date.parse(closed.reading_at) - 1000));
    }
    const { prev, m } = await standsAt(env, bike, at, had?.id);
    const next = await one(env, "SELECT odo_m, reading_at FROM readings WHERE bike_id = ? AND reading_at > ? AND id <> ? ORDER BY reading_at, odo_m LIMIT 1", bike.id, at, had?.id ?? "");
    const fresh = !known || b.from_here === true || (had?.note === FROM_HERE && !further);
    if (next && odo > next.odo_m) return error(`A later reading says ${(next.odo_m / 1000).toFixed(1)} km. Correct that one first.`, 422);
    if (!fresh && prev && odo < prev.odo_m) return error(`The last reading was ${(prev.odo_m / 1000).toFixed(1)} km.`, 422, { ask: "lower", last_m: prev.odo_m, now_m: m });
    if (!fresh && !b.sure && odo - m > MUCH_M) return error("That is much further than your trips say.", 422, { ask: "much", last_m: prev?.odo_m ?? m, now_m: m });

    const until = next?.reading_at ?? END, stmts = [];
    if (fresh) stmts.push(...shift(env, bike, odo - m, at, at, next ? null : m));
    // What was placed after the reading stood on its old number.
    if (had && !further) stmts.push(...moveAfter(env, bike.id, odo - had.odo_m, at, until));
    const id = had?.id ?? uid("rdg"), note = fresh ? FROM_HERE : had?.note ?? null;
    stmts.push(had
      ? env.DB.prepare("UPDATE readings SET odo_m = ?, reading_at = ?, note = ?, updated_at = ? WHERE id = ?").bind(odo, at, note, ts, id)
      : env.DB.prepare("INSERT INTO readings (id, bike_id, odo_m, reading_at, business_date, source, note, created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)")
        .bind(id, bike.id, odo, at, date, source, note, ts, ts));
    if (bike.meter_working !== 1 || bike.distance_mode === "gps_only") stmts.push(env.DB.prepare("UPDATE bikes SET meter_working = 1, distance_mode = CASE distance_mode WHEN 'gps_only' THEN 'both' ELSE distance_mode END, updated_at = ? WHERE id = ?").bind(ts, bike.id));
    await env.DB.batch(stmts);
    const saved = await one(env, "SELECT * FROM readings WHERE id = ?", id);
    await audit("reading", id, had ? "update" : "create", had, saved, fresh ? `Counted from here, moved by ${odo - m} m` : "Meter of the day");
    return json({ ok: true, reading: await single(env, saved) }, had ? 200 : 201);
  }

  const [, id, act] = path.match(/^\/api\/meter\/([^/]+)(?:\/(missing))?$/) || [];
  const r = id && await one(env, "SELECT * FROM readings WHERE id = ? AND source IN ('day_start', 'day_close')", id);
  if (id && !r) return error("Not found.", 404);

  // The kilometres that are in no trip become one, just before the meter was read.
  if (act && method === "POST") {
    const b = await request.json(), s = await single(env, r);
    if (!s.missing_m) return error("Nothing is missing any more.", 422);
    const made = await addRide({ bike_id: r.bike_id, distance_km: s.missing_m / 1000, at: iso(Math.max(Date.parse(s.since), Date.parse(r.reading_at) - 60e3)), note: b.note, ride_purpose: b.ride_purpose, client_id: b.client_id || `meter_${id}_${Date.now()}` });
    return made.error ? error(made.error, made.status) : json({ ok: true, ride: made.ride, distance_m: made.distance_m }, 201);
  }
  if (id && !act && method === "DELETE") {
    const bike = await one(env, "SELECT * FROM bikes WHERE id = ?", r.bike_id), { m } = await standsAt(env, bike, r.reading_at, id);
    const next = await one(env, "SELECT reading_at FROM readings WHERE bike_id = ? AND reading_at > ? ORDER BY reading_at LIMIT 1", r.bike_id, r.reading_at);
    await env.DB.batch([...moveAfter(env, r.bike_id, m - r.odo_m, r.reading_at, next?.reading_at ?? END), env.DB.prepare("DELETE FROM readings WHERE id = ?").bind(id)]);
    await audit("reading", id, "delete", r, null, "Meter of the day");
    return json({ ok: true });
  }
  return null;
}
