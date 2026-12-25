// Plans, what each of them opens, the free trial and AutoPay.
//
// Nothing here decides a price or who gets what: the admin does, and until the admin switches
// plans on, everyone has everything. Whether someone has paid is only ever read from the
// payment company itself; a message from it just says that it is time to look.
import { markOf } from "./erase.js";
import { namesOf, numberSettings, provenOf } from "./number.js";
import { errRes, getIntegrationSecret, jsonRes, logEvent, nowIso, safeJsonParse, timingSafeEq, todayIst, uid } from "./user_api.js";

export const PLAN_IDS = ["basic", "plus", "premium"];
export const TERMS = [1, 3, 6, 12];
/** Everything a customer can do: id -> [name, unit of its limit, whether the limit is for a day or a month]. */
export const FEATURES = {
  bikes: ["Bikes", "bikes"],
  fuel: ["Petrol"],
  expenses: ["Expenses"],
  income: ["Income"],
  maintenance: ["Maintenance"],
  documents: ["Documents", "documents"],
  reminders: ["Service reminders"],
  gps: ["Trip recording"],
  history: ["Trip history"],
  maps: ["Google Maps"],
  satellite: ["Satellite map"],
  maps3d: ["3D map"],
  routes: ["Finding a route", "searches a day", "day"],
  navigation: ["Directions while riding"],
  analytics: ["AI analysis", "a day", "day"],
  sufi: ["Sufi", "questions a day", "day"],
  voice: ["Voice entry", "a day", "day"],
  ocr: ["Reading bills", "a month", "month"],
  doc_scan: ["Reading documents", "a month", "month"],
  storage: ["Room for photos", "MB"],
  backup: ["Backup"],
  pdf: ["PDF reports"],
  excel: ["Excel reports"],
  export: ["Sharing data"],
};
/** Who can have which features: the three plans, people without one, and people on trial. */
const COLUMNS = [...PLAN_IDS, "none", "trial"];

const DAY_MS = 864e5;
const rupees = (paise) => Math.round(paise) / 100;
export const addMonths = (iso, n) => {
  const d = new Date(iso), day = d.getUTCDate();
  d.setUTCDate(1);
  d.setUTCMonth(d.getUTCMonth() + n);
  // The 31st becomes the last day of a shorter month.
  d.setUTCDate(Math.min(day, new Date(Date.UTC(d.getUTCFullYear(), d.getUTCMonth() + 1, 0)).getUTCDate()));
  return d.toISOString();
};
const later = (iso, days) => new Date(Date.parse(iso) + days * DAY_MS).toISOString();

// ---------- Settings ----------
export const DEFAULTS = {
  // Off until the admin turns it on: everyone has everything, as before.
  plans: { enforced: false, grace_days: 3, open: false },
  trial: { on: false, days: 7, plans: [] },
  features: {},
  // Asking Claude has always had a limit for each person; looking for places gets one when the admin sets it.
  limits: { ai_per_user_day: 30, maps_per_user_day: null },
  budgets: { month_paise: null, day_paise: null, ai_month_paise: null, maps_month_paise: null, storage_mb: null, marks: [50, 75, 90, 100], hard: { claude: false, google: false }, spike_factor: 3, spike_paise: 5000,
    // Google is only asked for what it gives free. The phone opens Google Maps itself for the rest, which costs nothing.
    free_only: true },
  // Services that a hard limit has stopped, and until when.
  stopped: {},
  billing: { region: "IN", rules: {}, gateway_fee_bps: null, gateway_tax_bps: null },
  catalog: { v: 0 },
};
export async function settingsOf(DB) {
  const { results } = await DB.prepare("SELECT key, value FROM business_settings").all();
  const saved = Object.fromEntries((results || []).map((r) => [r.key, safeJsonParse(r.value, {})]));
  return Object.fromEntries(Object.entries(DEFAULTS).map(([k, v]) => [k, { ...v, ...(saved[k] || {}) }]));
}
export const saveSetting = (DB, key, value) =>
  DB.prepare("INSERT OR REPLACE INTO business_settings (key, value, updated_at) VALUES (?, ?, ?)").bind(key, JSON.stringify(value), nowIso());

/** What one column of the table of features allows. Everything, unless the admin said otherwise. */
export function columnOf(features, column) {
  const said = features[column] || {};
  return Object.fromEntries(Object.keys(FEATURES).map((id) => {
    const f = said[id] || {};
    // Premium has every feature; only how much of it can be limited.
    return [id, { on: column === "premium" ? true : f.on !== false, limit: FEATURES[id][1] && Number.isInteger(f.limit) ? f.limit : null }];
  }));
}

// ---------- Who may do what ----------
/** Whether [sub] gives access at [now]. Days of grace cover a payment that is on its way. */
export function hasAccess(sub, now, graceDays) {
  if (sub.status === "trial") return now < later(sub.trial_ends_at, graceDays);
  // Follows on what was paid for before; its first payment is on its way.
  if (sub.status === "scheduled") return !!sub.starts_after && now >= sub.starts_after && now < later(sub.starts_after, graceDays);
  return ["active", "past_due", "cancelled"].includes(sub.status) && !!sub.period_end && now < later(sub.period_end, sub.status === "cancelled" ? 0 : graceDays);
}
const rank = (s) => PLAN_IDS.indexOf(s.plan_id);

/** The subscription that counts now, and one that is still being set up. */
export function currentOf(subs, now, graceDays) {
  const on = subs.filter((s) => hasAccess(s, now, graceDays)).sort((a, b) => rank(b) - rank(a) || b.created_at.localeCompare(a.created_at))[0] ?? null;
  // One that is agreed to comes before a payment page that was only opened.
  const next = subs.filter((s) => s !== on && ["pending", "scheduled"].includes(s.status)).sort((a, b) => (b.status === "scheduled") - (a.status === "scheduled") || b.created_at.localeCompare(a.created_at))[0] ?? null;
  return { on, next };
}

