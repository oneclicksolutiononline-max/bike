// Where someone went during the day, and with what. A journey with the own bike is a trip like any
// other; everything else stands only here, so an auto never adds to the bike's kilometres or costs.

export const MODES = ["ask", "bike", "auto", "bus", "train", "taxi", "other", "walk"];
/** So long the way itself is kept. After that a line stays: day, from, to, with what, how far and what was paid. */
export const KEEP_DAYS = 60;

const num = (v) => { const n = typeof v === "number" ? v : parseFloat(v); return Number.isFinite(n) ? n : null; };
const word = (v, n) => (typeof v === "string" && v.trim() ? v.trim().slice(0, n) : null);
const place = (lat, lng) => { const a = num(lat), b = num(lng); return a !== null && b !== null && Math.abs(a) <= 90 && Math.abs(b) <= 180 ? [a, b] : [null, null]; };
const when = (v) => { const d = new Date(v ?? NaN); return Number.isNaN(d.getTime()) ? null : d; };
const metres = (aLat, aLng, bLat, bLng) => {
  const r = Math.PI / 180, x = (bLng - aLng) * r * Math.cos(((aLat + bLat) / 2) * r), y = (bLat - aLat) * r;
  return Math.sqrt(x * x + y * y) * 6371000;
};

/** What the app may change of a journey, or a text saying what is wrong with it. */
function changesOf(body) {
  const out = {};
  if (body.mode !== undefined) {
    if (!MODES.includes(body.mode)) return "Choose how you went.";
    out.mode = body.mode;
  }
  if (body.fare !== undefined) {
    const none = body.fare === null || body.fare === "", rs = num(body.fare);
    if (!none && !(rs !== null && rs >= 0 && rs <= 1e6)) return "Enter the amount.";
    out.fare_paise = none ? null : Math.round(rs * 100);
  }
  if (body.note !== undefined) out.note = word(body.note, 300);
  for (const k of ["start_place", "end_place"]) if (body[k] !== undefined) out[k] = word(body[k], 160);
  if (body.distance_km !== undefined) {
    const km = num(body.distance_km);
    if (!(km >= 0.05 && km <= 5000)) return "Enter how many kilometres it was.";
    out.distance_m = Math.round(km * 1000);
  }
  return out;
}

/** The way is taken off old journeys, and what nobody answered in all that time is not the bike. */
export async function thinJourneys(env, today) {
  const before = new Date(Date.parse(`${today}T00:00:00Z`) - KEEP_DAYS * 864e5).toISOString().slice(0, 10);
  await env.DB.prepare(`UPDATE journeys SET start_lat = NULL, start_lng = NULL, end_lat = NULL, end_lng = NULL, track_polyline = NULL,
    mode = CASE mode WHEN 'ask' THEN 'other' ELSE mode END, thinned_at = ? WHERE thinned_at IS NULL AND business_date < ?`).bind(new Date().toISOString(), before).run();
  return true;
}

/** Journeys nobody has said anything about yet, the newest first. */
export const openJourneys = async (env) => (await env.DB.prepare(
  "SELECT id, client_id, bike_id, start_at, end_at, start_place, end_place, start_lat, start_lng, distance_m FROM journeys WHERE mode = 'ask' ORDER BY start_at DESC LIMIT 10").all()).results || [];

/**
 * A trip that starts where the bike was left proves that the journeys in between were made with
 * something else, when the last of them ended somewhere else. If it came back to the bike, it may
 * have been the bike both ways, so nothing is settled. What someone has said is never changed.
 */
