// The Super Admin's side: costs, income, plans, people and what keeps it all running.
//
// worker.js lets only the one Super Admin in here. Everything that changes something is written
// down in admin_audit, and what is delicate needs a fresh proof of who is asking.
import { askKeeper, cannotClose, close, currentPlan, daysFor, eraseAccount, isPaying, reopen } from "./erase.js";
import { releases } from "./get.js";
import { sendMail } from "./mail.js";
import { adminNumber, numberState } from "./number.js";
import { adminReports, waitingReports } from "./reports.js";
import { ACTIVITY, FREE_PART, METRICS, SERVICES, addDays, baseOf, daysOf, freeOf, ledger, marksPassed, partOf, priceOn, projection, rateOn, serviceOf, shareOut, storageUsage, sums, unusual } from "./costs.js";
import {
  COLUMNS, DEFAULTS, FEATURES, PLAN_IDS, TERMS, catalogOf, checkRefunds, columnOf, currentOf, gatewayOf, hasAccess, reconcile, refund, saveSetting, settingsOf, stopAutoPay, tellPerson,
} from "./plans.js";
import { errRes, getIntegrationSecret, jsonRes, logEvent, nowIso, safeJsonParse, todayIst, uid } from "./user_api.js";

/** What of the Cloudflare account belongs to My Bike. Other projects there are never counted. */
const OURS = { script: "bike-api", bucket: "bike-private-media", database: "da652159-971a-481e-982a-6093f35b2ff5", namespace: "95b5560879c44df28a8e42871f5cfa3b" };
const DAY = /^\d{4}-\d{2}-\d{2}$/;
/** A day that exists. */
const isDay = (d) => DAY.test(d) && !Number.isNaN(Date.parse(d)) && new Date(d).toISOString().slice(0, 10) === d;
const all = async (DB, sql, ...args) => (await DB.prepare(sql).bind(...args).all()).results || [];
const int = (v, least = 0, most = 1e12) => { const n = Number(v); return Number.isInteger(n) && n >= least && n <= most ? n : null; };
const words = (v, n) => String(v ?? "").trim().slice(0, n);

export const HUB = "business";
const hub = (env) => env.USERS.get(env.USERS.idFromName(HUB));
export const wakeHub = (env, what = "used") => hub(env).fetch(new Request(`https://bike-api/internal/hub/${what}`, { method: "POST", headers: { "X-Internal-User": HUB } }))
  .catch((e) => logEvent("hub_not_told", { error: String(e?.message || e).slice(0, 120) }));

// ---------- Money going out ----------
async function costsOf(DB, from, to, settings) {
  // Free units and price steps belong to whole months.
  const start = `${from.slice(0, 7)}-01`;
  const [own, theirs, storage, prices, fixed, bills, rates] = await Promise.all([
    all(DB, "SELECT day, metric, units FROM usage_total WHERE day BETWEEN ? AND ?", start, to),
    all(DB, "SELECT day, metric, units FROM provider_usage WHERE day BETWEEN ? AND ?", start, to),
    all(DB, "SELECT * FROM storage_daily WHERE day <= ? AND day >= COALESCE((SELECT MAX(day) FROM storage_daily WHERE day <= ?), '')", to, start),
    all(DB, "SELECT * FROM service_prices ORDER BY effective_from, rowid"),
    all(DB, "SELECT * FROM fixed_costs WHERE starts_on <= ? AND (ends_on IS NULL OR ends_on >= ?)", to, from),
    all(DB, "SELECT * FROM provider_bills WHERE period_from <= ? AND period_to >= ?", to, from),
    all(DB, "SELECT * FROM exchange_rates"),
  ]);
  // Where the provider has measured a day itself, that counts and not our own number.
  const measured = new Set(theirs.map((u) => `${u.day}|${u.metric}`));
  const used = [...own.filter((u) => !measured.has(`${u.day}|${u.metric}`)), ...theirs, ...storageUsage(storage, start, to)];
  const book = ledger({ usage: used, prices, region: settings.billing.region, rules: settings.billing.rules, fixed, bills, rates, from, to });
  return { book, used, prices, rates, bills, storage };
}

// ---------- Money coming in ----------
async function incomeOf(DB, from, to, settings) {
  const day = "substr(datetime(paid_at, '+330 minutes'), 1, 10)";
  const paid = await all(DB, `SELECT ${day} AS day, SUM(amount_paise) AS paise, SUM(fee_paise + COALESCE(fee_tax_paise, 0)) AS fees, SUM(CASE WHEN fee_paise IS NULL THEN amount_paise ELSE 0 END) AS open_paise, COUNT(*) AS n
    FROM payments WHERE mode = 'live' AND status = 'paid' AND (kind = 'charge' OR amount_paise > 100) AND ${day} BETWEEN ? AND ? GROUP BY 1`, from, to);
  const back = await all(DB, `SELECT substr(datetime(r.updated_at, '+330 minutes'), 1, 10) AS day, SUM(r.amount_paise) AS paise FROM refunds r JOIN payments p ON p.id = r.payment_id
    WHERE p.mode = 'live' AND r.status = 'done' AND substr(datetime(r.updated_at, '+330 minutes'), 1, 10) BETWEEN ? AND ? GROUP BY 1`, from, to);
  const { gateway_fee_bps: bps, gateway_tax_bps: tax } = settings.billing;
  const days = {}, t = { revenue: 0, refunds: 0, fees_known: 0, fees_estimate: 0, fees_unknown: 0, payments: 0 };
  const at = (d) => (days[d] ||= { revenue: 0, refunds: 0, fees: 0 });
  for (const p of paid) {
    const open = Number(p.open_paise);
    // What the payment company keeps is only estimated when the admin has said what it charges.
    const guess = bps === null ? 0 : partOf(open, bps) + partOf(partOf(open, bps), tax || 0);
    if (open && bps === null) t.fees_unknown += open;
    Object.assign(at(p.day), { revenue: Number(p.paise), fees: Number(p.fees || 0) + guess });
    t.revenue += Number(p.paise); t.fees_known += Number(p.fees || 0); t.fees_estimate += guess; t.payments += Number(p.n);
  }
  for (const r of back) { at(r.day).refunds = Number(r.paise); t.refunds += Number(r.paise); }
  return { days, ...t, fees: t.fees_known + t.fees_estimate, net: t.revenue - t.refunds - t.fees_known - t.fees_estimate };
}

async function peopleOf(DB, from, to) {
  const now = nowIso(), settings = await settingsOf(DB);
  const [n] = await all(DB, "SELECT COUNT(*) AS total, SUM(CASE WHEN last_seen_day >= ? THEN 1 ELSE 0 END) AS active, SUM(CASE WHEN suspended_at IS NOT NULL THEN 1 ELSE 0 END) AS suspended FROM users WHERE closed_at IS NULL", from);
  const subs = await all(DB, "SELECT user_id, plan_id, status, trial_ends_at, period_start, period_end, provider, mode, created_at FROM subscriptions WHERE status IN ('trial', 'active', 'past_due', 'cancelled')");
  const live = subs.filter((s) => hasAccess(s, now, settings.plans.grace_days));
  const people = (of) => new Set(of.map((s) => s.user_id)).size;
  const joined = await all(DB, "SELECT substr(datetime(created_at, '+330 minutes'), 1, 10) AS day, COUNT(*) AS n FROM users WHERE substr(datetime(created_at, '+330 minutes'), 1, 10) BETWEEN ? AND ? GROUP BY 1", from, to);
  const paying = await all(DB, `SELECT day, COUNT(*) AS n FROM (SELECT s.user_id, MIN(substr(datetime(p.paid_at, '+330 minutes'), 1, 10)) AS day FROM payments p JOIN subscriptions s ON s.id = p.subscription_id
    WHERE p.mode = 'live' AND p.status = 'paid' AND (p.kind = 'charge' OR p.amount_paise > 100) GROUP BY s.user_id) WHERE day BETWEEN ? AND ? GROUP BY 1`, from, to);
  return {
    total: Number(n.total), active: Number(n.active || 0), suspended: Number(n.suspended || 0),
    trial: people(live.filter((s) => s.status === "trial" && s.mode === "live")), paid: people(live.filter((s) => s.status !== "trial" && s.mode === "live" && s.provider !== "manual")), gifts: people(live.filter((s) => s.provider === "manual")),
    joined: Object.fromEntries(joined.map((j) => [j.day, Number(j.n)])), first_paid: Object.fromEntries(paying.map((j) => [j.day, Number(j.n)])),
  };
}