/** Everything that decides what [userId] may do, read in one go. */
export async function policyOf(DB, userId) {
  const [settings, subs, user] = [
    await settingsOf(DB),
    (await DB.prepare("SELECT * FROM subscriptions WHERE user_id = ? AND status NOT IN ('failed', 'ended') ORDER BY created_at DESC LIMIT 20").bind(userId).all()).results || [],
    await DB.prepare("SELECT suspended_at, closed_at FROM users WHERE id = ?").bind(userId).first(),
  ];
  const now = nowIso(), { on, next } = currentOf(subs, now, settings.plans.grace_days);
  const trial = on?.status === "trial";
  const column = !on ? "none" : trial && settings.features.trial ? "trial" : on.plan_id;
  const stopped = Object.keys(settings.stopped).filter((s) => settings.stopped[s] > now);
  return {
    enforced: settings.plans.enforced === true,
    suspended: !!(user?.suspended_at || user?.closed_at),
    plan: on?.plan_id ?? null,
    current: on, next,
    features: columnOf(settings.features, column),
    stopped,
    limits: settings.limits,
    v: settings.catalog.v,
    // A phone works with what it knows until then, also without internet.
    until: on ? later(on.status === "trial" ? on.trial_ends_at : on.status === "scheduled" ? on.starts_after : on.period_end, settings.plans.grace_days) : null,
  };
}

/** What is asked for with each address. Reading, correcting and deleting one's own records is never refused. */
export function featureFor(path, method) {
  if (method !== "POST") return /^\/api\/(places\/(search|suggest|pick)|geocode)$/.test(path) ? "routes" : path === "/api/backup/export" ? "backup" : null;
  if (/^\/api\/rides\/[^/]+\/expenses$/.test(path)) return "expenses";
  return { "/api/bikes": "bikes", "/api/fuel": "fuel", "/api/expenses": "expenses", "/api/income": "income", "/api/maintenance": "maintenance",
    "/api/services": "reminders", "/api/rides/start": "gps", "/api/rides/add": "gps", "/api/journeys": "gps", "/api/shares": "gps", "/api/routes/compute": "routes", "/api/sufi/ask": "sufi",
    "/api/ai/parse-voice": "voice", "/api/ai/analyze": "analytics", "/api/media/upload": "storage" }[path] ?? null;
}
/** Services that cost money for every use, so that a spending limit can stop them. */
/** What Google counts for a request: each kind has its own free part. */
export const googleMetric = (url) => ({ "/api/places/search": url.searchParams.get("near") ? (url.searchParams.get("more") === "1" ? "google.places_more" : "google.places_near") : "google.places_text",
  "/api/places/suggest": "google.places_type", "/api/places/pick": "google.places_pick", "/api/geocode": "google.geocode", "/api/routes/compute": "google.routes" })[url.pathname] ?? null;
export const paidService = (path) => (/^\/api\/(sufi\/ask|ai\/(ocr|parse-voice|analyze))$/.test(path) ? "claude" : /^\/api\/(places\/(search|suggest|pick)|geocode|routes\/compute)$/.test(path) ? "google" : null);

// ---------- Plans as customers see them ----------
export async function catalogOf(DB, today = todayIst()) {
  const plans = (await DB.prepare("SELECT * FROM plans ORDER BY sort").all()).results || [];
  const prices = (await DB.prepare("SELECT * FROM plan_prices ORDER BY version DESC").all()).results || [];
  return plans.map((p) => ({
    id: p.id, name: p.name, description: p.description, benefits: safeJsonParse(p.benefits_json, []), available: p.available === 1,
    prices: TERMS.map((months) => {
      const of = prices.filter((x) => x.plan_id === p.id && x.months === months && !x.withdrawn_at && x.starts_on <= today && (!x.ends_on || x.ends_on >= today));
      const normal = of.find((x) => x.kind === "normal");
      // An offer is on top of a normal price, so everyone can see what it will be afterwards.
      const offer = normal && of.find((x) => x.kind === "offer");
      const price = offer || normal;
      return price && { id: price.id, months, amount_paise: price.amount_paise, ...(offer ? { normal_paise: normal.amount_paise, offer_until: offer.ends_on } : {}) };
    }).filter(Boolean),
  }));
}
/** A plan without a price, or that the admin has not published, is not for sale. */
export const forSale = (catalog) => catalog.filter((p) => p.available && p.prices.length);

// ---------- Cashfree ----------
const HOSTS = { sandbox: "https://sandbox.cashfree.com/pg", live: "https://api.cashfree.com/pg" };
const API_VERSION = "2026-01-01";

/**
 * The saved credentials: {client_id, client_secret, mode}. Live and test keys are kept next to
 * each other. Without [mode] it is the one that new plans are bought with: live if there is one
 * and it is switched on. With it, the keys of a plan that exists, also while buying is switched
 * off, because stopping AutoPay must always work.
 */
export async function gatewayOf(env, mode = null) {
  for (const [id, m] of [["cashfree", "live"], ["cashfree_test", "sandbox"]]) {
    if (mode && m !== mode) continue;
    const { key, enabled } = await getIntegrationSecret(env, id, !!mode);
    const c = key && (enabled || mode) ? safeJsonParse(key, null) : null;
    if (c?.client_id && c.client_secret && c.mode === m) return c;
  }
  return null;
}
export class GatewayError extends Error {
  constructor(status, detail) {
    super(`Cashfree HTTP ${status}: ${detail}`);
    this.status = status;
  }
}
/** The same id for the same work, in the form they ask for. */
async function sameId(text) {
  const h = [...new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text)))].map((b) => b.toString(16).padStart(2, "0")).join("");
  return `${h.slice(0, 8)}-${h.slice(8, 12)}-4${h.slice(13, 16)}-8${h.slice(17, 20)}-${h.slice(20, 32)}`;
}
export async function cashfree(c, method, path, body, once) {
  const res = await fetch(HOSTS[c.mode] + path, {
    method,
    headers: {
      "x-api-version": API_VERSION, "x-client-id": c.client_id, "x-client-secret": c.client_secret, "Content-Type": "application/json",
      ...(once ? { "x-idempotency-key": await sameId(once) } : {}),
    },
    body: body && JSON.stringify(body),
  });
  const data = await res.json().catch(() => null);
  if (!res.ok || !data) throw new GatewayError(res.status, String(data?.message || "").slice(0, 160));
  return data;
}

