import test from "node:test";
import assert from "node:assert/strict";
import { workProfit } from "../profit.js";

const ride = (id, start, o = {}) => ({ id, status: "closed", ride_purpose: "rapido", business_date: start.slice(0, 10), start_at: start, distance_m: 10000, elapsed_sec: 3600, est_fuel_cost_paise: 2000, ...o });

test("nothing earned with the bike is no profit report", () => {
  assert.equal(workProfit({ rides: [ride("a", "2026-12-01T03:00:00Z")], jobs: [], income: [] }), null);
  assert.equal(workProfit({ rides: [], jobs: [], income: [{ source: "Sold old tyre", amount_paise: 50000, business_date: "2026-12-01" }] }), null);
});

test("petrol, costs and wear come off, personal trips do not count", () => {
  const w = workProfit({
    rides: [ride("a", "2026-12-01T03:00:00Z"), ride("p", "2026-12-01T09:00:00Z", { ride_purpose: "personal", est_fuel_cost_paise: 9999 }), ride("o", "2026-12-02T03:00:00Z", { status: "open" })],
    jobs: [{ ride_id: "a", business_date: "2026-12-01", net_receipts_paise: 20000, tolls_paise: 1000, parking_paise: 500 }],
    income: [{ source: "Rapido", amount_paise: 10000, business_date: "2026-12-01" }, { source: "Birthday", amount_paise: 77700, business_date: "2026-12-01" }],
    upkeep: 50,
  });
  assert.deepEqual([w.received_paise, w.costs_paise, w.petrol_paise, w.wear_paise, w.real_paise], [30000, 1500, 2000, 500, 26000]);
  assert.deepEqual([w.per_km_paise, w.per_hour_paise, w.trips, w.days_without_trip], [2600, 26000, 1, 0]);
});

test("a day without a recorded trip is said, and does not make the hours look better", () => {
  const w = workProfit({ rides: [ride("a", "2026-12-01T03:00:00Z")], jobs: [], income: [{ source: "Rapido", amount_paise: 12000, business_date: "2026-12-01" }, { source: "rapido", amount_paise: 90000, business_date: "2026-12-05" }] });
  assert.equal(w.real_paise, 100000);
  assert.deepEqual([w.per_km_paise, w.per_hour_paise, w.days_without_trip], [1000, 10000, 1]);
});

test("the best time of day needs enough trips at two times at least", () => {
  // 03:00 in UTC is 8:30 in India, 13:00 is 18:30 and 18:00 is 23:30.
  const day = (n, t, id) => ride(`${id}${n}`, `2026-12-0${n}T${t}:00Z`), income = [];
  const pay = (r, paise) => { income.push({ ride_id: r.id, source: "x", amount_paise: paise, business_date: r.business_date }); return r; };
  const rides = [1, 2, 3].flatMap((n) => [pay(day(n, "03:00", "m"), 12000), pay(day(n, "13:00", "e"), 22000)]);
  let w = workProfit({ rides, jobs: [], income });
  assert.equal(w.best_slot, "evening");
  assert.deepEqual(w.slots.map((s) => [s.slot, s.trips, s.per_hour_paise]), [["morning", 3, 10000], ["evening", 3, 20000]]);
  rides.push(pay(day(4, "18:00", "n"), 90000));
  w = workProfit({ rides, jobs: [], income });
  assert.equal(w.best_slot, "evening", "one lucky night is not a rule");
  assert.equal(w.slots.find((s) => s.slot === "night").per_hour_paise, null);
  assert.equal(workProfit({ rides: rides.slice(0, 1), jobs: [], income }).best_slot, null);
});
