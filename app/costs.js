// What running My Bike costs. Only sums, no database: everything here is given its numbers.
//
// Two things are kept apart. An estimate is what was counted times the list price that held on
// that day. A confirmed amount is what a provider's own bill says. For a day of a service that
// a bill covers, the bill counts and the estimate does not, so nothing is counted twice.
//
// Money is whole numbers throughout: millionths of a dollar for estimates, paise and cents for
// bills. Large products go through BigInt.

/** Everything that is counted and can cost something: metric -> [service, name, unit]. */
export const METRICS = {
  "cf.worker.requests": ["cloudflare", "Workers requests", "requests"],
  "cf.worker.cpu_ms": ["cloudflare", "Workers CPU time", "ms"],
  "cf.do.requests": ["cloudflare", "Durable Object requests", "requests"],
  "cf.do.gbs": ["cloudflare", "Durable Object duration", "GB-s"],
  "cf.sql.read": ["cloudflare", "Durable Object rows read", "rows"],
  "cf.sql.written": ["cloudflare", "Durable Object rows written", "rows"],
  "cf.do.storage": ["cloudflare", "Durable Object storage", "MB-days"],
  "cf.d1.read": ["cloudflare", "D1 rows read", "rows"],
  "cf.d1.written": ["cloudflare", "D1 rows written", "rows"],
  "cf.d1.storage": ["cloudflare", "D1 storage", "MB-days"],
  "cf.r2.storage": ["cloudflare", "R2 storage", "MB-days"],
  "cf.r2.a": ["cloudflare", "R2 writes (Class A)", "operations"],
  "cf.r2.b": ["cloudflare", "R2 reads (Class B)", "operations"],
  "cf.email": ["email", "Emails sent", "emails"],
  "google.routes": ["google", "Routes API, two-wheeler", "requests"],
  "google.places_text": ["google", "Places text search", "requests"],
  "google.places_near": ["google", "Places nearby search", "requests"],
  "google.places_more": ["google", "Places nearby search with opening hours", "requests"],
  "google.places_type": ["google", "Places suggested while typing", "requests"],
  "google.places_pick": ["google", "Place picked from the suggestions", "requests"],
  "google.geocode": ["google", "Geocoding", "requests"],
  "google.navigation": ["google", "Navigation SDK", "destinations"],
  "claude.in": ["claude", "Claude input", "tokens"],
  "claude.out": ["claude", "Claude output", "tokens"],
  "claude.cache_write": ["claude", "Claude cache written", "tokens"],
  "claude.cache_read": ["claude", "Claude cache read", "tokens"],
};
/** Counted to see what is used; they have no price of their own. */
export const ACTIVITY = {
  "ai.sufi": "Sufi questions", "ai.ocr": "Bills and papers read", "ai.voice": "Voice entries", "ai.analysis": "AI analyses",
  "google.map_loads": "Maps opened (free)", "resend.email": "Emails sent by Resend",
};
export const SERVICES = {
  cloudflare: "Cloudflare", google: "Google Maps Platform", claude: "Claude AI", email: "Email and codes",
  payments: "Payment gateway", domain: "Domain", other: "Other",
};
/** "claude.in:claude-opus-5-6" is a kind of "claude.in". */
export const baseOf = (metric) => metric.split(":")[0];
export const serviceOf = (metric) => METRICS[baseOf(metric)]?.[0] ?? null;

const DAY_MS = 864e5;
export const addDays = (day, n) => new Date(Date.parse(day) + n * DAY_MS).toISOString().slice(0, 10);
export const daysOf = (from, to) => {
  const out = [];
  for (let d = from; d <= to; d = addDays(d, 1)) out.push(d);
  return out;
};
const daysIn = (day) => new Date(Date.UTC(Number(day.slice(0, 4)), Number(day.slice(5, 7)), 0)).getUTCDate();