/** Everything the money pages show for the days from [from] to [to]. */
export async function money(env, from, to) {
  const DB = env.DB, today = todayIst(), settings = await settingsOf(DB);
  const [c, income, people, sync, alerts] = [
    await costsOf(DB, from, to, settings), await incomeOf(DB, from, to, settings), await peopleOf(DB, from, to),
    await all(DB, "SELECT * FROM provider_sync"), await all(DB, "SELECT * FROM admin_alerts WHERE seen_at IS NULL ORDER BY created_at DESC LIMIT 20"),
  ];
  const cost = sums(c.book.days, from, to);
  // Today, yesterday and the two months are always there, whatever is being looked at.
  const last = addDays(`${today.slice(0, 7)}-01`, -1), wide = (await costsOf(DB, `${last.slice(0, 7)}-01`, today, settings)).book.days;
  const month = sums(wide, `${today.slice(0, 7)}-01`, today);
  const month_measured = new Set((await all(DB, "SELECT DISTINCT metric FROM provider_usage WHERE day BETWEEN ? AND ?", `${from.slice(0, 7)}-01`, to)).map((r) => r.metric));
  const metrics = Object.entries(c.book.totals).map(([metric, t]) => {
    const [service, name, unit] = METRICS[baseOf(metric)], price = priceOn(c.prices, metric, to, settings.billing.region);
    const inMonth = c.used.filter((u) => u.metric === metric && u.day.slice(0, 7) === to.slice(0, 7)).reduce((a, u) => a + Number(u.units), 0);
    const of = {};
    let paise = 0;
    for (const u of c.used) if (u.metric === metric && u.day >= from && u.day <= to) of[u.day] = (of[u.day] || 0) + Number(u.units);
    for (const [d, s] of Object.entries(c.book.days)) if (d >= from && d <= to) paise += s[service]?.metrics[metric] || 0;
    return {
      metric, service, name: metric.includes(":") ? `${name}, ${metric.split(":")[1]}` : name, unit, units: Object.values(of).reduce((a, b) => a + b, 0), paise, days: of,
      free: price ? Number(price.free_units) : null, free_left: price ? Math.max(0, Number(price.free_units) - inMonth) : null,
      price: price && { tiers: JSON.parse(price.tiers_json), currency: price.currency, since: price.effective_from, source: price.source, checked_on: price.checked_on },
      measured_by: month_measured.has(metric) ? "provider" : "app",
    };
  }).sort((a, b) => b.paise - a.paise || a.name.localeCompare(b.name));
  const activity = {};
  for (const u of c.used) if (ACTIVITY[u.metric] && u.day >= from && u.day <= to) ((activity[u.metric] ||= { name: ACTIVITY[u.metric], units: 0, days: {} }).units += Number(u.units), activity[u.metric].days[u.day] = Number(u.units));
  const profit = (paise) => income.net - paise;
  return {
    ok: true, from, to, today, currency: "INR", services: SERVICES,
    cost: { ...cost, needs_rate: c.book.needs_rate, unpriced: c.book.unpriced, unallocated: c.book.unallocated, difference: difference(c.book.days, c.bills, from, to) },
    now: { today: sums(wide, today, today).best, yesterday: sums(wide, addDays(today, -1), addDays(today, -1)).best, month: month.best, month_confirmed: month.confirmed, month_pending: month.pending, last_month: sums(wide, `${last.slice(0, 7)}-01`, last).best, projected: projection(wide, today) },
    days: Object.fromEntries(daysOf(from, to).map((d) => [d, {
      services: Object.fromEntries(Object.entries(c.book.days[d] || {}).map(([s, x]) => [s, { estimate: x.estimate, confirmed: x.confirmed, billed: x.billed }])),
      ...(income.days[d] || { revenue: 0, refunds: 0, fees: 0 }), joined: people.joined[d] || 0, first_paid: people.first_paid[d] || 0,
    }])),
    income: { revenue: income.revenue, refunds: income.refunds, fees: income.fees, fees_estimate: income.fees_estimate, fees_unknown_on: income.fees_unknown, net: income.net, payments: income.payments },
    // An estimated part in the costs makes the profit an estimate too.
    profit: { estimated: profit(cost.best), confirmed: cost.pending === 0 && !c.book.needs_rate.length && !c.book.unpriced.length && income.fees_estimate === 0 && income.fees_unknown === 0 ? profit(cost.confirmed) : null, margin: income.net > 0 ? profit(cost.best) / income.net : null },
    people: { ...people, cost_per_active: people.active ? Math.round(cost.best / people.active) : null, cost_per_paid: people.paid ? Math.round(cost.best / people.paid) : null },
    metrics, activity, storage: c.storage.filter((s) => s.day >= from && s.day <= to), sync, alerts, budgets: settings.budgets,
  };
}

/** For days that a bill covers: how far our estimate was from it, by service. */
function difference(days, bills, from, to) {
  const out = {};
  for (const [d, services] of Object.entries(days)) {
    if (d < from || d > to) continue;
    for (const [s, c] of Object.entries(services)) if (c.billed) { const o = (out[s] ||= { estimate: 0, billed: 0 }); o.estimate += c.estimate; o.billed += c.confirmed; }
  }
  for (const [s, o] of Object.entries(out)) o.invoices = bills.filter((b) => b.service === s && b.kind === "invoice" && b.status === "confirmed").length;
  return out;
}

// ---------- One person's part of the costs ----------
async function costPerPerson(DB, month, settings) {
  const from = `${month}-01`, to = [addDays(addDays(`${month}-28`, 4).slice(0, 8) + "01", -1), todayIst()].sort()[0];
  const { book } = await costsOf(DB, from, to, settings);
  const paise = {};
  for (const s of Object.values(book.days)) for (const c of Object.values(s)) for (const [m, p] of Object.entries(c.metrics)) paise[m] = (paise[m] || 0) + p;
  const rows = await all(DB, "SELECT user_id, metric, units FROM usage_user WHERE month = ?", month), rooms = await all(DB, "SELECT user_id, db_bytes, media_bytes FROM user_storage");
  const by = {}, add = (id, service, p) => { const o = (by[id] ||= { paise: 0, services: {} }); o.paise += p; o.services[service] = (o.services[service] || 0) + p; };
  const split = (metric, list) => shareOut(paise[metric] || 0, list.map((r) => Number(r.units))).forEach((p, i) => add(list[i].user_id, serviceOf(metric), p));
  for (const metric of Object.keys(paise)) if (!metric.endsWith(".storage")) split(metric, rows.filter((r) => r.metric === metric));
  split("cf.do.storage", rooms.map((r) => ({ user_id: r.user_id, units: r.db_bytes })));
  split("cf.r2.storage", rooms.map((r) => ({ user_id: r.user_id, units: r.media_bytes })));
  return by;
}

async function users(env, url) {
  const DB = env.DB, q = words(url.searchParams.get("q"), 60).toLowerCase(), page = int(url.searchParams.get("page") || 0, 0, 1e6) ?? 0, size = 30;
  const like = `%${q.replace(/[\\%_]/g, (c) => `\\${c}`)}%`;
  const list = await all(DB, `SELECT id, email, first_name, surname, email_proven, google_sub IS NOT NULL AS google, created_at, last_seen_day, suspended_at, closed_at FROM users
    WHERE ? = '%%' OR LOWER(email || ' ' || COALESCE(first_name, '') || ' ' || COALESCE(surname, '')) LIKE ? ESCAPE '\\' ORDER BY created_at DESC LIMIT ? OFFSET ?`, like, like, size + 1, page * size);
  return { ok: true, more: list.length > size, users: await describe(env, list.slice(0, size)) };
}

/** What the admin may know about people: their account and what it costs, never their trips, papers or money. */
async function describe(env, list) {
  if (!list.length) return [];
  const DB = env.DB, settings = await settingsOf(DB), month = todayIst().slice(0, 7), now = nowIso();
  const marks = list.map(() => "?").join(","), ids = list.map((u) => u.id);
  const [subs, pays, rooms, used, trials, costs, admin, deleting] = [
    await all(DB, `SELECT * FROM subscriptions WHERE user_id IN (${marks}) ORDER BY created_at DESC`, ...ids),
    await all(DB, `SELECT user_id, SUM(CASE WHEN status = 'paid' AND mode = 'live' AND (kind = 'charge' OR amount_paise > 100) THEN amount_paise ELSE 0 END) AS paid, SUM(CASE WHEN mode = 'live' THEN refunded_paise ELSE 0 END) AS refunded,
      (SELECT status FROM payments l WHERE l.user_id = p.user_id AND l.kind = 'charge' ORDER BY COALESCE(l.due_at, l.created_at) DESC LIMIT 1) AS last FROM payments p WHERE user_id IN (${marks}) GROUP BY user_id`, ...ids),
    await all(DB, `SELECT * FROM user_storage WHERE user_id IN (${marks})`, ...ids),
    await all(DB, `SELECT user_id, metric, units FROM usage_user WHERE month = ? AND user_id IN (${marks})`, month, ...ids),
    await all(DB, `SELECT * FROM trials WHERE user_id IN (${marks})`, ...ids),
    await costPerPerson(DB, month, settings), await DB.prepare("SELECT user_id FROM super_admin").first(),
    await all(DB, `SELECT * FROM deletions WHERE user_id IN (${marks})`, ...ids),
  ];
  return list.map((u) => {
    const mine = subs.filter((s) => s.user_id === u.id), { on, next } = currentOf(mine, now, settings.plans.grace_days), s = on || next || mine[0] || null;
    const pay = pays.find((p) => p.user_id === u.id), room = rooms.find((r) => r.user_id === u.id), trial = trials.find((t) => t.user_id === u.id);
    const units = (start) => used.filter((x) => x.user_id === u.id && x.metric.startsWith(start)).reduce((a, x) => a + Number(x.units), 0);
    const cost = costs[u.id] || { paise: 0, services: {} };
    // What a term's price is worth in a month, set against what the person costs in it.
    const monthly = on && on.provider === "cashfree" && on.status !== "trial" ? Math.round(on.amount_paise / on.months) : 0;
    return {
      id: u.id, name: [u.first_name, u.surname].filter(Boolean).join(" ") || null, email: u.email, verified: u.email_proven === 1, google: !!u.google, joined_at: u.created_at, last_seen_day: u.last_seen_day, suspended_at: u.suspended_at, closed_at: u.closed_at, admin: admin?.user_id === u.id,
      deleting: deleting.filter((x) => x.user_id === u.id).map((x) => ({ kind: x.kind, by: x.asked_by, erase_at: x.erase_at })), paying: isPaying(on),
      plan: s && { id: s.id, plan_id: s.plan_id, status: s.status, on: !!on && s.id === on.id, autopay: s.autopay, trial_ends_at: s.trial_ends_at, period_end: s.period_end, next_charge_at: s.next_charge_at, amount_paise: s.amount_paise, months: s.months, gift: s.provider === "manual", test: s.mode === "sandbox", note: s.note },
      trial_used_at: trial?.started_at ?? null, trial_allowed_again: !!trial?.allowed_again_at,
      paid_paise: Number(pay?.paid || 0), refunded_paise: Number(pay?.refunded || 0), last_payment: pay?.last ?? null,
      db_bytes: Number(room?.db_bytes || 0), media_bytes: Number(room?.media_bytes || 0), kinds: safeJsonParse(room?.kinds_json, {}),
      month: { sufi: units("ai.sufi"), ai: units("ai."), tokens: units("claude.in") + units("claude.out") + units("claude.cache"), maps: units("google.") - units("google.map_loads"), cost_paise: cost.paise, services: cost.services, profit_paise: monthly - cost.paise },
    };
  });
}

