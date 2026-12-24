// The sums behind the money pages, with numbers worked out by hand.
import test from "node:test";
import assert from "node:assert/strict";
import { costOf, estimate, fixedDays, ledger, marksPassed, microsToPaise, priceOn, projection, rateOn, shareOut, storageUsage, sums, unusual } from "../costs.js";

const flat = (metric, free, each, more = {}) => ({ metric, region: "", free_units: free, tiers_json: JSON.stringify([[null, each]]), round_to: 1, effective_from: "2026-01-01", ...more });
const USD80 = [{ currency: "USD", effective_from: "2026-01-01", inr_e4: 800000 }];

test("free units, steps and whole blocks", () => {
  const routes = { free_units: 7000, round_to: 1, tiers_json: "[[5000000,4500000000],[null,1140000000]]" };
  assert.equal(costOf(7000, routes), 0);
  assert.equal(costOf(8000, routes), 4_500_000); // 1,000 at $4.50
  assert.equal(costOf(5_001_000, routes), 22_468_500_000 + 1_140_000); // 4,993,000 at $4.50 and 1,000 at $1.14 a thousand
  const blocks = { free_units: 1e6, round_to: 1e6, tiers_json: "[[null,150000]]" };
  assert.equal(costOf(1_000_001, blocks), 150_000, "a started million is a whole one");
  assert.equal(costOf(26e9, { free_units: 25e9, round_to: 1, tiers_json: "[[null,1000]]" }), 1_000_000, "a billion rows are one dollar");
});

test("free units count from the first of each month, day after day", () => {
  const e = estimate([
    { day: "2026-11-29", metric: "google.geocode", units: 900 }, { day: "2026-11-30", metric: "google.geocode", units: 200 },
    { day: "2026-12-01", metric: "google.geocode", units: 900 }, { day: "2026-12-02", metric: "google.geocode", units: 300 },
  ], [flat("google.geocode", 1000, 5e9)], "IN");
  assert.deepEqual(Object.fromEntries(Object.entries(e.days).map(([d, m]) => [d, m["google.geocode"]])), { "2026-11-29": 0, "2026-11-30": 500_000, "2026-12-01": 0, "2026-12-02": 1_000_000 });
});

test("a new price holds from its day on and leaves the days before alone", () => {
  const prices = [flat("claude.in:x", 0, 4e6), flat("claude.in:x", 0, 2e6, { effective_from: "2026-12-10" })];
  assert.equal(priceOn(prices, "claude.in:x", "2026-12-09", "").tiers_json, "[[null,4000000]]");
  const e = estimate([{ day: "2026-12-09", metric: "claude.in:x", units: 1e6 }, { day: "2026-12-10", metric: "claude.in:x", units: 1e6 }], prices, "");
  assert.equal(e.days["2026-12-09"]["claude.in:x"], 4e6);
  assert.equal(e.days["2026-12-10"]["claude.in:x"], 2e6);
  assert.deepEqual(estimate([{ day: "2026-12-09", metric: "claude.in:new", units: 5 }], prices, "").unpriced, ["claude.in:new"], "said, not guessed");
});

test("the price list of the country is used", () => {
  const prices = [flat("google.routes", 0, 4.5e9, { region: "IN" }), flat("google.routes", 0, 15e9, { region: "GLOBAL" })];
  for (const [region, micros] of [["IN", 4_500_000], ["GLOBAL", 15_000_000]]) assert.equal(estimate([{ day: "2026-12-01", metric: "google.routes", units: 1000 }], prices, region).totals["google.routes"].micros, micros);
});

test("dollars become rupees at the rate of that day, in whole paise", () => {
  const rates = [{ currency: "USD", effective_from: "2026-12-01", inr_e4: 850000 }, { currency: "USD", effective_from: "2026-12-10", inr_e4: 861234 }];
  assert.equal(rateOn(rates, "USD", "2026-12-05"), 850000);
  assert.equal(rateOn(rates, "USD", "2026-11-05"), 850000, "before the first one, the first one");
  assert.equal(rateOn([], "USD", "2026-12-05"), null);
  assert.equal(microsToPaise(1_000_000, 861234), 8612);
  assert.equal(microsToPaise(123_456_789, 850000), 1049383); // $123.456789 x 85 = 10,493.827 rupees
});

test("parts add up to the whole", () => {
  for (const [n, w] of [[100, [1, 1, 1]], [7, [3, 3, 3, 3]], [-50, [2, 1]], [0, [1, 2]]]) assert.equal(shareOut(n, w).reduce((a, b) => a + b, 0), n);
  const year = fixedDays({ amount_minor: 99900, every: "year", starts_on: "2026-01-01", ends_on: null }, "2026-01-01", "2026-12-31");
  assert.equal(Object.values(year).reduce((a, b) => a + b, 0), 99900);
  const month = fixedDays({ amount_minor: 500, every: "month", starts_on: "2026-12-01", ends_on: "2026-12-10" }, "2026-12-01", "2026-12-31");
  assert.equal(Object.keys(month).length, 10, "nothing after it ended");
});