/** The price of [metric] on [day]: the newest one that has started. */
export function priceOn(prices, metric, day, region) {
  let best = null;
  for (const p of prices) {
    if (p.metric !== metric || p.effective_from > day || (p.region && p.region !== region)) continue;
    // Entered later on the same day wins.
    if (!best || p.effective_from >= best.effective_from) best = p;
  }
  return best;
}

/** Millionths of a dollar for [units] used since the month began. */
export function costOf(units, price) {
  const free = Number(price.free_units), round = Number(price.round_to) || 1;
  let to = Number(units);
  if (to <= free) return 0;
  // Some providers bill only whole blocks above the free units.
  to = free + Math.ceil((to - free) / round) * round;
  let from = free, sum = 0n;
  for (const [until, each] of price.tiers ?? JSON.parse(price.tiers_json)) {
    const end = until === null ? to : Math.min(to, until);
    if (end > from) sum += BigInt(end - from) * BigInt(each);
    from = Math.max(from, end);
    if (from >= to) break;
  }
  return Number((sum + 500000n) / 1000000n);
}

/**
 * What each day added to the month's bill. [usage] are {day, metric, units}; free units and
 * steps belong to a month, so usage has to be complete from the first of the month on.
 * Returns {days: {day: {metric: micros}}, totals: {metric: {units, micros}}, unpriced: [metric]}.
 */
export function estimate(usage, prices, region) {
  const days = {}, totals = {}, unpriced = new Set();
  const byMetric = new Map();
  for (const u of usage) {
    if (!serviceOf(u.metric)) continue;
    if (!byMetric.has(u.metric)) byMetric.set(u.metric, new Map());
    const m = byMetric.get(u.metric);
    m.set(u.day, (m.get(u.day) || 0) + Number(u.units));
  }
  for (const [metric, of] of byMetric) {
    let month = "", sum = 0;
    for (const day of [...of.keys()].sort()) {
      if (day.slice(0, 7) !== month) [month, sum] = [day.slice(0, 7), 0];
      const before = sum;
      sum += of.get(day);
      const price = priceOn(prices, metric, day, region);
      if (!price) unpriced.add(metric);
      const micros = price ? costOf(sum, price) - costOf(before, price) : 0;
      (days[day] ||= {})[metric] = micros;
      const t = (totals[metric] ||= { units: 0, micros: 0 });
      t.units += of.get(day);
      t.micros += micros;
    }
  }
  return { days, totals, unpriced: [...unpriced] };
}

/** Whole parts of [amount] for [weights], which add up to exactly [amount]. */
export function shareOut(amount, weights) {
  const all = weights.reduce((a, b) => a + b, 0);
  if (!all) return weights.map(() => 0);
  let given = 0, sum = 0;
  return weights.map((w) => {
    sum += w;
    const until = Math.round((amount * sum) / all);
    const mine = until - given;
    given = until;
    return mine;
  });
}

/** What each month's storage was, in megabytes times days. A day nobody looked at is like the one before. */
export function storageUsage(daily, from, to) {
  const out = [];
  let now = null;
  const known = new Map(daily.map((d) => [d.day, d]));
  for (const d of [...known.keys()].sort()) if (d < from) now = known.get(d);
  for (const day of daysOf(from, to)) {
    now = known.get(day) ?? now;
    if (!now) continue;
    const mb = (b) => Math.ceil(Number(b) / 1e6);
    out.push({ day, metric: "cf.do.storage", units: mb(now.db_bytes) }, { day, metric: "cf.r2.storage", units: mb(now.media_bytes) }, { day, metric: "cf.d1.storage", units: mb(now.d1_bytes) });
  }
  return out;
}