/** Signs [userId] out on every phone at once. */
const askAll = (env, userId) => env.USERS.get(env.USERS.idFromName(userId)).fetch(new Request("https://bike-api/internal/sign-out-everywhere", { method: "POST", headers: { "X-Internal-User": userId } }));

// ---------- Writing things down ----------
const audit = (DB, admin, action, target, before, after, reason) =>
  DB.prepare("INSERT INTO admin_audit (id, at, admin_id, action, target, before_json, after_json, reason) VALUES (?, ?, ?, ?, ?, ?, ?, ?)")
    .bind(uid("aud"), nowIso(), admin.id, action, target ?? null, before === undefined ? null : JSON.stringify(before), after === undefined ? null : JSON.stringify(after), reason ? words(reason, 300) : null);

/** Plans, prices or features changed: open apps hear of it now, the others within minutes. */
async function everyoneAgain(env, settings) {
  await saveSetting(env.DB, "catalog", { v: settings.catalog.v + 1 }).run();
  const lately = await all(env.DB, "SELECT id FROM users WHERE last_seen_day >= ?1 OR last_login_at >= ?1 ORDER BY last_seen_day DESC LIMIT 300", addDays(todayIst(), -1));
  for (let i = 0; i < lately.length; i += 20) await Promise.all(lately.slice(i, i + 20).map((u) => tellPerson(env, u.id)));
}

/** A setting as it will be saved, or an error text. Only what is known gets in. */
function checkSetting(key, v, old) {
  const flag = (x, d) => (x === undefined ? d : x === true), paise = (x, d) => (x === undefined ? d : x === null ? null : int(x, 0));
  if (key === "features") {
    const out = {};
    for (const column of COLUMNS) {
      if (v[column] === null || (column === "trial" && v[column] === undefined && !old.trial)) continue;
      const from = { ...(old[column] || {}), ...(v[column] || {}) };
      out[column] = Object.fromEntries(Object.entries(columnOf({ [column]: from }, column)).filter(([, f]) => !f.on || f.limit !== null));
    }
    return { value: out };
  }
  if (key === "plans") {
    const grace = v.grace_days === undefined ? old.grace_days : int(v.grace_days, 0, 30);
    return grace === null ? { error: "Days of grace are 0 to 30." } : { value: { enforced: flag(v.enforced, old.enforced), open: flag(v.open, old.open), grace_days: grace } };
  }
  if (key === "trial") {
    const days = v.days === undefined ? old.days : int(v.days, 1, 90), plans = v.plans === undefined ? old.plans : PLAN_IDS.filter((p) => v.plans?.includes?.(p));
    return days === null ? { error: "A trial has 1 to 90 days." } : { value: { on: flag(v.on, old.on), days, plans } };
  }
  if (key === "limits") {
    const ai = int(v.ai_per_user_day ?? old.ai_per_user_day, 0, 100000), said = v.maps_per_user_day === undefined ? old.maps_per_user_day : v.maps_per_user_day, maps = said === null ? null : int(said, 1, 100000);
    return ai === null || (maps === null && said !== null) ? { error: "Limits are whole numbers." } : { value: { ai_per_user_day: ai, maps_per_user_day: maps } };
  }
  if (key === "budgets") {
    const out = { ...old };
    for (const k of ["month_paise", "day_paise", "ai_month_paise", "maps_month_paise", "storage_mb", "spike_paise"]) {
      out[k] = paise(v[k], old[k]);
      if (v[k] !== undefined && v[k] !== null && out[k] === null) return { error: "Enter whole amounts." };
    }
    if (v.marks) out.marks = [...new Set(v.marks.map((m) => int(m, 1, 200)).filter(Boolean))].sort((a, b) => a - b).slice(0, 8);
    if (v.spike_factor !== undefined) out.spike_factor = Math.min(50, Math.max(1.5, Number(v.spike_factor) || 3));
    out.free_only = flag(v.free_only, old.free_only);
    if (v.hard) out.hard = { claude: flag(v.hard.claude, old.hard.claude), google: flag(v.hard.google, old.hard.google) };
    return { value: out };
  }
  if (key === "billing") {
    const bps = (x, d) => (x === undefined ? d : x === null ? null : int(x, 0, 10000)), rules = { ...old.rules };
    for (const [s, r] of Object.entries(v.rules || {})) if (SERVICES[s]) rules[s] = { tax_bps: bps(r.tax_bps, 0) || 0, discount_bps: bps(r.discount_bps, 0) || 0 };
    return { value: { region: ["IN", "GLOBAL"].includes(v.region) ? v.region : old.region, rules, gateway_fee_bps: bps(v.gateway_fee_bps, old.gateway_fee_bps), gateway_tax_bps: bps(v.gateway_tax_bps, old.gateway_tax_bps) } };
  }
  return { error: "Unknown setting." };
}

// ---------- Bills ----------
const CURRENCIES = ["INR", "USD"];
function readBill(b) {
  const share = b.share_bps === undefined ? 10000 : int(b.share_bps, 0, 10000), kind = ["invoice", "credit", "refund", "correction"].includes(b.kind) ? b.kind : null;
  const amount = int(b.amount_minor, kind === "correction" ? -1e12 : 0), tax = b.tax_minor === undefined ? 0 : int(b.tax_minor);
  if (!SERVICES[b.service]) return { error: "Choose the service." };
  if (!kind || amount === null || tax === null || share === null || !CURRENCIES.includes(b.currency)) return { error: "Check the amount." };
  if (!isDay(b.period_from) || !isDay(b.period_to) || b.period_from > b.period_to || Date.parse(b.period_to) - Date.parse(b.period_from) > 400 * 864e5) return { error: "Check the days of the bill." };
  return { service: b.service, kind, amount_minor: amount, tax_minor: tax, currency: b.currency, period_from: b.period_from, period_to: b.period_to, share_bps: share, status: b.status === "pending" ? "pending" : "confirmed", reference: words(b.reference, 80) || null, note: words(b.note, 200) || null };
}
/** Saves bills together or not at all. The same days of a service cannot be billed twice. */
async function addBills(DB, admin, list, source) {
  const rows = [];
  for (const [i, raw] of list.entries()) {
    const b = readBill(raw), where = list.length > 1 ? `Line ${i + 1}: ` : "";
    if (b.error) return { error: where + b.error };
    if (b.reference && (rows.some((r) => r.service === b.service && r.reference === b.reference) || (await DB.prepare("SELECT 1 FROM provider_bills WHERE service = ? AND reference = ?").bind(b.service, b.reference).first()))) return { error: `${where}This bill number is already saved.` };
    if (b.kind === "invoice") {
      const meets = (r) => r.service === b.service && r.kind === "invoice" && r.source !== "report" && r.period_from <= b.period_to && r.period_to >= b.period_from;
      const saved = await all(DB, "SELECT * FROM provider_bills WHERE service = ? AND period_from <= ? AND period_to >= ?", b.service, b.period_to, b.period_from);
      if (rows.some(meets) || saved.some(meets)) return { error: `${where}These days already have a bill. Add a correction, or change that bill.` };
    }
    rows.push({ ...b, id: uid("bill") });
  }
  const ts = nowIso();
  await DB.batch(rows.flatMap((b) => [
    // The real invoice takes the place of the provider's own running report, also when it is only
    // for some of its days: those left over are estimated, and none is counted twice.
    ...(b.kind === "invoice" ? [DB.prepare("DELETE FROM provider_bills WHERE service = ? AND source = 'report' AND period_from <= ? AND period_to >= ?").bind(b.service, b.period_to, b.period_from)] : []),
    DB.prepare(`INSERT INTO provider_bills (id, service, kind, amount_minor, tax_minor, currency, period_from, period_to, share_bps, status, source, reference, note, created_at, updated_at)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`).bind(b.id, b.service, b.kind, b.amount_minor, b.tax_minor, b.currency, b.period_from, b.period_to, b.share_bps, b.status, source, b.reference, b.note, ts, ts),
    audit(DB, admin, "bill_added", b.id, undefined, b),
  ]));
  return { added: rows.length };
}

