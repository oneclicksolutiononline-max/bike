// What changed, for whom and in which month; and which answers that touches.
//
// A scope is "bike|module|month". "-" stands for the whole account and an empty month for
// records without one. SQLite triggers number the scope of every changed record in the same
// statement as the change itself, so no write can be saved without its number or the other
// way round. An answer names the scopes it was made from; "*" there means any.

const bike = "COALESCE(X.bike_id, '-')";
const month = "substr(X.business_date, 1, 7)";
/** table: [module, bike, month, condition] */
const TRACKED = {
  bikes: ["bikes", "X.id", "''"],
  readings: ["readings", bike, month],
  rides: ["rides", bike, month],
  fuel_logs: ["fuel", bike, month],
  ride_jobs: ["jobs", bike, month],
  ride_expenses: ["expenses", bike, month],
  income_entries: ["income", bike, month],
  maintenance_bills: ["bills", bike, month],
  maintenance_items: ["bills", bike, month],
  documents: ["documents", bike, "''"],
  service_schedules: ["services", bike, "''"],
  route_traces: ["traces", bike, "''"],
  vendors: ["vendors", "'-'", "''"],
  items: ["items", "'-'", "''"],
  saved_places: ["places", "'-'", "''"],
  journeys: ["journeys", "'-'", month],
  integrations: ["integrations", "'-'", "''"],
  sync_conflicts: ["conflicts", "'-'", "''"],
  audit_logs: ["audit", "'-'", "''", "X.entity_type = 'ride'"],
  app_config: ["config", "'-'", "''", "X.key LIKE 'ai_%'"],
};
/**
 * How far the bike has come and since when, apart from everything else about a trip: a petrol
 * price from the past changes what old trips cost, and that says nothing about a service.
 */
const MOVED = "bike_id, business_date, start_at, end_at, status, distance_m, gps_distance_m, distance_source, start_odo_m, end_odo_m";
export const MODULE_OF = Object.fromEntries(Object.entries(TRACKED).map(([t, [m]]) => [t, m]));

const mark = (row, [module, b, m]) => `INSERT INTO revisions (bike_id, module, period, rev)
  VALUES (${b.replaceAll("X.", `${row}.`)}, '${module}', COALESCE(${m.replaceAll("X.", `${row}.`)}, ''),
    (SELECT CAST(value AS INTEGER) + 1 FROM app_config WHERE key = 'rev'))
  ON CONFLICT (bike_id, module, period) DO UPDATE SET rev = excluded.rev WHERE rev <> excluded.rev;`;

export const SYNC_SCHEMA = [
  `CREATE TABLE IF NOT EXISTS revisions (bike_id TEXT NOT NULL, module TEXT NOT NULL, period TEXT NOT NULL, rev INTEGER NOT NULL,
    PRIMARY KEY (bike_id, module, period)) WITHOUT ROWID`,
  "INSERT OR IGNORE INTO app_config (key, value, updated_at) VALUES ('rev', '0', '')",
  ...Object.entries(TRACKED).flatMap(([table, def]) => {
    const when = (row) => (def[3] ? ` WHEN ${def[3].replaceAll("X.", `${row}.`)}` : "");
    const trigger = (name, on, rows) => `CREATE TRIGGER IF NOT EXISTS sync_${table}_${name} AFTER ${on} ON ${table}${when(rows[0])}
      BEGIN ${rows.map((r) => mark(r, def)).join(" ")} END`;
    return [
      trigger("added", "INSERT", ["NEW"]),
      // Both, because a record can move to another month or bike.
      trigger("changed", "UPDATE", ["NEW", "OLD"]),
      trigger("removed", "DELETE", ["OLD"]),
    ];
  }),
  ...[["added", "INSERT", ["NEW"]], ["changed", `UPDATE OF ${MOVED}`, ["NEW", "OLD"]], ["removed", "DELETE", ["OLD"]]].map(([name, on, rows]) =>
    `CREATE TRIGGER IF NOT EXISTS sync_rides_moved_${name} AFTER ${on} ON rides BEGIN ${rows.map((r) => mark(r, ["moves", bike, month])).join(" ")} END`),
  // A lent vehicle: when it is taken, given back or loses its signal. Not every position.
  ...[["added", "INSERT", ["NEW"]], ["changed", "UPDATE OF status, signal, rider_name, expires_at", ["NEW"]], ["removed", "DELETE", ["OLD"]]].map(([name, on, rows]) =>
    `CREATE TRIGGER IF NOT EXISTS sync_shares_${name} AFTER ${on} ON shares BEGIN ${rows.map((r) => mark(r, ["shares", bike, "''"])).join(" ")} END`),
  // The newest reading and the newest trips of a bike are asked for on every change.
  "CREATE INDEX IF NOT EXISTS idx_readings_bike_odo ON readings (bike_id, odo_m, reading_at)",
  "CREATE INDEX IF NOT EXISTS idx_rides_bike_start ON rides (bike_id, start_at)",
];