export async function settleByTrip(env, ride) {
  if (!ride || ride.start_lat == null || ride.start_lng == null) return 0;
  const left = await env.DB.prepare(`SELECT end_lat, end_lng, COALESCE(end_at, start_at) AS at FROM rides
    WHERE bike_id = ? AND id != ? AND status != 'open' AND start_at < ? ORDER BY start_at DESC LIMIT 1`).bind(ride.bike_id, ride.id, ride.start_at).first();
  if (!left || left.end_lat == null || metres(left.end_lat, left.end_lng, ride.start_lat, ride.start_lng) > 80) return 0;
  const { results: between } = await env.DB.prepare("SELECT id, mode, end_lat, end_lng FROM journeys WHERE start_at >= ? AND end_at <= ? AND ride_id IS NULL ORDER BY end_at").bind(left.at, ride.start_at).all();
  const last = between?.at(-1);
  if (!last || last.end_lat == null || metres(last.end_lat, last.end_lng, left.end_lat, left.end_lng) < 200) return 0;
  const open = between.filter((x) => x.mode === "ask");
  for (const x of open) await env.DB.prepare("UPDATE journeys SET mode = 'other', updated_at = ? WHERE id = ?").bind(new Date().toISOString(), x.id).run();
  return open.length;
}

/**
 * tools: { json, error, uid, dayOf, addRide(body, track), removeRide(ride) }.
 * Null when the address is none of these.
 */