// ---------- What providers measured themselves ----------
const classOf = (action) => (/^(Delete|Abort)/.test(action) ? null : /^(Head|Get|Usage)/.test(action) ? "cf.r2.b" : "cf.r2.a");

async function syncCloudflare(env, from, to) {
  const { key, enabled } = await getIntegrationSecret(env, "cloudflare_analytics"), c = key && enabled ? safeJsonParse(key, null) : null;
  if (!c?.token || !c.account_id) return { skipped: "no key" };
  const range = `date_geq: "${from}", date_leq: "${to}"`;
  const query = `{ viewer { accounts(filter: { accountTag: "${String(c.account_id).replace(/[^0-9a-f]/gi, "")}" }) {
    w: workersInvocationsAdaptive(limit: 400, filter: { scriptName: "${OURS.script}", ${range} }) { dimensions { date } sum { requests cpuTimeUs } }
    o: durableObjectsInvocationsAdaptiveGroups(limit: 400, filter: { scriptName: "${OURS.script}", ${range} }) { dimensions { date } sum { requests } }
    p: durableObjectsPeriodicGroups(limit: 2000, filter: { ${range} }) { dimensions { date namespaceId } sum { duration rowsRead rowsWritten } }
    d: d1AnalyticsAdaptiveGroups(limit: 400, filter: { databaseId: "${OURS.database}", ${range} }) { dimensions { date } sum { rowsRead rowsWritten } }
    r: r2OperationsAdaptiveGroups(limit: 4000, filter: { bucketName: "${OURS.bucket}", ${range} }) { dimensions { date actionType } sum { requests } } } } }`;
  const res = await fetch("https://api.cloudflare.com/client/v4/graphql", { method: "POST", headers: { Authorization: `Bearer ${c.token}`, "Content-Type": "application/json" }, body: JSON.stringify({ query }) });
  const data = await res.json().catch(() => null), a = data?.data?.viewer?.accounts?.[0];
  if (!a) throw new Error(`Cloudflare: ${String(data?.errors?.[0]?.message || `HTTP ${res.status}`).slice(0, 160)}`);
  const sum = new Map(), add = (day, metric, n) => sum.set(`${day}|${metric}`, (sum.get(`${day}|${metric}`) || 0) + Number(n || 0));
  for (const x of a.w || []) { add(x.dimensions.date, "cf.worker.requests", x.sum.requests); add(x.dimensions.date, "cf.worker.cpu_ms", x.sum.cpuTimeUs / 1000); }
  for (const x of a.o || []) add(x.dimensions.date, "cf.do.requests", x.sum.requests);
  for (const x of a.p || []) if (x.dimensions.namespaceId === OURS.namespace) { add(x.dimensions.date, "cf.do.gbs", x.sum.duration); add(x.dimensions.date, "cf.sql.read", x.sum.rowsRead); add(x.dimensions.date, "cf.sql.written", x.sum.rowsWritten); }
  for (const x of a.d || []) { add(x.dimensions.date, "cf.d1.read", x.sum.rowsRead); add(x.dimensions.date, "cf.d1.written", x.sum.rowsWritten); }
  for (const x of a.r || []) { const k = classOf(x.dimensions.actionType); if (k) add(x.dimensions.date, k, x.sum.requests); }
  const ts = nowIso(), rows = [...sum];
  for (let i = 0; i < rows.length; i += 80) {
    await env.DB.batch(rows.slice(i, i + 80).map(([k, n]) => env.DB.prepare("INSERT OR REPLACE INTO provider_usage (day, metric, units, synced_at) VALUES (?, ?, ?, ?)").bind(...k.split("|"), Math.ceil(n), ts)));
  }
  return { until: to, rows: rows.length };
}

async function syncClaude(env, from, to) {
  const { key, enabled } = await getIntegrationSecret(env, "anthropic_admin"), c = key && enabled ? safeJsonParse(key, null) : null;
  if (!c?.token) return { skipped: "no key" };
  let until = null, page = null;
  const months = {};
  // At most 31 days for each question.
  for (let start = from; start <= to; start = addDays(addDays(`${start.slice(0, 7)}-28`, 4).slice(0, 8) + "01", 0)) {
    const month = start.slice(0, 7), next = addDays(addDays(`${month}-28`, 4).slice(0, 8) + "01", 0), end = [next, addDays(to, 1)].sort()[0];
    do {
      const q = new URLSearchParams({ starting_at: `${month}-01T00:00:00Z`, ending_at: `${end}T00:00:00Z`, limit: "1000" });
      q.append("group_by[]", "workspace_id");
      if (page) q.set("page", page);
      const res = await fetch(`https://api.anthropic.com/v1/organizations/analytics/cost?${q}`, { headers: { "x-api-key": c.token, "anthropic-version": "2026-10-21", "anthropic-beta": "analytics-usage-cost-2026-08-24" } });
      const data = await res.json().catch(() => null);
      if (!res.ok || !data) throw new Error(`Claude: ${String(data?.error?.message || `HTTP ${res.status}`).slice(0, 160)}`);
      for (const r of data.data || []) {
        const m = (months[month] ||= { ours: 0, others: 0 });
        // Without a workspace of its own, everything of the account is taken as shared and left to the admin.
        m[c.workspace_id && r.workspace_id !== c.workspace_id ? "others" : "ours"] += Number(r.amount) || 0;
      }
      until = data.data_refreshed_at?.slice(0, 10) ?? until;
      page = data.has_more ? data.next_page : null;
    } while (page);
  }
  const ts = nowIso(), today = todayIst();
  for (const [month, m] of Object.entries(months)) {
    const last = addDays(addDays(`${month}-28`, 4).slice(0, 8) + "01", -1), covered = [last, until && until < today ? addDays(until, -1) : addDays(today, -1)].sort()[0];
    if (covered < `${month}-01`) continue;
    if (await env.DB.prepare("SELECT 1 FROM provider_bills WHERE service = 'claude' AND kind = 'invoice' AND source <> 'report' AND period_from <= ? AND period_to >= ?").bind(covered, `${month}-01`).first()) continue;
    await env.DB.prepare(`INSERT INTO provider_bills (id, service, kind, amount_minor, currency, period_from, period_to, share_bps, status, source, reference, note, created_at, updated_at)
      VALUES (?1, 'claude', 'invoice', ?2, 'USD', ?3, ?4, 10000, 'confirmed', 'report', ?1, ?5, ?6, ?6)
      ON CONFLICT (id) DO UPDATE SET amount_minor = excluded.amount_minor, period_to = excluded.period_to, note = excluded.note, updated_at = excluded.updated_at`)
      .bind(`claude-report-${month}`, Math.round(m.ours), `${month}-01`, covered, m.others ? `Other workspaces: $${(m.others / 100).toFixed(2)}` : null, ts).run();
  }
  return { until, rows: Object.keys(months).length };
}

const PROVIDERS = { cloudflare: syncCloudflare, claude: syncClaude };
export async function syncProvider(env, name) {
  const today = todayIst(), from = `${addDays(`${today.slice(0, 7)}-01`, -1).slice(0, 7)}-01`, ts = nowIso();
  let out, error = null;
  try {
    // Yesterday is the last whole day.
    out = await PROVIDERS[name](env, from, addDays(today, -1));
  } catch (e) {
    error = String(e?.message || e).slice(0, 200);
  }
  if (!out?.skipped) {
    await env.DB.prepare(`INSERT INTO provider_sync (provider, last_try_at, last_ok_at, complete_until, error) VALUES (?1, ?2, ?3, ?4, ?5)
      ON CONFLICT (provider) DO UPDATE SET last_try_at = excluded.last_try_at, last_ok_at = COALESCE(excluded.last_ok_at, last_ok_at), complete_until = COALESCE(excluded.complete_until, complete_until), error = excluded.error`)
      .bind(name, ts, error ? null : ts, out?.until ?? null, error).run();
  }
  return { ...out, error };
}

// ---------- Budgets ----------
const rupee = (paise) => `₹${Math.round(paise / 100).toLocaleString("en-IN")}`;