export async function signatureOf(secret, stamp, raw) {
  const enc = new TextEncoder();
  const key = await crypto.subtle.importKey("raw", enc.encode(secret), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  return btoa(String.fromCharCode(...new Uint8Array(await crypto.subtle.sign("HMAC", key, enc.encode(stamp + raw)))));
}

// ---------- One subscription ----------
const WAITING = ["INITIALIZED", "BANK_APPROVAL_PENDING"];
const OVER = ["CUSTOMER_CANCELLED", "CANCELLED", "EXPIRED", "COMPLETED", "CARD_EXPIRED"];
/** The bank has said yes, and money can be taken now or later. */
const RUNNING = ["ACTIVE", "PAUSED", "CUSTOMER_PAUSED", "ON_HOLD"];
/** Payments this late still belong to the term they were due for. */
const LATE_DAYS = 5;

/**
 * What [sub] is now, from what the payment company says about it. Worked out from the whole
 * of it every time, so the order and number of its messages do not matter.
 *
 * [payments] are ours: {kind, amount_paise, status, paid_at, due_at, refunded_paise}.
 */
export function stateOf(sub, provider, payments, now) {
  const paid = payments.filter((p) => p.status === "paid" && p.refunded_paise < p.amount_paise && (p.kind === "charge" || p.amount_paise >= sub.amount_paise))
    .sort((a, b) => a.paid_at.localeCompare(b.paid_at));
  // An AutoPay that ended without ever being approved was never agreed to.
  const agreed = RUNNING.includes(provider.status) || (OVER.includes(provider.status) && (!!sub.approved_at || payments.some((p) => p.kind === "auth" && p.status === "paid")));
  const autopay = provider.status === "ACTIVE" ? "active" : ["PAUSED", "CUSTOMER_PAUSED"].includes(provider.status) ? "paused"
    : provider.status === "ON_HOLD" ? "on_hold" : OVER.includes(provider.status) ? "cancelled" : provider.status === "LINK_EXPIRED" ? "none" : "waiting";
  const out = { autopay, next_charge_at: autopay === "active" ? provider.next_charge_at ?? sub.next_charge_at : null, period_start: null, period_end: null };
  if (paid.length) {
    // Each payment is for one more term. After a term that nobody paid for, a new one begins
    // on the day of the next payment.
    let from = null, terms = 0, credit = sub.credit_days || 0;
    // Days given by the admin count in the term they were given for, not again after a gap.
    const extra = (till) => safeJsonParse(sub.extra_json, []).filter((e) => e.at >= from && e.at <= till).reduce((n, e) => n + e.days, 0);
    for (const p of paid) {
      if (out.period_end && p.paid_at <= later(out.period_end, LATE_DAYS + extra(p.paid_at))) terms++;
      else {
        if (out.period_end) credit = 0;
        from = p.paid_at;
        terms = 1;
      }
      out.period_start = addMonths(from, sub.months * (terms - 1));
      out.period_end = later(addMonths(from, sub.months * terms), credit);
    }
    out.period_end = later(out.period_end, extra(now));
    const last = payments.filter((p) => p.kind === "charge").sort((a, b) => (a.due_at || a.paid_at || "").localeCompare(b.due_at || b.paid_at || "")).at(-1);
    const owes = last?.status === "failed" && now > out.period_end;
    out.status = autopay === "cancelled" ? (now < out.period_end ? "cancelled" : "ended") : owes || autopay === "on_hold" ? "past_due" : "active";
    return out;
  }
  if (WAITING.includes(provider.status)) return { ...out, status: "pending" };
  if (provider.status === "LINK_EXPIRED" || !agreed) return { ...out, status: "failed" };
  if (sub.trial_days > 0) {
    // Ended without a payment, or the first payment failed after the trial.
    const over = now > later(sub.trial_ends_at, 0) && (autopay === "cancelled" || payments.some((p) => p.kind === "charge" && p.status === "failed"));
    return { ...out, status: over ? "ended" : "trial" };
  }
  if (autopay === "cancelled") return { ...out, status: "ended" };
  // Agreed, and the first payment is still to come.
  return { ...out, status: "scheduled" };
}

const payStatus = (s) => (s === "SUCCESS" ? "paid" : ["FAILED", "CANCELLED"].includes(s) ? "failed" : "waiting");
const toIso = (v) => {
  if (!v) return null;
  // Times without a zone are India's.
  const t = Date.parse(/[zZ]|[+-]\d\d:?\d\d$/.test(v) ? v : `${v.replace(" ", "T")}+05:30`);
  return Number.isNaN(t) ? null : new Date(t).toISOString();
};

/**
 * Asks to end the AutoPay of subscription [id]. Returns whether the payment company says that
 * it has ended; being asked again does no harm, so there is no number on the question.
 */
async function endAutoPay(c, id) {
  const at = `/subscriptions/${encodeURIComponent(id)}`;
  let said = null;
  try {
    await cashfree(c, "POST", `${at}/manage`, { subscription_id: id, action: "CANCEL" });
  } catch (e) {
    // Refused: fine if it had ended already.
    if (!(e instanceof GatewayError) || e.status < 400 || e.status >= 500) throw e;
    said = e;
  }
  const running = RUNNING.includes((await cashfree(c, "GET", at)).subscription_status);
  if (running && said) throw said;
  return !running;
}
const STILL = "An earlier AutoPay is still running.";

/** The answer of the payment company about [sub], saved; null when someone else saved one meanwhile. */
async function look(env, c, sub) {
  const at = encodeURIComponent(sub.id);
  const none = (e) => {
    // The question to make it never arrived there, so there is nothing to wait for.
    if (e instanceof GatewayError && e.status === 404 && !sub.approved_at) return null;
    throw e;
  };
  const s = (await cashfree(c, "GET", `/subscriptions/${at}`).catch(none)) ?? { subscription_status: "LINK_EXPIRED" };
  const list = s.subscription_status === "LINK_EXPIRED" ? [] : await cashfree(c, "GET", `/subscriptions/${at}/payments`);
  const DB = env.DB, ts = nowIso(), rows = Array.isArray(list) ? list : list.payments || [];
  const stmts = [];
  let numbers = 0;
  for (const p of rows) {
    const kind = p.payment_type === "AUTH" ? "auth" : "charge", status = payStatus(p.payment_status);
    const paise = Math.round(Number(p.payment_amount) * 100);
    if (!Number.isFinite(paise)) continue;
    if (status === "paid") numbers++;
    const when = toIso(p.payment_initiated_date) || ts;
    stmts.push(DB.prepare(`INSERT INTO payments (id, subscription_id, user_id, mode, kind, amount_paise, status, failure, due_at, paid_at, created_at, updated_at)
      VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?11)
      ON CONFLICT (id) DO UPDATE SET status = CASE WHEN payments.status = 'paid' THEN 'paid' ELSE excluded.status END, failure = excluded.failure,
        due_at = excluded.due_at, paid_at = COALESCE(payments.paid_at, excluded.paid_at), updated_at = excluded.updated_at`)
      .bind(String(p.cf_payment_id || p.payment_id), sub.id, sub.user_id, sub.mode, kind, paise, status, status === "failed" ? String(p.failure_details?.failure_reason || "").slice(0, 160) : null,
        toIso(p.payment_schedule_date), status === "paid" ? [when, toIso(p.payment_schedule_date) || when].sort()[1] : null, ts));
  }
  const lacking = numbers - Number((await DB.prepare("SELECT COUNT(*) AS n FROM payments WHERE subscription_id = ? AND receipt_no IS NOT NULL").bind(sub.id).first()).n);
  // A number for each receipt, once, in the order the payments came in.
  for (let i = 0; i < Math.min(lacking, 20); i++) {
    stmts.push(DB.prepare(`UPDATE payments SET receipt_no = (SELECT COALESCE(MAX(receipt_no), 0) + 1 FROM payments)
      WHERE id = (SELECT id FROM payments WHERE subscription_id = ? AND status = 'paid' AND receipt_no IS NULL AND (kind = 'charge' OR amount_paise > 100) ORDER BY paid_at LIMIT 1)`).bind(sub.id));
  }
  if (stmts.length) await DB.batch(stmts);
  const mine = (await DB.prepare("SELECT * FROM payments WHERE subscription_id = ?").bind(sub.id).all()).results || [];
  const next = stateOf(sub, { status: s.subscription_status, next_charge_at: toIso(s.next_schedule_date) }, mine, ts);
  // The time of the bank's own yes, not of when we heard of it.
  const yes = mine.filter((p) => p.kind === "auth" && p.status === "paid").map((p) => p.paid_at).sort()[0];
  const guessed = !yes;
  next.approved_at = yes ?? sub.approved_at ?? (RUNNING.includes(s.subscription_status) ? ts : null);
  if (next.status === "trial" && sub.status !== "trial") {
    // Only the first one of a person counts, however many are agreed to at once.
    await DB.prepare(`INSERT INTO trials (user_id, subscription_id, started_at) VALUES (?1, ?2, ?3)
      ON CONFLICT (user_id) DO UPDATE SET subscription_id = excluded.subscription_id, started_at = excluded.started_at, allowed_again_at = NULL WHERE trials.allowed_again_at IS NOT NULL`)
      .bind(sub.user_id, sub.id, ts).run();
    const t = await DB.prepare("SELECT subscription_id FROM trials WHERE user_id = ?").bind(sub.user_id).first();
    if (t?.subscription_id !== sub.id) {
      // Only called ended when it has: otherwise it would be charged after days that nobody had.
      if (!(await endAutoPay(c, sub.id))) throw new GatewayError(0, STILL);
      Object.assign(next, { status: "failed", autopay: "cancelled", next_charge_at: null });
    } else {
      const mine = await provenOf(DB, sub.user_id);
      for (const number of mine ? namesOf(mine) : []) await DB.prepare("INSERT OR REPLACE INTO trial_marks (mark, started_at) VALUES (?, ?)").bind(await markOf(env, { number }), ts).run();
    }
  }
  if (["status", "autopay", "period_start", "period_end", "next_charge_at", "approved_at"].every((k) => (next[k] ?? null) === (sub[k] ?? null))) {
    const same = await DB.prepare("UPDATE subscriptions SET checked_at = ? WHERE id = ? AND v = ?").bind(ts, sub.id, sub.v).run();
    return same.meta.changes ? { ...sub, guessed } : null;
  }
  const saved = await DB.prepare(`UPDATE subscriptions SET status = ?, autopay = ?, period_start = ?, period_end = ?, next_charge_at = ?, approved_at = ?, updated_at = ?, checked_at = ?, v = v + 1
    WHERE id = ? AND v = ?`).bind(next.status, next.autopay, next.period_start, next.period_end, next.next_charge_at, next.approved_at, ts, ts, sub.id, sub.v).run();
  return saved.meta.changes ? { ...sub, ...next, v: sub.v + 1, guessed } : null;
}

/**
 * Asks the payment company how [sub] stands and saves it. Returns the subscription as it now is.
 * With [quiet], trouble with another AutoPay of the same person is left to the next look.
 */
export async function reconcile(env, sub, { quiet = false, alone = false } = {}) {
  if (sub.provider !== "cashfree") return sub;
  const c = await gatewayOf(env, sub.mode);
  if (!c) throw new GatewayError(0, "No keys for this payment.");
  let now = null;
  for (let tries = 0; !now; tries++) {
    if (tries) sub = await env.DB.prepare("SELECT * FROM subscriptions WHERE id = ?").bind(sub.id).first();
    if (tries > 9) throw new GatewayError(0, "Asked by many at once.");
    now = await look(env, c, sub);
  }
  if (now.autopay !== "active" || alone) return now;
  try {
    return await oneAutoPay(env, c, now);
  } catch (e) {
    if (!quiet) throw e;
    logEvent("second_autopay_left", { error: String(e?.message || e).slice(0, 160) });
    return now;
  }
}

/**
 * A person is charged for one plan only: the one their bank approved last. What was paid for an
 * earlier one stays usable. Payment pages that are only open are left alone: when one of them is
 * approved, that is the last one. Both sides of a race read the same times and so agree.
 */
async function oneAutoPay(env, c, sub) {
  const { results } = await env.DB.prepare(`SELECT * FROM subscriptions WHERE user_id = ? AND id <> ? AND provider = 'cashfree' AND mode = ?
    AND autopay IN ('active', 'paused', 'on_hold') ORDER BY created_at DESC LIMIT 20`).bind(sub.user_id, sub.id, sub.mode).all();
  if (!results?.length) return sub;
  // Heard of before its payment is listed: the bank's time comes with the next message. It is
  // not waited for long, because two that are running are worse than the wrong one of them.
  if (sub.guessed && Date.now() - Date.parse(sub.approved_at) < 10 * 60000) throw new GatewayError(0, "The time of the approval is not known yet.");
  const when = (s) => `${s.approved_at || ""}|${s.created_at}|${s.id}`;
  const [stays, ...others] = [sub, ...results].sort((a, b) => when(b).localeCompare(when(a)));
  // Known as running, and it may have ended since.
  if (stays.id !== sub.id && !["active", "paused", "on_hold"].includes((await reconcile(env, stays, { alone: true })).autopay)) return oneAutoPay(env, c, sub);
  for (const old of others) {
    if (!(await endAutoPay(c, old.id))) throw new GatewayError(0, STILL);
    const now = await reconcile(env, old, { alone: true });
    if (old.id === sub.id) sub = now;
  }
  return sub;
}

/** Tells a person's own object, and through it their open apps, that their plan changed. */
export const tellPerson = (env, userId) =>
  env.USERS.get(env.USERS.idFromName(userId)).fetch(new Request("https://bike-api/internal/plan-changed", { method: "POST", headers: { "X-Internal-User": userId } }))
    .catch((e) => logEvent("plan_not_told", { error: String(e?.message || e).slice(0, 120) }));

// ---------- What a customer does ----------
const phoneOf = (v) => String(v || "").replace(/\D/g, "").slice(-10);

/** What someone would agree to, worked out here and shown before anything is agreed. */
export async function quote(env, user, { plan_id, months, price_id }, mayTry = true) {
  const settings = await settingsOf(env.DB);
  const plan = forSale(await catalogOf(env.DB)).find((p) => p.id === plan_id);
  const price = plan?.prices.find((p) => p.months === Number(months));
  if (!price) return { error: "This plan is not available right now." };
  if (price_id && price.id !== price_id) return { error: "The price has just changed. Look at it again.", changed: true };
  const now = nowIso();
  const subs = (await env.DB.prepare("SELECT * FROM subscriptions WHERE user_id = ?").bind(user.id).all()).results || [];
  const { on } = currentOf(subs, now, settings.plans.grace_days);
  const had = await env.DB.prepare("SELECT allowed_again_at FROM trials WHERE user_id = ?").bind(user.id).first();
  const trial = mayTry && settings.trial.on && settings.trial.plans.includes(plan_id) && settings.trial.days > 0 && !on && (!had || !!had.allowed_again_at) && !subs.some((s) => s.period_start && s.provider !== "manual");
  // A plan given for free does not change what was bought.
  const bought = currentOf(subs.filter((s) => s.provider === "cashfree"), now, settings.plans.grace_days).on;
  const out = { plan_id, plan_name: plan.name, months: price.months, price_id: price.id, amount_paise: price.amount_paise, normal_paise: price.normal_paise ?? null, trial_days: trial ? settings.trial.days : 0, credit_days: 0, replaces: null };
  // Where numbers are checked, there is one trial for each of them.
  if (trial && (await numberSettings(env.DB)).on) {
    const mine = await provenOf(env.DB, user.id);
    if (!mine) out.needs_number = true;
    else if (!had && (await Promise.all(namesOf(mine).map(async (number) => env.DB.prepare("SELECT 1 AS x FROM trial_marks WHERE mark = ?").bind(await markOf(env, { number })).first()))).some(Boolean)) return quote(env, user, { plan_id, months, price_id }, false);
  }
  if (trial) return { ...out, first_charge_at: later(now, settings.trial.days), today_paise: 100, today_back: true };
  const paidTill = bought && ["active", "cancelled", "past_due"].includes(bought.status) && bought.period_end > now ? bought.period_end : null;
  if (bought) out.replaces = bought.id;
  if (paidTill && PLAN_IDS.indexOf(plan_id) <= PLAN_IDS.indexOf(bought.plan_id)) {
    // The same or a smaller plan begins when what is already paid for ends.
    return { ...out, first_charge_at: paidTill, today_paise: 100, today_back: true, starts_after: paidTill };
  }
  if (paidTill) {
    // A larger plan begins at once. What is left of the old one becomes extra days.
    const left = Date.parse(paidTill) - Date.parse(now), term = Date.parse(bought.period_end) - Date.parse(bought.period_start);
    const worth = term > 0 ? (bought.amount_paise * left) / term : 0;
    const days = (Date.parse(addMonths(now, price.months)) - Date.parse(now)) / DAY_MS;
    out.credit_days = Math.max(0, Math.floor((worth * days) / price.amount_paise));
  }
  return { ...out, first_charge_at: later(addMonths(now, price.months), out.credit_days), today_paise: price.amount_paise, today_back: false };
}

export const consentText = (q) => {
  const rs = (p) => `₹${rupees(p).toLocaleString("en-IN")}`, every = q.months === 1 ? "every month" : q.months === 12 ? "every year" : `every ${q.months} months`;
  const day = (d) => new Date(Date.parse(d) + 198e5).toISOString().slice(0, 10);
  return `${q.plan_name}: ${rs(q.amount_paise)} ${every} by UPI AutoPay, ${q.today_back ? `first on ${day(q.first_charge_at)}` : `now and next on ${day(q.first_charge_at)}`}, until cancelled.`;
};

export async function subscribe(env, user, body, origin, isAdmin) {
  if (body.agreed !== true) return errRes("Agree to the payments first.");
  const settings = await settingsOf(env.DB);
  const c = await gatewayOf(env);
  if (!c) return errRes("Payments are not set up yet.", 503);
  // Test payments cost nothing, so only the admin can make them; real ones open when the admin says so.
  if (c.mode === "sandbox" ? !isAdmin : !settings.plans.open) return errRes("Plans cannot be bought yet.", 403);
  const phone = phoneOf(user.phone);
  if (phone.length !== 10) return errRes("Add your mobile number in My details first.", 400, { needs_phone: true });
  const q = await quote(env, user, body);
  if (q.error) return errRes(q.error, 409, q.changed ? { price_changed: true } : {});
  if (q.needs_number) return errRes("Check your mobile number first.", 400, { needs_number: true });
  // Exactly what was on the screen, with its amounts and days, or it is shown again.
  if (body.agree !== consentText(q)) return errRes("Something has changed since. Look at it again.", 409, { price_changed: true });
  const ts = nowIso(), id = uid("sub");
  // A second tap goes on with the first one.
  const open = await env.DB.prepare("SELECT * FROM subscriptions WHERE user_id = ? AND status = 'pending' AND price_id = ? AND mode = ? AND session_id IS NOT NULL AND created_at > ? ORDER BY created_at DESC LIMIT 1")
    .bind(user.id, q.price_id, c.mode, new Date(Date.now() - 10 * 60000).toISOString()).first();
  const checkout = (session) => `${origin}/pay#${new URLSearchParams({ s: session, m: c.mode })}`;
  if (open?.consent_text === consentText(q)) return jsonRes({ ok: true, id: open.id, checkout: checkout(open.session_id) });
  // Written down before the payment company hears of it, so that none can be lost.
  await env.DB.batch([
    env.DB.prepare("UPDATE subscriptions SET status = 'failed', updated_at = ?, v = v + 1 WHERE user_id = ? AND status = 'pending' AND created_at < ?").bind(ts, user.id, later(ts, -1)),
    env.DB.prepare(`INSERT INTO subscriptions (id, user_id, plan_id, price_id, months, amount_paise, provider, mode, provider_id, status, autopay, trial_days, trial_ends_at,
        next_charge_at, credit_days, starts_after, replaces, consent_at, consent_text, created_at, updated_at)
      VALUES (?, ?, ?, ?, ?, ?, 'cashfree', ?, ?, 'pending', 'waiting', ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`)
      .bind(id, user.id, q.plan_id, q.price_id, q.months, q.amount_paise, c.mode, id, q.trial_days, q.trial_days ? q.first_charge_at : null,
        q.first_charge_at, q.credit_days, q.starts_after ?? null, q.replaces, ts, consentText(q), ts, ts),
  ]);
  const zone = (iso) => `${new Date(Date.parse(iso) + 198e5).toISOString().slice(0, 19)}+05:30`;
  try {
    const made = await cashfree(c, "POST", "/subscriptions", {
      subscription_id: id,
      customer_details: { customer_name: [user.first_name, user.surname].filter(Boolean).join(" ") || "My Bike rider", customer_email: user.email, customer_phone: phone },
      plan_details: {
        plan_name: `${q.plan_name} ${q.months}`, plan_type: "PERIODIC", plan_currency: "INR", plan_amount: rupees(q.amount_paise), plan_max_amount: rupees(q.amount_paise),
        plan_interval_type: q.months === 12 ? "YEAR" : "MONTH", plan_intervals: q.months === 12 ? 1 : q.months, plan_max_cycles: 120 / q.months,
      },
      authorization_details: { authorization_amount: rupees(q.today_paise), authorization_amount_refund: q.today_back, payment_methods: ["upi"] },
      subscription_meta: { return_url: `${origin}/pay/done` },
      subscription_first_charge_time: zone(q.first_charge_at),
      subscription_expiry_time: zone(addMonths(ts, 126)),
    }, id);
    if (!made.subscription_session_id) throw new GatewayError(200, "No session");
    await env.DB.prepare("UPDATE subscriptions SET session_id = ? WHERE id = ?").bind(made.subscription_session_id, id).run();
    // After "#", so that it is in no server's log.
    return jsonRes({ ok: true, id, checkout: checkout(made.subscription_session_id) });
  } catch (e) {
    logEvent("subscribe_failed", { error: String(e?.message || e).slice(0, 160) });
    await env.DB.prepare("UPDATE subscriptions SET status = 'failed', autopay = 'none', updated_at = ?, v = v + 1 WHERE id = ?").bind(nowIso(), id).run();
    return errRes("The payment page could not be opened. Try again.", 502);
  }
}

/** Ends the AutoPay of [sub] at the payment company. */
export async function stopAutoPay(env, sub) {
  const c = await gatewayOf(env, sub.mode);
  if (!c) throw new GatewayError(0, "No keys for this payment.");
  return endAutoPay(c, sub.id);
}

export async function handlePlan(request, env, user, path, method, isAdmin) {
  const mine = (id) => env.DB.prepare("SELECT * FROM subscriptions WHERE id = ? AND user_id = ?").bind(String(id || ""), user.id).first();
  if (method !== "POST") return errRes("Not found", 404);
  const body = await request.json().catch(() => ({}));
  // Someone whose account is paused can stop paying, not start.
  if (user.suspended_at && !["/api/plan/cancel", "/api/plan/check"].includes(path)) return errRes("This account is paused. Write to My Bike to open it again.", 403, { suspended: true });
  if (path === "/api/plan/quote") {
    const q = await quote(env, user, body);
    return q.error ? errRes(q.error, 409) : jsonRes({ ok: true, ...q, agree: consentText(q) });
  }
  if (path === "/api/plan/subscribe") return subscribe(env, user, body, new URL(request.url).origin, isAdmin);
  // Back from the UPI app: the payment company is asked, whatever the phone thinks.
  if (path === "/api/plan/check" || path === "/api/plan/cancel") {
    const sub = await mine(body.id);
    if (!sub || sub.provider !== "cashfree") return errRes("This plan is no longer here.", 404);
    try {
      if (path.endsWith("cancel")) {
        await stopAutoPay(env, sub);
      }
      const now = await reconcile(env, sub, { quiet: true });
      await tellPerson(env, user.id);
      return jsonRes({ ok: true, status: now.status, autopay: now.autopay });
    } catch (e) {
      logEvent("plan_check_failed", { error: String(e?.message || e).slice(0, 160) });
      return errRes("Payments cannot be reached right now. Try again.", 502);
    }
  }
  return errRes("Not found", 404);
}

/** What the app shows on "My plan". [used] says how much of each limit is gone. */
export async function planPage(DB, policy, { userId, isAdmin, used, mode }) {
  const settings = await settingsOf(DB), catalog = forSale(await catalogOf(DB));
  const open = settings.plans.open === true && mode === "live";
  const show = open || (isAdmin && mode === "sandbox");
  const had = await DB.prepare("SELECT allowed_again_at FROM trials WHERE user_id = ?").bind(userId).first();
  const tidy = (s) => s && { id: s.id, plan_id: s.plan_id, name: names[s.plan_id], status: s.status, autopay: s.autopay, months: s.months, amount_paise: s.amount_paise, trial_ends_at: s.trial_ends_at, period_end: s.period_end, next_charge_at: s.next_charge_at, starts_after: s.starts_after, gift: s.provider === "manual", test: s.mode === "sandbox" };
  // Every AutoPay that can still take money is shown, so that it can be stopped.
  const running = (await DB.prepare("SELECT * FROM subscriptions WHERE user_id = ? AND provider = 'cashfree' AND autopay IN ('active', 'paused', 'on_hold') ORDER BY created_at DESC LIMIT 10").bind(userId).all()).results || [];
  const names = Object.fromEntries(((await DB.prepare("SELECT id, name FROM plans").all()).results || []).map((p) => [p.id, p.name]));
  const pays = (await DB.prepare("SELECT id, kind, amount_paise, status, failure, paid_at, due_at, created_at, refunded_paise, receipt_no, mode, subscription_id FROM payments WHERE user_id = ? ORDER BY COALESCE(paid_at, due_at, created_at) DESC LIMIT 60").bind(userId).all()).results || [];
  return {
    ok: true, enforced: policy.enforced && !isAdmin, super_admin: isAdmin === true, can_buy: show, test_mode: mode === "sandbox", stopped: policy.stopped,
    current: tidy(policy.current), next: tidy(policy.next), autopays: running.map(tidy), valid_until: policy.until,
    features: Object.entries(FEATURES).map(([id, [name, unit]]) => ({ id, name, unit: unit || null, on: !policy.enforced || isAdmin || policy.features[id].on, limit: policy.enforced && !isAdmin ? policy.features[id].limit : null, used: used[id] ?? null })),
    // What is left when the plan ends while the phone is offline.
    without: Object.entries(columnOf(settings.features, "none")).filter(([, f]) => f.on).map(([id]) => id),
    plans: show || (policy.enforced && settings.plans.open) ? catalog.map((p) => ({ ...p, features: columnOf(settings.features, p.id) })) : [],
    trial: settings.trial.on && (!had || had.allowed_again_at) && !policy.current ? { days: settings.trial.days, plans: settings.trial.plans } : null,
    payments: pays,
  };
}

// ---------- Messages from Cashfree ----------
export async function handleWebhook(request, env) {
  const raw = await request.text(), stamp = request.headers.get("x-webhook-timestamp") || "", said = request.headers.get("x-webhook-signature") || "";
  const known = [await gatewayOf(env, "live"), await gatewayOf(env, "sandbox")].filter(Boolean);
  if (!known.length) return errRes("Not set up", 503);
  let c = null;
  for (const k of known) if (stamp && timingSafeEq(await signatureOf(k.client_secret, stamp, raw), said)) c = k;
  if (!c) return errRes("Wrong signature", 401);
  const at = Number(stamp) > 1e11 ? Number(stamp) : Number(stamp) * 1000;
  // An old message sent again by someone else changes nothing anyway, but there is no reason to take it.
  if (Number.isFinite(at) && Math.abs(Date.now() - at) > 7 * DAY_MS) return errRes("Too old", 401);
  const m = safeJsonParse(raw, null);
  if (!m?.type) return errRes("Not a message", 400);
  const d = m.data || {}, subject = String(d.subscription_id || d.subscription_details?.subscription_id || "");
  const id = [...new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(raw)))].map((b) => b.toString(16).padStart(2, "0")).join("");
  // What is kept says what happened, not who the customer or their bank is.
  const kept = JSON.stringify({ type: m.type, event_time: m.event_time, subscription_id: subject, status: d.subscription_details?.subscription_status, payment_id: d.cf_payment_id, payment_status: d.payment_status, amount: d.payment_amount, refund: d.refund_id && { id: d.refund_id, status: d.refund_status, amount: d.refund_amount }, failure: d.failure_details?.failure_reason });
  await env.DB.prepare("INSERT OR IGNORE INTO payment_events (id, type, subject, event_at, body_json, received_at) VALUES (?, ?, ?, ?, ?, ?)")
    .bind(id, String(m.type).slice(0, 80), subject || null, String(m.event_time || "").slice(0, 40) || null, kept, nowIso()).run();
  const sub = subject && (await env.DB.prepare("SELECT * FROM subscriptions WHERE id = ?").bind(subject).first());
  if (!sub || sub.mode !== c.mode) return jsonRes({ ok: true, known: false });
  // Also when it came before: the first time may have failed half way. An error makes them send it again.
  try {
    if (String(m.type).includes("REFUND")) await checkRefunds(env, sub);
    await reconcile(env, sub);
  } finally {
    // What is known by now counts, also when something else is still open.
    await tellPerson(env, sub.user_id);
  }
  return jsonRes({ ok: true });
}