const book = (more) => ledger({
  usage: [{ day: "2026-12-01", metric: "claude.out:x", units: 1e6 }, { day: "2026-12-02", metric: "claude.out:x", units: 1e6 }],
  prices: [flat("claude.out:x", 0, 10e6)], region: "IN", rates: USD80, from: "2026-12-01", to: "2026-12-04", ...more,
});

test("a bill takes the place of the estimate on its days, and is not added to it", () => {
  const none = sums(book({}).days);
  assert.deepEqual([none.estimate, none.confirmed, none.pending, none.best], [160000, 0, 160000, 160000]); // $20 at 80
  const b = { service: "claude", kind: "invoice", amount_minor: 900, tax_minor: 0, currency: "USD", period_from: "2026-12-01", period_to: "2026-12-01", share_bps: 10000, status: "confirmed" };
  const one = sums(book({ bills: [b] }).days);
  assert.deepEqual([one.estimate, one.confirmed, one.pending, one.best], [160000, 72000, 80000, 152000]);
  assert.equal(sums(book({ bills: [{ ...b, status: "pending" }] }).days).confirmed, 0, "a bill that is not final changes nothing");
});

test("credits, refunds and corrections are taken off or added", () => {
  const b = { service: "claude", amount_minor: 100, tax_minor: 0, currency: "USD", period_from: "2026-12-01", period_to: "2026-12-02", share_bps: 10000, status: "confirmed" };
  assert.equal(sums(book({ bills: [{ ...b, kind: "credit" }] }).days).best, 160000 - 8000);
  assert.equal(sums(book({ bills: [{ ...b, kind: "correction", amount_minor: -100 }] }).days).best, 160000 - 8000);
  assert.equal(sums(book({ bills: [{ ...b, kind: "correction" }] }).days).best, 160000 + 8000);
});

test("of a shared bill only My Bike's part counts, and the rest is shown by itself", () => {
  const l = book({ bills: [{ service: "cloudflare", kind: "invoice", amount_minor: 1000, tax_minor: 180, currency: "USD", period_from: "2026-12-01", period_to: "2026-12-04", share_bps: 2500, status: "confirmed" }] });
  assert.equal(sums(l.days).services.cloudflare.confirmed, 23600); // a quarter of $11.80 at 80
  assert.deepEqual(l.unallocated, { cloudflare: 70800 });
});

test("tax and discount", () => {
  assert.equal(sums(book({ rules: { claude: { tax_bps: 1800, discount_bps: 0 } } }).days).best, 188800);
  assert.equal(sums(book({ rules: { claude: { tax_bps: 0, discount_bps: 1000 } } }).days).best, 144000);
});

test("without an exchange rate nothing is made up", () => {
  const l = book({ rates: [] });
  assert.deepEqual(l.needs_rate, ["USD"]);
  assert.equal(sums(l.days).best, 0);
});

test("storage is what is kept times how long", () => {
  const u = storageUsage([{ day: "2026-12-01", db_bytes: 2_000_000, media_bytes: 5_500_000, d1_bytes: 1 }, { day: "2026-12-03", db_bytes: 3_000_000, media_bytes: 0, d1_bytes: 1 }], "2026-12-01", "2026-12-04");
  assert.equal(u.filter((x) => x.metric === "cf.do.storage").reduce((a, x) => a + x.units, 0), 2 + 2 + 3 + 3);
  assert.equal(u.filter((x) => x.metric === "cf.r2.storage").reduce((a, x) => a + x.units, 0), 6 + 6);
  // 100 GB for 30 days with 10 GB free at $0.015: $1.35.
  assert.equal(costOf(100_000 * 30, { free_units: 300_000, round_to: 1, tiers_json: "[[null,500000]]" }), 1_350_000);
});

test("what is coming, marks of a budget, and days out of the ordinary", () => {
  const days = Object.fromEntries(["01", "02", "03", "04"].map((d) => [`2026-12-${d}`, { x: { estimate: 100, confirmed: 0, billed: false } }]));
  assert.equal(projection(days, "2026-12-04"), 3100);
  assert.equal(projection(days, "2026-12-02"), null, "too early to say");
  assert.deepEqual(marksPassed(7600, 10000, [50, 75, 90, 100]), [50, 75]);
  assert.deepEqual(marksPassed(5, 0, [50]), []);
  const usual = Object.fromEntries(Array.from({ length: 10 }, (_, i) => [`2026-12-${String(i + 1).padStart(2, "0")}`, 1000]));
  assert.equal(unusual({ ...usual, "2026-12-11": 9000 }, "2026-12-11", 3, 5000), true);
  assert.equal(unusual({ ...usual, "2026-12-11": 2000 }, "2026-12-11", 3, 5000), false);
});