// ---------- Currencies ----------
/** Rupees for one of [currency] on [day], times 10,000; null when nobody entered a rate. */
export function rateOn(rates, currency, day) {
  if (currency === "INR") return 10000;
  let best = null;
  for (const r of rates) if (r.currency === currency && r.effective_from <= day && (!best || r.effective_from > best.effective_from)) best = r;
  // Before the first rate, the first one is the nearest there is.
  best ??= rates.filter((r) => r.currency === currency).sort((a, b) => a.effective_from.localeCompare(b.effective_from))[0];
  return best ? Number(best.inr_e4) : null;
}
const div = (a, b) => { const n = a < 0n ? -a : a; const q = (n + b / 2n) / b; return Number(a < 0n ? -q : q); };
/** Millionths of a dollar as paise. */
export const microsToPaise = (micros, e4) => div(BigInt(Math.round(micros)) * BigInt(e4), 100000000n);
/** Cents or paise as paise. */
export const minorToPaise = (minor, e4) => div(BigInt(minor) * BigInt(e4), 10000n);
export const partOf = (amount, bps) => div(BigInt(amount) * BigInt(bps), 10000n);

/** [amount] spread over the days from [a] to [b], as {day: amount} for those between [from] and [to]. */
function spread(amount, a, b, from, to) {
  const all = daysOf(a, b), parts = shareOut(amount, all.map(() => 1)), out = {};
  all.forEach((d, i) => { if (d >= from && d <= to) out[d] = parts[i]; });
  return out;
}

/** What a monthly or yearly charge comes to on each day between [from] and [to], in its own currency. */
export function fixedDays(cost, from, to) {
  const out = {};
  for (const day of daysOf(from, to)) {
    if (day < cost.starts_on || (cost.ends_on && day > cost.ends_on)) continue;
    const [start, end] = cost.every === "year" ? [`${day.slice(0, 4)}-01-01`, `${day.slice(0, 4)}-12-31`] : [`${day.slice(0, 7)}-01`, `${day.slice(0, 7)}-${String(daysIn(day)).padStart(2, "0")}`];
    const n = Math.round((Date.parse(end) - Date.parse(start)) / DAY_MS) + 1, i = Math.round((Date.parse(day) - Date.parse(start)) / DAY_MS);
    const until = (k) => Math.round((cost.amount_minor * k) / n);
    out[day] = until(i + 1) - until(i);
  }
  return out;
}

/**
 * Everything together, day by day and service by service, in paise.
 *
 * [rules] are {service: {tax_bps, discount_bps}} for estimates. A bill with status "confirmed"
 * and kind "invoice" replaces the estimate of its service on the days it covers. Credits,
 * refunds and corrections are added to what is there. Rows without a known exchange rate are
 * left out and named in needs_rate.
 */
export function ledger({ usage, prices, region, rules = {}, fixed = [], bills = [], rates = [], from, to }) {
  const est = estimate(usage, prices, region);
  const needs = new Set(), out = {}, unallocated = {};
  const cell = (day, service) => ((out[day] ||= {})[service] ||= { estimate: 0, confirmed: 0, billed: false, metrics: {} });
  for (const day of daysOf(from, to)) out[day] = {};
  for (const [day, metrics] of Object.entries(est.days)) {
    if (day < from || day > to) continue;
    const of = {};
    for (const [metric, micros] of Object.entries(metrics)) (of[serviceOf(metric)] ||= {})[metric] = micros;
    for (const [service, each] of Object.entries(of)) {
      const e4 = rateOn(rates, "USD", day);
      if (e4 === null) {
        if (Object.values(each).some((x) => x)) needs.add("USD");
        cell(day, service);
        continue;
      }
      const rule = rules[service] || {};
      const factor = (10000 - (rule.discount_bps || 0)) * (10000 + (rule.tax_bps || 0));
      const c = cell(day, service);
      const paise = microsToPaise(Object.values(each).reduce((a, b) => a + b, 0) * (factor / 1e8), e4);
      c.estimate += paise;
      const names = Object.keys(each);
      shareOut(paise, names.map((n) => each[n])).forEach((v, i) => { c.metrics[names[i]] = (c.metrics[names[i]] || 0) + v; });
    }
  }
  for (const f of fixed) {
    for (const [day, minor] of Object.entries(fixedDays(f, from, to))) {
      const e4 = rateOn(rates, f.currency, day);
      if (e4 === null) { needs.add(f.currency); continue; }
      cell(day, f.service).estimate += partOf(minorToPaise(minor, e4), f.share_bps);
    }
  }
  for (const b of bills) {
    if (b.status !== "confirmed") continue;
    const e4 = rateOn(rates, b.currency, b.period_to);
    if (e4 === null) { needs.add(b.currency); continue; }
    const sign = b.kind === "credit" || b.kind === "refund" ? -1 : 1;
    const whole = sign * minorToPaise(Math.abs(b.amount_minor) + Math.abs(b.tax_minor || 0), e4) * (b.kind === "correction" && b.amount_minor < 0 ? -1 : 1);
    const mine = partOf(whole, b.share_bps);
    for (const [day, paise] of Object.entries(spread(mine, b.period_from, b.period_to, from, to))) {
      const c = cell(day, b.service);
      c.confirmed += paise;
      if (b.kind === "invoice") c.billed = true;
    }
    if (whole !== mine) for (const paise of Object.values(spread(whole - mine, b.period_from, b.period_to, from, to))) unallocated[b.service] = (unallocated[b.service] || 0) + paise;
  }
  return { days: out, totals: est.totals, unpriced: est.unpriced, needs_rate: [...needs], unallocated };
}

