// What paid work really leaves: after petrol, costs on the way and the wear of the bike.

const PLATFORMS = /rapido|uber|ola\b|swiggy|zomato|porter|blinkit|zepto|dunzo|namma|indrive|shadowfax|delivery|parcel|courier/i;
const SLOTS = [["morning", 5, 11], ["afternoon", 11, 16], ["evening", 16, 21], ["night", 21, 5]];
// Fewer trips or hours than this are chance, not a time of day that pays.
const SLOT_TRIPS = 3, SLOT_SEC = 2 * 3600;

const sum = (list, of) => list.reduce((s, x) => s + (of(x) || 0), 0);
const hourInIndia = (iso) => new Date(Date.parse(iso) + 5.5 * 3600e3).getUTCHours();
const slotOf = (iso) => { const h = hourInIndia(iso); return SLOTS.find(([, a, b]) => (a < b ? h >= a && h < b : h >= a || h < b))[0]; };

/**
 * `upkeep` is what maintenance has cost per kilometre so far, in paise, or 0 while unknown.
 * Null when nothing was earned with the bike.
 */
export function workProfit({ rides, jobs, income, upkeep = 0 }) {
  const work = rides.filter((r) => r.status !== "open" && r.ride_purpose && r.ride_purpose !== "personal");
  const byId = new Map(work.map((r) => [r.id, r])), got = new Map(), loose = new Map();
  const add = (map, key, n) => map.set(key, (map.get(key) || 0) + n);
  let received = 0, costs = 0;
  const earned = (rideId, date, paise) => {
    received += paise;
    byId.has(rideId) ? add(got, rideId, paise) : add(loose, date, paise);
  };
  for (const j of jobs) {
    const paid = (j.tolls_paise || 0) + (j.parking_paise || 0) + (j.other_cost_paise || 0);
    costs += paid;
    earned(j.ride_id, j.business_date, j.net_receipts_paise || 0);
    if (byId.has(j.ride_id)) add(got, j.ride_id, -paid); else add(loose, j.business_date, -paid);
  }
  for (const i of income) if (byId.has(i.ride_id) || PLATFORMS.test(i.source || "")) earned(i.ride_id, i.business_date, i.amount_paise || 0);
  if (received <= 0) return null;

  // Money of a day that is tied to no trip belongs to that day's work, by the time it took.
  const days = new Map();
  for (const r of work) days.set(r.business_date, [...(days.get(r.business_date) || []), r]);
  let unknownDays = 0, unknownPaise = 0;
  for (const [date, paise] of loose) {
    const trips = days.get(date);
    if (!trips) { unknownDays++; unknownPaise += paise; continue; }
    const all = sum(trips, (r) => r.elapsed_sec || r.distance_m);
    for (const r of trips) add(got, r.id, all ? paise * ((r.elapsed_sec || r.distance_m || 0) / all) : paise / trips.length);
  }
  const kept = (r) => (got.get(r.id) || 0) - (r.est_fuel_cost_paise || 0) - ((r.distance_m || 0) / 1000) * upkeep;
  const km = sum(work, (r) => r.distance_m) / 1000, petrol = sum(work, (r) => r.est_fuel_cost_paise), wear = Math.round(km * upkeep);
  const timed = work.filter((r) => r.elapsed_sec > 0), sec = sum(timed, (r) => r.elapsed_sec), real = received - costs - petrol - wear;
  // Days without a recorded trip have no kilometres and hours to be divided by.
  const slots = SLOTS.map(([slot]) => {
    const in_ = timed.filter((r) => slotOf(r.start_at) === slot), s = sum(in_, (r) => r.elapsed_sec);
    return { slot, trips: in_.length, sec: s, per_hour_paise: in_.length >= SLOT_TRIPS && s >= SLOT_SEC ? Math.round(sum(in_, kept) / (s / 3600)) : null };
  }).filter((x) => x.trips);
  const known = slots.filter((x) => x.per_hour_paise !== null).sort((a, b) => b.per_hour_paise - a.per_hour_paise);
  return {
    received_paise: received, costs_paise: costs, petrol_paise: petrol, wear_paise: wear, real_paise: real,
    distance_m: Math.round(km * 1000), sec, trips: work.length,
    per_km_paise: km >= 1 ? Math.round((real - unknownPaise) / km) : null,
    per_hour_paise: sec >= 1800 ? Math.round(sum(timed, kept) / (sec / 3600)) : null,
    slots, best_slot: known.length > 1 ? known[0].slot : null,
    days_without_trip: unknownDays,
  };
}