/** Every number up to now, for quick answers to "did any of these change?". */
export class Revisions {
  #modules = new Map();
  load(rows) {
    for (const r of rows) {
      if (!this.#modules.has(r.module)) this.#modules.set(r.module, new Map());
      this.#modules.get(r.module).set(`${r.bike_id}|${r.period}`, r.rev);
    }
  }
  /** Number of the last change in any of [deps]. */
  newest(deps) {
    let max = 0;
    for (const dep of deps) {
      const [b, module, p] = dep.split("|");
      const of = this.#modules.get(module);
      if (!of) continue;
      if (b !== "*" && p !== "*") {
        max = Math.max(max, of.get(`${b}|${p}`) || 0);
        continue;
      }
      for (const [key, rev] of of) {
        if (rev <= max) continue;
        const [kb, kp] = key.split("|");
        if ((b === "*" || b === kb) && (p === "*" || p === kp)) max = rev;
      }
    }
    return max;
  }
  since(rev) {
    const out = [];
    for (const [module, of] of this.#modules) {
      for (const [key, n] of of) if (n > rev) out.push(key.replace("|", `|${module}|`));
    }
    return out;
  }
}

/** Keeps the most recently used values within a number of entries and of characters. */
export class Lru {
  #map = new Map();
  chars = 0;
  constructor(maxEntries, maxChars) {
    this.maxEntries = maxEntries;
    this.maxChars = maxChars;
  }
  get size() {
    return this.#map.size;
  }
  get(key) {
    const hit = this.#map.get(key);
    if (!hit) return undefined;
    this.#map.delete(key);
    this.#map.set(key, hit);
    return hit.value;
  }
  set(key, value, size) {
    this.chars += size - (this.#map.get(key)?.size || 0);
    this.#map.delete(key);
    this.#map.set(key, { value, size });
    while (this.#map.size > 1 && (this.#map.size > this.maxEntries || this.chars > this.maxChars)) {
      const [oldest, entry] = this.#map.entries().next().value;
      this.#map.delete(oldest);
      this.chars -= entry.size;
    }
  }
}

/** Months of a period, or any month when it is very long. */
export function monthsBetween(from, to) {
  if (![from, to].every((d) => /^\d{4}-\d{2}/.test(d))) return ["*"];
  const out = [];
  let [y, m] = from.split("-").map(Number);
  while (out.length < 25) {
    const p = `${y}-${String(m).padStart(2, "0")}`;
    if (p > to.slice(0, 7)) return out;
    out.push(p);
    if (++m > 12) [y, m] = [y + 1, 1];
  }
  return ["*"];
}

const ANY = "*";
const isMonth = (m) => /^\d{4}-\d{2}$/.test(m || "");
const over = (b, modules, periods = [ANY]) => modules.flatMap((m) => periods.map((p) => `${b}|${m}|${p}`));
/** Dependency on the date itself: expiry, "today" and "this month". */
export const DAY = "@day";

/** Records shown as reminders, for every bike. */
export const ALERT_DEPS = [...over(ANY, ["bikes", "readings", "moves", "documents", "services"]), DAY];

const ANSWERS = [
  [/^\/api\/dashboard$/, (b) => [
    ...ALERT_DEPS, ...over(b, ["rides", "fuel", "bills", "expenses", "jobs", "income", "shares"]), ...over("-", ["conflicts", "config", "integrations", "journeys", "reports"]),
  ]],
  [/^\/api\/alerts$/, () => ALERT_DEPS],
  // With pages it holds trips only; earlier app versions read everything of a month.
  [/^\/api\/history$/, (b, q) => over(b, q.has("page") ? ["rides"] : ["rides", "fuel", "bills", "expenses"], [isMonth(q.get("month")) ? q.get("month") : ANY])],
  [/^\/api\/trips\/months$/, (b) => over(b, ["rides"])],
  [/^\/api\/transactions$/, (b, q) => [
    ...over(b, ["fuel", "bills", "expenses", "jobs", "income"], [isMonth(q.get("month")) ? q.get("month") : ANY]), ...over(b, ["documents"]),
  ]],
  [/^\/api\/reports$/, (b, q, today) => {
    const [from, to] = reportDates(q, today);
    return [...over(b, ["rides", "bills", "expenses", "jobs", "income"], monthsBetween(from, to)),
      // The wear of the bike comes from all its bills and trips.
      ...over(b, ["bikes", "readings", "fuel", "documents", "services", "bills", "rides"]), DAY];
  }],
  [/^\/api\/documents$/, (b) => [...over(b, ["documents"]), DAY]],
  [/^\/api\/services$/, (b) => [...over(b, ["services", "bikes", "readings", "moves"]), DAY]],
  [/^\/api\/meter$/, (b) => [...over(b, ["bikes", "readings", "rides"]), ...over("-", ["journeys"]), DAY]],
  [/^\/api\/fuel$/, (b) => over(b, ["fuel", "bikes", "readings"])],
  [/^\/api\/maintenance$/, (b) => over(b, ["bills"])],
  [/^\/api\/bikes$/, () => over(ANY, ["bikes", "readings", "moves"])],
  [/^\/api\/income\/sources$/, () => over(ANY, ["income"])],
  [/^\/api\/items$/, () => over("-", ["items"])],
  [/^\/api\/vendors$/, () => over("-", ["vendors"])],
  [/^\/api\/journeys$/, (b, q) => {
    const m = [isMonth(q.get("month")) ? q.get("month") : ANY];
    return [...over("-", ["journeys"], m), ...over(ANY, ["rides"], m), ...over(ANY, ["bikes"]), DAY];
  }],
  [/^\/api\/feedback$/, () => over("-", ["reports"])],
  [/^\/api\/places$/, () => over("-", ["places"])],
  [/^\/api\/integrations$/, () => [...over("-", ["integrations"]), DAY]],
  [/^\/api\/rides\/usual$/, (b) => [...over(b, ["rides"]), ...over("-", ["places"]), DAY]],
  [/^\/api\/rides\/[^/]+$/, () => [...over(ANY, ["rides", "jobs", "expenses", "fuel", "traces"]), ...over("-", ["audit"]), DAY]],
];

/** What the answer to a GET is made from, or null when it must be made each time. */
export function depsOf(url, today) {
  const found = ANSWERS.find(([re]) => re.test(url.pathname));
  if (!found) return null;
  const b = url.searchParams.get("bike_id") || ANY;
  return /[|\s]/.test(b) ? null : found[1](b, url.searchParams, today);
}

const addDays = (ymd, n) => new Date(Date.parse(`${ymd}T00:00:00Z`) + n * 864e5).toISOString().slice(0, 10);

/** First and last day of a report. */
export function reportDates(q, today) {
  const date = q.get("date") || today;
  switch (q.get("period") || "monthly") {
    case "daily": return [date, date];
    case "weekly": return [addDays(date, -6), date];
    case "yearly": {
      const y = q.get("year") || today.slice(0, 4);
      return [`${y}-01-01`, `${y}-12-31`];
    }
    case "range": return [q.get("from") || `${today.slice(0, 7)}-01`, q.get("to") || today];
    default: {
      const m = q.get("month") || today.slice(0, 7);
      const [y, mo] = m.split("-").map(Number);
      return [`${m}-01`, `${m}-${String(new Date(Date.UTC(y, mo, 0)).getUTCDate()).padStart(2, "0")}`];
    }
  }
}

// ---------- Only what differs ----------
const isObject = (v) => v !== null && typeof v === "object" && !Array.isArray(v);
const keyOf = (v) => (isObject(v) ? v.id ?? v.date ?? v.month : undefined);
function keysOf(list) {
  const map = new Map();
  for (const [i, v] of list.entries()) {
    const k = keyOf(v);
    if (typeof k !== "string" || map.has(k)) return null;
    map.set(k, i);
  }
  return map;
}

/**
 * The way from [a] to [b], or undefined when they are equal.
 * {v} a new value; {o, d} changed and dropped fields of an object; {l} a list made of
 * [from, count] runs of the old one, {p: [index, change]} and {v}.
 */
export function difference(a, b) {
  if (a === b) return undefined;
  if (isObject(a) && isObject(b)) {
    const o = {}, d = Object.keys(a).filter((k) => !(k in b));
    for (const k of Object.keys(b)) {
      const change = k in a ? difference(a[k], b[k]) : { v: b[k] };
      if (change) o[k] = change;
    }
    if (!d.length && !Object.keys(o).length) return undefined;
    return d.length ? { o, d } : { o };
  }
  if (Array.isArray(a) && Array.isArray(b)) {
    const old = keysOf(a);
    if (!old || !keysOf(b)) return JSON.stringify(a) === JSON.stringify(b) ? undefined : { v: b };
    const l = [];
    let same = a.length === b.length;
    for (const [i, item] of b.entries()) {
      const at = old.get(keyOf(item));
      const change = at === undefined ? { v: item } : difference(a[at], item);
      if (at !== i || change) same = false;
      const last = l.at(-1);
      if (change) l.push(at === undefined ? change : { p: [at, change] });
      else if (Array.isArray(last) && last[0] + last[1] === at) last[1]++;
      else l.push([at, 1]);
    }
    return same ? undefined : { l };
  }
  return { v: b };
}