/** Sums over the days of a ledger. `best` is the bill where there is one and the estimate elsewhere. */
export function sums(days, from = "", to = "9999") {
  const t = { estimate: 0, confirmed: 0, pending: 0, best: 0, services: {} };
  for (const [day, services] of Object.entries(days)) {
    if (day < from || day > to) continue;
    for (const [service, c] of Object.entries(services)) {
      const s = (t.services[service] ||= { estimate: 0, confirmed: 0, pending: 0, best: 0 });
      // A credit without a bill lowers the estimate; it does not replace it.
      const pending = c.billed ? 0 : c.estimate;
      for (const x of [t, s]) {
        x.estimate += c.estimate;
        x.confirmed += c.confirmed;
        x.pending += pending;
        x.best += c.confirmed + pending;
      }
    }
  }
  return t;
}

/** What the month will come to if the rest of it is like the days so far. */
export function projection(days, today) {
  const month = today.slice(0, 7), first = `${month}-01`;
  const soFar = sums(days, first, today).best, n = Number(today.slice(8)), all = daysIn(today);
  // Too early to say anything from a day or two.
  return n < 3 ? null : Math.round((soFar * all) / n);
}

/** Of the free part that Google gives every month this much is used; the rest is for what is counted late. */
export const FREE_PART = 0.9;

/** What Google gives free this month and how much of it is used: {metric, name, units, free}. Showing a map is always free. */
export function freeOf(used, prices, day, region) {
  const sum = {};
  for (const u of used) if (u.day.slice(0, 7) === day.slice(0, 7)) sum[u.metric] = (sum[u.metric] || 0) + Number(u.units);
  return Object.keys(METRICS).filter((m) => m.startsWith("google.")).map((metric) => {
    const p = priceOn(prices, metric, day, region);
    return p && { metric, name: METRICS[metric][1], units: sum[metric] || 0, free: Number(p.free_units) };
  }).filter(Boolean);
}

/** Which marks of a budget have been passed. */
export const marksPassed = (spent, budget, marks) => (budget > 0 ? marks.filter((m) => spent * 100 >= budget * m) : []);

/** Whether today is far above what the two weeks before were like. */
export function unusual(byDay, today, factor, least) {
  const before = daysOf(addDays(today, -14), addDays(today, -1)).map((d) => byDay[d]).filter((x) => x !== undefined);
  if (before.length < 5) return false;
  const usual = before.reduce((a, b) => a + b, 0) / before.length;
  return byDay[today] >= least && byDay[today] > usual * factor;
}