export async function handleJourneys({ env, path, method, request, url, today, tools }) {
  const { json, error, uid, dayOf, addRide, removeRide } = tools, now = () => new Date().toISOString();
  const find = (id) => env.DB.prepare("SELECT * FROM journeys WHERE id = ? OR client_id = ?").bind(id, id).first();
  const shown = ({ owner_id, ...j }) => j;
  const save = async (id, fields) => {
    const keys = Object.keys(fields);
    await env.DB.prepare(`UPDATE journeys SET ${keys.map((k) => `${k} = ?`).join(", ")}${keys.length ? ", " : ""}updated_at = ? WHERE id = ?`).bind(...Object.values(fields), now(), id).run();
    return find(id);
  };
  /** Makes the trip of a journey with the bike, or takes it away again. */
  const match = async (j, bikeId, purpose) => {
    const ride = j.ride_id ? await env.DB.prepare("SELECT * FROM rides WHERE id = ?").bind(j.ride_id).first() : null;
    if (j.mode !== "bike") {
      if (ride) await removeRide(ride);
      return j.ride_id ? save(j.id, { ride_id: null }) : j;
    }
    if (ride) return j;
    const bike = bikeId || j.bike_id || (await env.DB.prepare("SELECT id FROM bikes WHERE is_active = 1 ORDER BY created_at LIMIT 1").first())?.id;
    const made = await addRide({ bike_id: bike, distance_km: j.distance_m / 1000, at: j.start_at, note: j.note, start_place: j.start_place, end_place: j.end_place, ride_purpose: purpose, client_id: `journey_${j.id}_${Date.now()}` }, j);
    if (made.error) return made;
    await settleByTrip(env, made.ride);
    return save(j.id, { ride_id: made.ride.id, bike_id: bike, fare_paise: null });
  };

  if (path === "/api/journeys" && method === "POST") {
    const body = await request.json(), start = when(body.start_at), end = when(body.end_at) ?? start;
    if (!start || end < start || end.getTime() > Date.now() + 6e5 || end - start > 36 * 3600e3) return error("Check the time.");
    const change = changesOf({ mode: "ask", ...body });
    if (typeof change === "string") return error(change);
    if (change.distance_m === undefined) return error("Enter how many kilometres it was.");
    const clientId = word(body.client_id, 100), had = clientId && await find(clientId);
    if (had) return json({ ok: true, journey: shown(had), idempotent_replay: true });
    const [sLat, sLng] = place(body.start_lat, body.start_lng), [eLat, eLng] = place(body.end_lat, body.end_lng), id = uid("jrn"), ts = now();
    const line = typeof body.track_polyline === "string" && body.track_polyline.length <= 200000 ? body.track_polyline : null;
    await env.DB.prepare(`INSERT INTO journeys (id, owner_id, client_id, bike_id, business_date, start_at, end_at, start_place, end_place, start_lat, start_lng, end_lat, end_lng,
      distance_m, moving_sec, track_polyline, mode, fare_paise, note, created_at, updated_at) VALUES (?, 'owner', ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`).bind(
      id, clientId, word(body.bike_id, 60), dayOf(start.toISOString()), start.toISOString(), end.toISOString(), change.start_place ?? null, change.end_place ?? null, sLat, sLng, eLat, eLng,
      change.distance_m, num(body.moving_sec), line, change.mode, change.fare_paise ?? null, change.note ?? null, ts, ts).run();
    const j = await match(await find(id), word(body.bike_id, 60), body.ride_purpose);
    if (j.error) { await env.DB.prepare("DELETE FROM journeys WHERE id = ?").bind(id).run(); return error(j.error, j.status); }
    return json({ ok: true, journey: shown(j) }, 201);
  }

  // A month: every journey, and the trips of the bikes among them.
  if (path === "/api/journeys" && method === "GET") {
    const month = /^\d{4}-\d{2}$/.test(url.searchParams.get("month") || "") ? url.searchParams.get("month") : today.slice(0, 7);
    const [js, rs] = await Promise.all([
      env.DB.prepare("SELECT * FROM journeys WHERE business_date LIKE ? AND ride_id IS NULL").bind(`${month}-%`).all(),
      env.DB.prepare(`SELECT rides.id, bike_id, bikes.name AS bike_name, business_date, start_at, end_at, start_place, end_place, distance_m, est_fuel_cost_paise, note, ride_purpose, close_method
        FROM rides LEFT JOIN bikes ON bikes.id = rides.bike_id WHERE rides.status != 'open' AND rider_name IS NULL AND business_date LIKE ?`).bind(`${month}-%`).all(),
    ]);
    const list = [
      ...(js.results || []).map((j) => { const { track_polyline, ...rest } = shown(j); return { ...rest, kind: "journey" }; }),
      ...(rs.results || []).map((r) => ({ ...r, kind: "ride", mode: "bike" })),
    ].sort((a, b) => b.start_at.localeCompare(a.start_at));
    const totals = {};
    for (const x of list) {
      const t = (totals[x.mode] ||= { n: 0, distance_m: 0, paid_paise: 0 });
      t.n++; t.distance_m += x.distance_m || 0; t.paid_paise += (x.kind === "ride" ? x.est_fuel_cost_paise : x.fare_paise) || 0;
    }
    return json({ ok: true, month, list, totals, keep_days: KEEP_DAYS });
  }

  if (path === "/api/journeys" && method === "DELETE") {
    // Trips of the bike stay: they are part of its records and are deleted in Trips.
    const day = url.searchParams.get("date"), all = url.searchParams.get("all") === "1";
    if (!all && !/^\d{4}-\d{2}-\d{2}$/.test(day || "")) return error("Choose a day.");
    const r = await env.DB.prepare(`DELETE FROM journeys WHERE ride_id IS NULL ${all ? "" : "AND business_date = ?"}`).bind(...(all ? [] : [day])).run();
    return json({ ok: true, deleted: r.meta?.changes ?? 0 });
  }

  const one = path.match(/^\/api\/journeys\/([^/]+)$/);
  if (!one) return null;
  const j = await find(decodeURIComponent(one[1]));
  if (method === "DELETE") {
    if (j?.ride_id) { const ride = await env.DB.prepare("SELECT * FROM rides WHERE id = ?").bind(j.ride_id).first(); if (ride) await removeRide(ride); }
    if (j) await env.DB.prepare("DELETE FROM journeys WHERE id = ?").bind(j.id).run();
    return json({ ok: true });
  }
  if (!j) return error("This journey is no longer there.", 404);
  if (method === "GET") return json({ ok: true, journey: shown(j) });
  if (method !== "PUT") return null;
  const body = await request.json(), change = changesOf(body);
  if (typeof change === "string") return error(change);
  const was = { mode: j.mode, fare_paise: j.fare_paise }, next = await match(await save(j.id, change), word(body.bike_id, 60), body.ride_purpose);
  if (next.error) { await save(j.id, was); return error(next.error, next.status); }
  return json({ ok: true, journey: shown(next) });
}