/** After something was used: passes a warning on once, and stops what a hard limit says. */
export async function review(env) {
  const DB = env.DB, today = todayIst(), month = today.slice(0, 7), settings = await settingsOf(DB), b = settings.budgets;
  const { book, used, prices } = await costsOf(DB, addDays(today, -15).slice(0, 7) + "-01", today, settings);
  const m = sums(book.days, `${month}-01`, today), d = sums(book.days, today, today);
  const [room] = await all(DB, "SELECT db_bytes + media_bytes AS bytes FROM storage_daily ORDER BY day DESC LIMIT 1");
  const claude = m.services.claude?.best || 0, google = m.services.google?.best || 0;
  const news = [], say = (id, level, text, about) => news.push({ id, level, text, about });
  for (const [name, period, spent, budget, unit] of [
    ["This month", month, m.best, b.month_paise], ["Today", today, d.best, b.day_paise], ["Claude AI this month", month, claude, b.ai_month_paise], ["Google Maps this month", month, google, b.maps_month_paise],
    ["Storage", month, Number(room?.bytes || 0) / 1e6, b.storage_mb, "MB"],
  ]) {
    const mark = marksPassed(spent, budget || 0, b.marks).at(-1);
    const show = (v) => (unit ? `${Math.round(v)} ${unit}` : rupee(v));
    if (mark) say(`${name}:${period}:${mark}`, mark >= 100 ? "error" : mark >= 90 ? "warning" : "info", `${name}: ${show(spent)} of ${show(budget)} (${mark}%)`, { name, period, mark, spent: Math.round(spent), budget });
  }
  const perDay = {};
  // Days before anything was counted say nothing about what is usual.
  for (const x of Object.keys(book.days).sort()) { const paise = sums(book.days, x, x).best; if (paise || Object.keys(perDay).length) perDay[x] = paise; }
  if (unusual(perDay, today, b.spike_factor, b.spike_paise ?? 5000)) say(`spike:${today}`, "warning", `Today costs far more than usual: ${rupee(perDay[today])}`, { name: "spike", spent: perDay[today] });

  // Only what costs money for every use can be stopped. Trips, records and signing in go on.
  const next = `${addDays(addDays(`${month}-28`, 4).slice(0, 8) + "01", 0)}T00:00:00.000Z`, stopped = {};
  if (b.hard.claude && b.ai_month_paise && claude >= b.ai_month_paise) stopped.claude = next;
  if (b.hard.google && b.maps_month_paise && google >= b.maps_month_paise) stopped.google = next;
  if (b.free_only) {
    for (const f of freeOf(used, prices, today, settings.billing.region)) {
      if (f.units < f.free * FREE_PART) continue;
      stopped[f.metric] = next;
      say(`free:${f.metric}:${month}`, "warning", `${f.name}: ${f.units} of ${f.free} free ones used. Stopped until next month, so that it costs nothing.`, { name: f.name, period: month });
    }
  }
  if (JSON.stringify(stopped) !== JSON.stringify(settings.stopped)) {
    await saveSetting(DB, "stopped", stopped).run();
    await everyoneAgain(env, settings);
  }
  let fresh = 0;
  for (const n of news) {
    const r = await DB.prepare("INSERT OR IGNORE INTO admin_alerts (id, level, text, about_json, created_at) VALUES (?, ?, ?, ?, ?)").bind(n.id, n.level, n.text, JSON.stringify(n.about), nowIso()).run();
    if (!r.meta.changes) continue;
    fresh++;
    if (n.level !== "info") await mailAdmin(env, `My Bike: ${n.text}`, `${n.text}\n\nOpen My Bike, Profile, Admin to see what it is made of.`);
  }
  return { fresh };
}

async function mailAdmin(env, subject, text) {
  const to = await env.DB.prepare("SELECT u.email FROM super_admin a JOIN users u ON u.id = a.user_id").first();
  if (to) await sendMail(env, { to: to.email, subject, text }).catch((e) => logEvent("admin_mail_failed", { code: e?.code || "unknown" }));
}

/** Once a day: payments that nobody told us about, reminders before a payment, and the providers' own numbers. */
export async function daily(env) {
  const DB = env.DB, now = nowIso(), done = { checked: 0, reminded: 0 };
  const due = await all(DB, `SELECT * FROM subscriptions WHERE provider = 'cashfree' AND ((status IN ('trial', 'active', 'past_due', 'scheduled') AND (next_charge_at IS NULL OR next_charge_at < ? OR checked_at < ?))
    OR (status IN ('pending', 'cancelled')) OR (status IN ('failed', 'ended') AND autopay IN ('active', 'paused', 'on_hold'))
    OR (status = 'failed' AND autopay = 'waiting' AND created_at > ?)) ORDER BY checked_at LIMIT 200`, new Date(Date.now() + 2 * 864e5).toISOString(), new Date(Date.now() - 7 * 864e5).toISOString(), new Date(Date.now() - 30 * 864e5).toISOString());
  for (const sub of due) {
    try {
      const before = sub.status, after = await reconcile(env, sub);
      done.checked++;
      if (after.status !== before) await tellPerson(env, sub.user_id);
    } catch (e) {
      logEvent("daily_check_failed", { error: String(e?.message || e).slice(0, 120) });
    }
  }
  await DB.prepare("UPDATE subscriptions SET status = 'ended', updated_at = ? WHERE provider = 'manual' AND status = 'active' AND period_end < ?").bind(now, now).run();
  const soon = await all(DB, `SELECT s.*, u.email, p.name AS plan_name FROM subscriptions s JOIN users u ON u.id = s.user_id JOIN plans p ON p.id = s.plan_id
    WHERE s.autopay = 'active' AND s.next_charge_at > ? AND s.next_charge_at < ? AND COALESCE(s.reminded_for, '') <> s.next_charge_at LIMIT 200`, now, new Date(Date.now() + 3 * 864e5).toISOString());
  for (const s of soon) {
    const day = new Date(Date.parse(s.next_charge_at) + 198e5).toLocaleDateString("en-IN", { day: "numeric", month: "long", year: "numeric", timeZone: "UTC" });
    try {
      await sendMail(env, { to: s.email, subject: `Your ${s.plan_name} plan renews on ${day}`,
        text: `₹${(s.amount_paise / 100).toLocaleString("en-IN")} will be taken by UPI AutoPay on ${day} for My Bike ${s.plan_name}.\n\nYou can stop it any time before that in My Bike: Profile, My plan, Stop AutoPay.` });
      await DB.prepare("UPDATE subscriptions SET reminded_for = next_charge_at WHERE id = ?").bind(s.id).run();
      done.reminded++;
    } catch (e) {
      logEvent("reminder_failed", { code: e?.code || "unknown" });
    }
  }
  for (const sub of await all(DB, "SELECT DISTINCT s.* FROM refunds r JOIN payments p ON p.id = r.payment_id JOIN subscriptions s ON s.id = p.subscription_id WHERE r.status = 'waiting' LIMIT 50")) {
    await checkRefunds(env, sub).catch((e) => logEvent("refund_check_failed", { error: String(e?.message || e).slice(0, 120) }));
  }
  for (const name of Object.keys(PROVIDERS)) await syncProvider(env, name);
  return done;
}

// ---------- Files that belong to nothing ----------
async function scanStrays(env, cursor) {
  const DB = env.DB, page = await env.MEDIA.list({ limit: 500, ...(cursor ? { cursor } : {}) });
  const owner = await DB.prepare("SELECT id FROM users WHERE legacy = 1").first(), people = new Map();
  for (const o of page.objects) {
    const m = /^u\/([^/]+)\/(.+)$/.exec(o.key), id = m ? m[1] : owner?.id;
    if (!people.has(id)) people.set(id, []);
    people.get(id).push({ full: o.key, key: m ? m[2] : o.key, size: o.size, at: new Date(o.uploaded).toISOString() });
  }
  const old = new Date(Date.now() - 2 * 864e5).toISOString(), found = [];
  for (const [id, files] of people) {
    const user = await DB.prepare("SELECT photo_key FROM users WHERE id = ?").bind(id ?? "").first();
    const why = user ? await askFiles(env, id, "check", files.map((f) => f.key), user.photo_key) : Object.fromEntries(files.map((f) => [f.key, "no_account"]));
    // Something just uploaded may be waiting for its entry.
    for (const f of files) if (why[f.key] && f.at < old) found.push({ ...f, user_id: id, why: why[f.key] });
  }
  const ts = nowIso();
  for (let i = 0; i < found.length; i += 80) await DB.batch(found.slice(i, i + 80).map((f) => DB.prepare("INSERT OR REPLACE INTO stray_files (key, user_id, size_bytes, why, uploaded_at, found_at) VALUES (?, ?, ?, ?, ?, ?)").bind(f.full, f.user_id ?? null, f.size, f.why, f.at, ts)));
  return { looked_at: page.objects.length, found: found.length, cursor: page.truncated ? page.cursor : null };
}
async function askFiles(env, userId, what, keys, profilePhoto) {
  const res = await env.USERS.get(env.USERS.idFromName(userId)).fetch(new Request(`https://bike-api/internal/files/${what}`, { method: "POST", headers: { "X-Internal-User": userId, "Content-Type": "application/json" }, body: JSON.stringify({ keys, profile_photo: profilePhoto }) }));
  if (!res.ok) throw new Error(`Files ${what}: ${res.status}`);
  return (await res.json()).why;
}