// ---------- Refunds ----------
const refundStatus = (s) => (s === "SUCCESS" ? "done" : ["CANCELLED", "FAILED"].includes(s) ? "failed" : "waiting");
async function countRefunds(DB, paymentId) {
  await DB.prepare("UPDATE payments SET refunded_paise = (SELECT COALESCE(SUM(amount_paise), 0) FROM refunds WHERE payment_id = ?1 AND status = 'done'), updated_at = ?2 WHERE id = ?1").bind(paymentId, nowIso()).run();
}
const sendRefund = (c, subId, r) => cashfree(c, "POST", `/subscriptions/${encodeURIComponent(subId)}/refunds`,
  { subscription_id: subId, cf_payment_id: r.payment_id, refund_id: r.id, refund_amount: rupees(r.amount_paise), refund_note: r.note || "Refund", refund_speed: "STANDARD" }, r.id);
const refused = (e) => e instanceof GatewayError && e.status >= 400 && e.status < 500 && ![401, 403, 408, 409, 429].includes(e.status);

export async function checkRefunds(env, sub) {
  const open = (await env.DB.prepare("SELECT r.* FROM refunds r JOIN payments p ON p.id = r.payment_id WHERE p.subscription_id = ? AND r.status = 'waiting'").bind(sub.id).all()).results || [];
  const c = open.length ? await gatewayOf(env, sub.mode) : null;
  if (open.length && !c) throw new GatewayError(0, "No keys for this payment.");
  for (const r of open) {
    let status;
    try {
      const now = await cashfree(c, "GET", `/subscriptions/${encodeURIComponent(sub.id)}/refunds/${encodeURIComponent(r.id)}`).catch((e) => {
        // It never arrived, so it is sent again under its own id.
        if (e instanceof GatewayError && e.status === 404) return sendRefund(c, sub.id, r);
        throw e;
      });
      status = refundStatus(now.refund_status);
    } catch (e) {
      // It is there already under this id, only not to be seen yet.
      if (e instanceof GatewayError && e.status === 409) continue;
      if (!refused(e)) throw e;
      status = "failed";
    }
    await env.DB.prepare("UPDATE refunds SET status = ?, updated_at = ? WHERE id = ?").bind(status, nowIso(), r.id).run();
    await countRefunds(env.DB, r.payment_id);
  }
}
/** [once] is the phone's own id for this refund: sent twice, it is still one. */
export async function refund(env, payment, amountPaise, note, once) {
  const more = { error: "That is more than was paid." };
  if (payment.status !== "paid" || !Number.isInteger(amountPaise) || amountPaise <= 0) return more;
  const c = await gatewayOf(env, payment.mode);
  if (!c) return { error: "Payments are not set up." };
  const id = /^[A-Za-z0-9-]{8,60}$/.test(once || "") ? `rfd_${once}` : uid("rfd"), ts = nowIso();
  // Counted and written in one step, so that two at the same moment cannot both fit.
  const made = await env.DB.prepare(`INSERT INTO refunds (id, payment_id, amount_paise, status, note, created_at, updated_at)
    SELECT ?1, ?2, ?3, 'waiting', ?4, ?5, ?5 WHERE NOT EXISTS (SELECT 1 FROM refunds WHERE id = ?1)
      AND ?3 + (SELECT COALESCE(SUM(amount_paise), 0) FROM refunds WHERE payment_id = ?2 AND status <> 'failed') <= (SELECT amount_paise FROM payments WHERE id = ?2 AND status = 'paid')`)
    .bind(id, payment.id, amountPaise, note, ts).run();
  if (!made.meta.changes) {
    const same = await env.DB.prepare("SELECT status FROM refunds WHERE id = ? AND payment_id = ? AND amount_paise = ?").bind(id, payment.id, amountPaise).first();
    return !same ? more : same.status === "failed" ? { error: "Cashfree refused the refund." } : { id, again: true };
  }
  try {
    const r = await sendRefund(c, payment.subscription_id, { id, payment_id: payment.id, amount_paise: amountPaise, note });
    await env.DB.prepare("UPDATE refunds SET status = ?, updated_at = ? WHERE id = ?").bind(refundStatus(r.refund_status), nowIso(), id).run();
  } catch (e) {
    // Refused for certain; anything else may still have gone through and is asked about later.
    if (refused(e)) {
      await env.DB.prepare("UPDATE refunds SET status = 'failed', updated_at = ? WHERE id = ?").bind(nowIso(), id).run();
      return { error: "Cashfree refused the refund." };
    }
  }
  await countRefunds(env.DB, payment.id);
  return { id };
}