// ---------- Addresses ----------
export async function handleAdmin(request, env, admin, path, method, proven) {
  const url = new URL(request.url), DB = env.DB, p = path.split("/").slice(3), what = p[0];
  const need = () => (proven ? null : errRes("Confirm that it is you first.", 403, { needs_step_up: true }));

  if (method === "GET") {
    const answer = await adminReports(env, method, p, url);
    if (answer) return answer;
    if (what === "money") {
      const from = url.searchParams.get("from"), to = url.searchParams.get("to");
      if (!isDay(from) || !isDay(to) || from > to || Date.parse(to) - Date.parse(from) > 740 * 864e5) return errRes("Choose the days.");
      return jsonRes(await money(env, from, to));
    }
    if (what === "users" && p[1]) {
      const list = await all(DB, "SELECT id, email, first_name, surname, email_proven, google_sub IS NOT NULL AS google, created_at, last_seen_day, suspended_at, closed_at FROM users WHERE id = ?", p[1]);
      if (!list.length) return errRes("Not found", 404);
      const agreed = await askKeeper(env, p[1], "consents").then((r) => r.json()).catch(() => null);
      return jsonRes({ ok: true, consents: agreed?.ok ? { rows: agreed.rows, whole: agreed.whole } : null, user: (await describe(env, list))[0], payments: await all(DB, "SELECT * FROM payments WHERE user_id = ? ORDER BY created_at DESC LIMIT 40", p[1]), actions: await all(DB, "SELECT at, action, reason, after_json FROM admin_audit WHERE target = ? ORDER BY at DESC LIMIT 20", p[1]) });
    }
    if (what === "users") return jsonRes(await users(env, url));
    if (what === "plans") {
      const settings = await settingsOf(DB), c = await gatewayOf(env);
      return jsonRes({
        ok: true, plans: await catalogOf(DB), history: await all(DB, "SELECT * FROM plan_prices ORDER BY created_at DESC LIMIT 200"), terms: TERMS, gateway: c?.mode ?? null,
        settings: { plans: settings.plans, trial: settings.trial, limits: settings.limits },
        features: Object.entries(FEATURES).map(([id, [name, unit]]) => ({ id, name, unit: unit || null })), columns: Object.fromEntries(COLUMNS.map((x) => [x, x === "trial" && !settings.features.trial ? null : columnOf(settings.features, x)])),
        counts: Object.fromEntries((await all(DB, "SELECT plan_id, COUNT(*) AS n FROM subscriptions WHERE status IN ('trial', 'active', 'past_due', 'cancelled', 'scheduled') GROUP BY plan_id")).map((r) => [r.plan_id, r.n])),
      });
    }
    if (what === "payments") {
      const page = int(url.searchParams.get("page") || 0, 0, 1e6) ?? 0, state = url.searchParams.get("status");
      const list = await all(DB, `SELECT p.*, u.email, u.first_name, u.surname, s.plan_id FROM payments p LEFT JOIN users u ON u.id = p.user_id LEFT JOIN subscriptions s ON s.id = p.subscription_id
        WHERE (?1 IS NULL OR p.status = ?1) ORDER BY COALESCE(p.paid_at, p.due_at, p.created_at) DESC LIMIT 41 OFFSET ?2`, ["paid", "failed", "waiting"].includes(state) ? state : null, page * 40);
      return jsonRes({ ok: true, more: list.length > 40, payments: list.slice(0, 40), refunds: await all(DB, "SELECT * FROM refunds ORDER BY created_at DESC LIMIT 60"), events: await all(DB, "SELECT type, subject, event_at, received_at FROM payment_events ORDER BY received_at DESC LIMIT 30") });
    }
    if (what === "costs") {
      const settings = await settingsOf(DB), month = await costsOf(DB, `${todayIst().slice(0, 7)}-01`, todayIst(), settings);
      return jsonRes({
        ok: true, google_free: freeOf(month.used, month.prices, todayIst(), settings.billing.region), services: SERVICES, metrics: Object.fromEntries(Object.entries(METRICS).map(([k, [service, name, unit]]) => [k, { service, name, unit }])), settings: { billing: settings.billing, budgets: settings.budgets, limits: settings.limits, stopped: settings.stopped },
        prices: await all(DB, "SELECT * FROM service_prices ORDER BY metric, effective_from DESC"), rates: await all(DB, "SELECT * FROM exchange_rates ORDER BY effective_from DESC LIMIT 60"),
        fixed: await all(DB, "SELECT * FROM fixed_costs ORDER BY created_at DESC"), bills: await all(DB, "SELECT * FROM provider_bills ORDER BY period_to DESC LIMIT 200"), sync: await all(DB, "SELECT * FROM provider_sync"),
      });
    }
    if (what === "storage") {
      const rooms = await all(DB, "SELECT s.*, u.email, u.first_name, u.surname FROM user_storage s LEFT JOIN users u ON u.id = s.user_id ORDER BY s.db_bytes + s.media_bytes DESC LIMIT 100"), kinds = {};
      const [t] = await all(DB, "SELECT COALESCE(SUM(db_bytes), 0) AS db, COALESCE(SUM(media_bytes), 0) AS media, COALESCE(SUM(files), 0) AS files, COUNT(*) AS people FROM user_storage");
      for (const r of await all(DB, "SELECT kinds_json FROM user_storage")) for (const [k, n] of Object.entries(safeJsonParse(r.kinds_json, {}))) kinds[k] = (kinds[k] || 0) + n;
      const daysBack = await all(DB, "SELECT * FROM storage_daily WHERE day >= ? ORDER BY day", addDays(todayIst(), -365));
      const settings = await settingsOf(DB), prices = await all(DB, "SELECT * FROM service_prices WHERE metric LIKE 'cf.%.storage'");
      const included = Object.fromEntries(["cf.do.storage", "cf.r2.storage", "cf.d1.storage"].map((m) => [m, Number(priceOn(prices, m, todayIst(), "")?.free_units || 0) / 30]));
      const month = await costsOf(DB, `${todayIst().slice(0, 7)}-01`, todayIst(), settings);
      const cost = ["cf.do.storage", "cf.r2.storage", "cf.d1.storage"].reduce((a, m) => a + Object.values(month.book.days).reduce((x, d) => x + (d.cloudflare?.metrics[m] || 0), 0), 0);
      return jsonRes({ ok: true, total: { db_bytes: Number(t.db), media_bytes: Number(t.media), d1_bytes: Number(daysBack.at(-1)?.d1_bytes || 0), files: Number(t.files), people: Number(t.people) }, kinds, included_mb: included, month_estimate_paise: cost,
        days: daysBack, people: rooms.map((r) => ({ id: r.user_id, name: [r.first_name, r.surname].filter(Boolean).join(" ") || r.email, db_bytes: r.db_bytes, media_bytes: r.media_bytes, files: r.files })),
        strays: await all(DB, "SELECT * FROM stray_files ORDER BY size_bytes DESC LIMIT 300"), warn_mb: settings.budgets.storage_mb });
    }
    if (what === "number") return jsonRes({ ok: true, ...(await numberState(DB)) });
    if (what === "health") {
      const t0 = Date.now();
      await DB.prepare("SELECT 1").first();
      const d1 = Date.now() - t0, t1 = Date.now();
      let r2 = null;
      try { await env.MEDIA.head("health"); r2 = Date.now() - t1; } catch { /* shown as not reachable */ }
      const run = await (await wakeHub(env, "state"))?.json?.().catch(() => null);
      const keys = await Promise.all(["anthropic", "google_routes", "google_places", "google_geocoding", "cashfree", "cashfree_test", "cloudflare_analytics", "anthropic_admin", "resend"].map(async (id) => { const k = await getIntegrationSecret(env, id); return { id, set: !!k.key, enabled: k.enabled, status: k.row?.status ?? null, error: k.row?.last_error ?? null, tested_at: k.row?.last_tested_at ?? null }; }));
      const [bound] = await all(DB, "SELECT bound_at FROM super_admin");
      return jsonRes({ ok: true, version: String(env.VERSION?.id || "dev").slice(0, 8), schema: (await DB.prepare("SELECT value FROM app_config WHERE key = 'schema_version'").first())?.value ?? null, d1_ms: d1, r2_ms: r2, email: !!env.EMAIL, keys, sync: await all(DB, "SELECT * FROM provider_sync"), hub: run, admin_since: bound?.bound_at ?? null,
        waiting: { ...(await waitingReports(DB)), payments: (await all(DB, "SELECT COUNT(*) AS n FROM subscriptions WHERE status = 'pending'"))[0].n, refunds: (await all(DB, "SELECT COUNT(*) AS n FROM refunds WHERE status = 'waiting'"))[0].n } });
    }
    if (what === "app") {
      const phones = await all(DB, "SELECT last_seen_day AS day, COUNT(*) AS n FROM users WHERE last_seen_day >= ? GROUP BY last_seen_day", addDays(todayIst(), -29));
      return jsonRes({ ok: true, seen: phones, versions: await releases().catch((e) => { logEvent("releases_unread", { error: String(e?.message || e).slice(0, 120) }); return null; }) });
    }
    if (what === "audit") return jsonRes({ ok: true, entries: await all(DB, "SELECT * FROM admin_audit WHERE (?1 IS NULL OR at < ?1) ORDER BY at DESC LIMIT 60", url.searchParams.get("before")) });
    return errRes("Not found", 404);
  }

  const body = ["POST", "PUT", "DELETE"].includes(method) ? await request.json().catch(() => ({})) : {};
  const answer = await adminReports(env, method, p, url, body);
  if (answer) return answer;
  if (what === "alerts" && p[1] === "seen") {
    await DB.prepare("UPDATE admin_alerts SET seen_at = ? WHERE seen_at IS NULL").bind(nowIso()).run();
    return jsonRes({ ok: true });
  }
  if (what === "sync" && PROVIDERS[p[1]] && method === "POST") {
    // Their numbers change a few times a day at most.
    const last = await DB.prepare("SELECT last_try_at FROM provider_sync WHERE provider = ?").bind(p[1]).first();
    if (last?.last_try_at > new Date(Date.now() - 5 * 60000).toISOString()) return errRes("That was just done. Try again in a few minutes.", 429);
    const r = await syncProvider(env, p[1]);
    return r.skipped ? errRes("Add the key for it first, in API keys.", 409) : r.error ? errRes(r.error, 502) : jsonRes({ ok: true, ...r });
  }
  if (what === "strays" && p[1] === "scan" && method === "POST") {
    if (!body.cursor) await DB.prepare("DELETE FROM stray_files").run();
    return jsonRes({ ok: true, ...(await scanStrays(env, body.cursor)) });
  }

  // ---------- Everything below changes money, access or files ----------
  const no = need();
  if (no) return no;

  if (what === "number" && method === (p[1] === "key" ? "POST" : "PUT")) {
    const r = await adminNumber(DB, body, p[1]);
    if (r.ok) await audit(DB, admin, p[1] === "key" ? "number_key" : "number_set", "number", undefined, p[1] === "key" ? undefined : { to: body.to, on: body.on }).run();
    return r;
  }
  if (what === "strays" && p[1] === "delete" && method === "POST") {
    const keys = Array.isArray(body.keys) ? body.keys.slice(0, 200).map(String) : [];
    const rows = [];
    for (const k of keys) { const r = await DB.prepare("SELECT * FROM stray_files WHERE key = ?").bind(k).first(); if (r) rows.push(r); }
    let gone = 0, bytes = 0;
    for (const r of rows) {
      const own = /^u\/[^/]+\/(.+)$/.exec(r.key)?.[1] ?? r.key;
      const user = r.user_id && (await DB.prepare("SELECT photo_key FROM users WHERE id = ?").bind(r.user_id).first());
      // Looked at once more: an entry may have started to use it since.
      if (user && !(await askFiles(env, r.user_id, "forget", [own], user.photo_key))[own]) continue;
      await env.MEDIA.delete(r.key);
      gone++;
      bytes += r.size_bytes;
    }
    await DB.batch([...rows.map((r) => DB.prepare("DELETE FROM stray_files WHERE key = ?").bind(r.key)), audit(DB, admin, "files_removed", null, undefined, { files: gone, bytes }, body.reason)]);
    return jsonRes({ ok: true, removed: gone, kept: rows.length - gone, bytes });
  }

  if (what === "settings" && method === "PUT") {
    const settings = await settingsOf(DB), key = p[1];
    if (!DEFAULTS[key]) return errRes("Unknown setting.", 404);
    const { value, error } = checkSetting(key, body, settings[key]);
    if (error) return errRes(error);
    await DB.batch([saveSetting(DB, key, value), audit(DB, admin, `settings_${key}`, null, settings[key], value, body.reason)]);
    if (["features", "plans", "trial", "limits"].includes(key)) await everyoneAgain(env, settings);
    if (key === "budgets" || key === "billing") await review(env);
    return jsonRes({ ok: true, value });
  }

  if (what === "plans" && PLAN_IDS.includes(p[1]) && method === "PUT") {
    const old = await DB.prepare("SELECT * FROM plans WHERE id = ?").bind(p[1]).first(), settings = await settingsOf(DB);
    const next = {
      name: words(body.name ?? old.name, 30) || old.name, description: words(body.description ?? old.description, 200),
      benefits: Array.isArray(body.benefits) ? body.benefits.map((x) => words(x, 80)).filter(Boolean).slice(0, 12) : safeJsonParse(old.benefits_json, []), available: body.available === undefined ? old.available === 1 : body.available === true,
    };
    if (next.available && !(await catalogOf(DB)).find((x) => x.id === p[1]).prices.length) return errRes("Enter at least one price first.", 409);
    await DB.batch([
      DB.prepare("UPDATE plans SET name = ?, description = ?, benefits_json = ?, available = ?, updated_at = ? WHERE id = ?").bind(next.name, next.description, JSON.stringify(next.benefits), next.available ? 1 : 0, nowIso(), p[1]),
      audit(DB, admin, "plan_changed", p[1], { name: old.name, available: old.available === 1 }, next, body.reason),
    ]);
    await everyoneAgain(env, settings);
    return jsonRes({ ok: true, plan: next });
  }

  if (what === "prices" && method === "POST") {
    const months = int(body.months), amount = int(body.amount_paise, 100, 10000000), kind = body.kind === "offer" ? "offer" : "normal", starts = isDay(body.starts_on) ? body.starts_on : todayIst(), ends = isDay(body.ends_on) ? body.ends_on : null;
    if (!PLAN_IDS.includes(body.plan_id) || !TERMS.includes(months)) return errRes("Choose the plan and how long it is.");
    if (amount === null) return errRes("Enter a price from ₹1 to ₹1,00,000.");
    if (kind === "offer" && (!ends || ends < starts)) return errRes("An offer needs a last day.");
    const [v] = await all(DB, "SELECT COALESCE(MAX(version), 0) + 1 AS n FROM plan_prices WHERE plan_id = ? AND months = ?", body.plan_id, months), id = uid("price"), settings = await settingsOf(DB);
    const row = { id, plan_id: body.plan_id, months, amount_paise: amount, kind, version: v.n, starts_on: starts, ends_on: kind === "offer" ? ends : null };
    await DB.batch([
      DB.prepare("INSERT INTO plan_prices (id, plan_id, months, amount_paise, kind, version, starts_on, ends_on, created_at, created_by) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)").bind(id, row.plan_id, months, amount, kind, v.n, starts, row.ends_on, nowIso(), admin.id),
      audit(DB, admin, "price_added", body.plan_id, undefined, row, body.reason),
    ]);
    await everyoneAgain(env, settings);
    // People who already pay keep the price they agreed to.
    return jsonRes({ ok: true, price: row, others_keep_theirs: (await all(DB, "SELECT COUNT(*) AS n FROM subscriptions WHERE plan_id = ? AND months = ? AND autopay = 'active'", body.plan_id, months))[0].n });
  }
  if (what === "prices" && p[1] && method === "DELETE") {
    const old = await DB.prepare("SELECT * FROM plan_prices WHERE id = ?").bind(p[1]).first();
    if (!old || old.withdrawn_at) return errRes("Not found", 404);
    await DB.batch([DB.prepare("UPDATE plan_prices SET withdrawn_at = ? WHERE id = ?").bind(nowIso(), p[1]), audit(DB, admin, "price_withdrawn", old.plan_id, old, undefined, body.reason)]);
    await everyoneAgain(env, await settingsOf(DB));
    return jsonRes({ ok: true });
  }

  if (what === "service-prices" && method === "POST") {
    const base = baseOf(String(body.metric || "")), tiers = Array.isArray(body.tiers) ? body.tiers : [], free = int(body.free_units, 0, 1e15);
    const fine = tiers.length > 0 && tiers.length <= 8 && tiers.every(([to, each], i) => int(each, 0, 1e15) !== null && (i === tiers.length - 1 ? to === null : int(to, 1, 1e15) !== null && (i === 0 || to > tiers[i - 1][0])));
    if (!METRICS[base] || !fine || free === null || !isDay(body.effective_from)) return errRes("Check the price.");
    const old = priceOn(await all(DB, "SELECT * FROM service_prices WHERE metric = ?", body.metric), body.metric, body.effective_from, body.region || "");
    const row = { id: uid("sp"), metric: body.metric, region: ["IN", "GLOBAL"].includes(body.region) ? body.region : old?.region || "", free_units: free, tiers, round_to: old?.round_to || 1, source: words(body.source, 300) || null, effective_from: body.effective_from };
    await DB.batch([
      DB.prepare("INSERT INTO service_prices (id, metric, region, currency, free_units, tiers_json, round_to, source, effective_from, checked_on, made_by) VALUES (?, ?, ?, 'USD', ?, ?, ?, ?, ?, ?, ?)").bind(row.id, row.metric, row.region, free, JSON.stringify(tiers), row.round_to, row.source, row.effective_from, todayIst(), admin.id),
      audit(DB, admin, "service_price_added", row.metric, old && { tiers: old.tiers_json, free: old.free_units, since: old.effective_from }, row, body.reason),
    ]);
    return jsonRes({ ok: true, id: row.id });
  }
  if (what === "rates" && method === "POST") {
    const e4 = int(body.inr_e4, 1, 1e9);
    if (body.currency !== "USD" || e4 === null || !isDay(body.effective_from)) return errRes("Check the rate.");
    await DB.batch([DB.prepare("INSERT OR REPLACE INTO exchange_rates (currency, effective_from, inr_e4, source) VALUES (?, ?, ?, ?)").bind("USD", body.effective_from, e4, words(body.source, 120) || null), audit(DB, admin, "rate_added", "USD", undefined, { inr_e4: e4, from: body.effective_from })]);
    await review(env);
    return jsonRes({ ok: true });
  }
  if (what === "fixed" && method === "POST") {
    const amount = int(body.amount_minor, 1), share = body.share_bps === undefined ? 10000 : int(body.share_bps, 0, 10000);
    if (!SERVICES[body.service] || !words(body.name, 60) || amount === null || share === null || !CURRENCIES.includes(body.currency) || !["month", "year"].includes(body.every) || !isDay(body.starts_on)) return errRes("Check what was entered.");
    const id = uid("fix");
    await DB.batch([
      DB.prepare("INSERT INTO fixed_costs (id, service, name, amount_minor, currency, every, share_bps, starts_on, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)").bind(id, body.service, words(body.name, 60), amount, body.currency, body.every, share, body.starts_on, nowIso()),
      audit(DB, admin, "fixed_cost_added", id, undefined, body),
    ]);
    return jsonRes({ ok: true, id });
  }
  if (what === "fixed" && p[1] && method === "DELETE") {
    // It stays in the months it was paid for.
    const r = await DB.prepare("UPDATE fixed_costs SET ends_on = ? WHERE id = ? AND ends_on IS NULL").bind(isDay(body.ends_on) ? body.ends_on : todayIst(), p[1]).run();
    if (r.meta.changes) await audit(DB, admin, "fixed_cost_ended", p[1]).run();
    return jsonRes({ ok: true });
  }
  if (what === "bills" && method === "POST") {
    const many = Array.isArray(body.rows), list = many ? body.rows.slice(0, 200) : [body];
    if (!list.length) return errRes("There is nothing to save.");
    const r = await addBills(DB, admin, list, many ? "import" : "manual");
    return r.error ? errRes(r.error, 409) : jsonRes({ ok: true, ...r });
  }
  if (what === "bills" && p[1] && method === "DELETE") {
    const old = await DB.prepare("SELECT * FROM provider_bills WHERE id = ?").bind(p[1]).first();
    if (!old) return errRes("Not found", 404);
    await DB.batch([DB.prepare("DELETE FROM provider_bills WHERE id = ?").bind(p[1]), audit(DB, admin, "bill_removed", p[1], old, undefined, body.reason)]);
    return jsonRes({ ok: true });
  }

  if (what === "payments" && p[2] === "refund" && method === "POST") {
    const pay = await DB.prepare("SELECT * FROM payments WHERE id = ?").bind(p[1]).first();
    if (!pay) return errRes("Not found", 404);
    const r = await refund(env, pay, int(body.amount_paise, 1), words(body.reason, 100), body.once);
    await audit(DB, admin, r.error ? "refund_refused" : "refund", pay.user_id, undefined, { payment: pay.id, amount_paise: body.amount_paise, refund: r.id, error: r.error }, body.reason).run();
    if (r.error) return errRes(r.error, 409);
    const sub = await DB.prepare("SELECT * FROM subscriptions WHERE id = ?").bind(pay.subscription_id).first();
    if (sub) await reconcile(env, sub).catch(() => {});
    await tellPerson(env, pay.user_id);
    return jsonRes({ ok: true, id: r.id });
  }

  if (what === "users" && p[1] && p[2] && method === "POST") {
    const user = await DB.prepare("SELECT * FROM users WHERE id = ?").bind(p[1]).first(), ts = nowIso();
    if (!user) return errRes("Not found", 404);
    const reason = words(body.reason, 300);
    if (!reason) return errRes("Write down why.");
    if (p[2] === "suspend" || p[2] === "restore") {
      if (user.id === admin.id) return errRes("The Super Admin cannot be paused.", 409);
      await DB.batch([DB.prepare("UPDATE users SET suspended_at = ? WHERE id = ?").bind(p[2] === "suspend" ? ts : null, user.id), audit(DB, admin, p[2], user.id, { suspended_at: user.suspended_at }, undefined, reason)]);
    } else if (p[2] === "delete") {
      const no = need();
      if (no) return no;
      // Whoever pays for My Bike can count on their records.
      const current = await currentPlan(DB, user.id), account = body.what === "account", days = daysFor(current);
      if (isPaying(current)) return errRes("This person pays for a plan, so their data is kept safe. Only they can delete it.", 409);
      if (user.closed_at && !(account && body.now === true)) return errRes("This account is already being deleted.", 409);
      const refused = account && !user.closed_at ? await cannotClose(env, user) : null;
      if (refused) return refused;
      await audit(DB, admin, account ? "account_deleted" : "records_deleted", user.id, undefined, { now: body.now === true }, reason).run();
      if (account) {
        if (!user.closed_at) await close(env, user, "admin", days);
        await askAll(env, user.id);
        if (body.now === true) {
          await eraseAccount(env, user.id);
          return jsonRes({ ok: true, gone: true });
        }
      } else {
        const res = await askKeeper(env, user.id, "records", { keep: body.keep_vehicles !== false, now: body.now === true, by: "admin", days });
        if (!res.ok) return res;
      }
    } else if (p[2] === "bring-back") {
      if (user.closed_at) await reopen(env, user.id);
      else {
        const res = await askKeeper(env, user.id, "undo");
        if (!res.ok) return res;
      }
      await audit(DB, admin, "brought_back", user.id, undefined, undefined, reason).run();
    } else if (p[2] === "gift") {
      const days = int(body.days, 1, 3660);
      if (!PLAN_IDS.includes(body.plan_id) || days === null) return errRes("Choose the plan and the days.");
      const id = uid("sub");
      await DB.batch([
        DB.prepare("UPDATE subscriptions SET status = 'ended', updated_at = ? WHERE user_id = ? AND provider = 'manual' AND status = 'active'").bind(ts, user.id),
        DB.prepare("INSERT INTO subscriptions (id, user_id, plan_id, provider, mode, status, period_start, period_end, note, created_at, updated_at) VALUES (?, ?, ?, 'manual', 'live', 'active', ?, ?, ?, ?, ?)").bind(id, user.id, body.plan_id, ts, new Date(Date.now() + days * 864e5).toISOString(), reason, ts, ts),
        audit(DB, admin, "gift", user.id, undefined, { plan_id: body.plan_id, days }, reason),
      ]);
    } else if (p[2] === "extend") {
      const days = int(body.days, 1, 3660), sub = await DB.prepare("SELECT * FROM subscriptions WHERE id = ? AND user_id = ?").bind(String(body.subscription_id || ""), user.id).first();
      if (days === null || !sub?.period_end) return errRes("Choose the days.");
      const c = sub.provider === "cashfree" ? "extra_json = json_insert(extra_json, '$[#]', json_object('at', ?2, 'days', ?1)), v = v + 1," : "";
      await DB.batch([DB.prepare(`UPDATE subscriptions SET ${c} period_end = strftime('%Y-%m-%dT%H:%M:%fZ', period_end, '+' || ?1 || ' days'), status = CASE WHEN status = 'ended' THEN 'active' ELSE status END, updated_at = ?2 WHERE id = ?3`).bind(days, ts, sub.id), audit(DB, admin, "extend", user.id, { period_end: sub.period_end }, { days, subscription: sub.id }, reason)]);
    } else if (p[2] === "trial") {
      await DB.batch([DB.prepare("UPDATE trials SET allowed_again_at = ? WHERE user_id = ?").bind(body.allow === false ? null : ts, user.id), audit(DB, admin, "trial_again", user.id, undefined, { allow: body.allow !== false }, reason)]);
    } else if (p[2] === "stop-plan") {
      const sub = await DB.prepare("SELECT * FROM subscriptions WHERE id = ? AND user_id = ?").bind(String(body.subscription_id || ""), user.id).first();
      if (!sub) return errRes("Not found", 404);
      let ended = true;
      if (sub.provider === "cashfree") {
        try {
          ended = await stopAutoPay(env, sub);
          await reconcile(env, sub, { quiet: true });
        } catch (e) {
          logEvent("plan_not_stopped", { error: String(e?.message || e).slice(0, 160) });
          return errRes("Payments cannot be reached right now. Try again.", 502);
        }
      } else {
        await DB.prepare("UPDATE subscriptions SET status = 'ended', updated_at = ? WHERE id = ?").bind(ts, sub.id).run();
      }
      await audit(DB, admin, ended ? "plan_stopped" : "plan_stop_asked", user.id, { status: sub.status }, { subscription: sub.id }, reason).run();
    } else return errRes("Not found", 404);
    await tellPerson(env, user.id);
    return jsonRes({ ok: true, user: (await describe(env, await all(DB, "SELECT id, email, first_name, surname, email_proven, google_sub IS NOT NULL AS google, created_at, last_seen_day, suspended_at, closed_at FROM users WHERE id = ?", user.id)))[0] });
  }
  return errRes("Not found", 404);
}
export { rateOn };