// ---------- The page that opens the UPI app ----------
export const PAY_PAGE = `<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width"><title>My Bike</title>
<body style="font-family:-apple-system,Segoe UI,Roboto,sans-serif;max-width:420px;margin:0 auto;padding:48px 20px;color:#111315">
<h1 style="font-size:26px">Setting up AutoPay</h1><p id="t" style="font-size:16px;line-height:1.5;color:#5f636b">Opening the payment page of Cashfree. My Bike never sees or asks for your UPI PIN.</p>
<script src="https://sdk.cashfree.com/js/v3/cashfree.js"></script><script src="/pay.js"></script>`;
export const PAY_SCRIPT = `const q = new URLSearchParams(location.hash.slice(1)), t = document.getElementById("t");
const stop = () => { t.textContent = "The payment page did not open. Go back to My Bike and try again."; };
try {
  Cashfree({ mode: q.get("m") === "live" ? "production" : "sandbox" })
    .subscriptionsCheckout({ subsSessionId: q.get("s"), redirectTarget: "_self" }).then((r) => { if (r && r.error) stop(); }, stop);
} catch (e) { stop(); }`;
export const PAID_PAGE = `<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width"><title>My Bike</title>
<body style="font-family:-apple-system,Segoe UI,Roboto,sans-serif;max-width:420px;margin:0 auto;padding:48px 20px;color:#111315">
<h1 style="font-size:26px">Go back to My Bike</h1><p style="font-size:16px;line-height:1.5;color:#5f636b">The app checks with the bank whether AutoPay is set up and then shows your plan.</p>`;
export { COLUMNS };
