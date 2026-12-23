// Plans, what each of them opens, the free trial and AutoPay.
//
// Nothing here decides a price or who gets what: the admin does, and until the admin switches
// plans on, everyone has everything. Whether someone has paid is only ever read from the
// payment company itself; a message from it just says that it is time to look.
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
  limits: { ai_per_user_day: 30, maps_per_user_day: 60 },
  budgets: { month_paise: null, day_paise: null, ai_month_paise: null, maps_month_paise: null, storage_mb: null, marks: [50, 75, 90, 100], hard: { claude: false, google: false }, spike_factor: 3, spike_paise: 5000 },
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
  return ["active", "past_due", "cancelled"].includes(sub.status) && !!sub.period_end && now < later(sub.period_end, sub.status === "cancelled" ? 0 : graceDays);
}
const rank = (s) => PLAN_IDS.indexOf(s.plan_id);

/** The subscription that counts now, and one that is still being set up. */
export function currentOf(subs, now, graceDays) {
  const on = subs.filter((s) => hasAccess(s, now, graceDays)).sort((a, b) => rank(b) - rank(a) || b.created_at.localeCompare(a.created_at))[0] ?? null;
  const next = subs.filter((s) => ["pending", "scheduled"].includes(s.status)).sort((a, b) => b.created_at.localeCompare(a.created_at))[0] ?? null;
  return { on, next };
}

/** Everything that decides what [userId] may do, read in one go. */
export async function policyOf(DB, userId) {
  const [settings, subs, user] = [
    await settingsOf(DB),
    (await DB.prepare("SELECT * FROM subscriptions WHERE user_id = ? AND status NOT IN ('failed', 'ended') ORDER BY created_at DESC LIMIT 20").bind(userId).all()).results || [],
    await DB.prepare("SELECT suspended_at FROM users WHERE id = ?").bind(userId).first(),
  ];
  const now = nowIso(), { on, next } = currentOf(subs, now, settings.plans.grace_days);
  const trial = on?.status === "trial";
  const column = !on ? "none" : trial && settings.features.trial ? "trial" : on.plan_id;
  const stopped = Object.keys(settings.stopped).filter((s) => settings.stopped[s] > now);
  return {
    enforced: settings.plans.enforced === true,
    suspended: !!user?.suspended_at,
    plan: on?.plan_id ?? null,
    current: on, next,
    features: columnOf(settings.features, column),
    stopped,
    limits: settings.limits,
    v: settings.catalog.v,
    // A phone works with what it knows until then, also without internet.
    until: on ? later(on.status === "trial" ? on.trial_ends_at : on.period_end, settings.plans.grace_days) : null,
  };
}

/** What is asked for with each address. Reading, correcting and deleting one's own records is never refused. */
export function featureFor(path, method) {
  if (method !== "POST") return path === "/api/places/search" || path === "/api/geocode" ? "routes" : path === "/api/backup/export" ? "backup" : null;
  if (/^\/api\/rides\/[^/]+\/expenses$/.test(path)) return "expenses";
  return { "/api/bikes": "bikes", "/api/fuel": "fuel", "/api/expenses": "expenses", "/api/income": "income", "/api/maintenance": "maintenance",
    "/api/documents": "documents", "/api/services": "reminders", "/api/rides/start": "gps", "/api/routes/compute": "routes", "/api/sufi/ask": "sufi",
    "/api/ai/parse-voice": "voice", "/api/ai/analyze": "analytics", "/api/media/upload": "storage" }[path] ?? null;
}
/** Services that cost money for every use, so that a spending limit can stop them. */
export const paidService = (path) => (/^\/api\/(sufi\/ask|ai\/(ocr|parse-voice|analyze))$/.test(path) ? "claude" : /^\/api\/(places\/search|geocode|routes\/compute)$/.test(path) ? "google" : null);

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

/** The saved credentials: {client_id, client_secret, mode}. The mode is part of them, so test keys cannot reach real money. */
export async function gatewayOf(env) {
  const { key, enabled } = await getIntegrationSecret(env, "cashfree");
  const c = key && enabled ? safeJsonParse(key, null) : null;
  return c?.client_id && c.client_secret && HOSTS[c.mode] ? c : null;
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

/**
 * What [sub] is now, from what the payment company says about it. Worked out from the whole
 * of it every time, so the order and number of its messages do not matter.
 *
 * [payments] are ours: {kind, amount_paise, status, paid_at, due_at, refunded_paise}.
 */
export function stateOf(sub, provider, payments, now) {
  const paid = payments.filter((p) => p.status === "paid" && p.refunded_paise < p.amount_paise && (p.kind === "charge" || p.amount_paise >= sub.amount_paise))
    .sort((a, b) => a.paid_at.localeCompare(b.paid_at));
  const agreed = provider.status === "ACTIVE" || ["PAUSED", "CUSTOMER_PAUSED", "ON_HOLD", ...OVER].includes(provider.status);
  const autopay = provider.status === "ACTIVE" ? "active" : ["PAUSED", "CUSTOMER_PAUSED"].includes(provider.status) ? "paused"
    : provider.status === "ON_HOLD" ? "on_hold" : OVER.includes(provider.status) ? "cancelled" : provider.status === "LINK_EXPIRED" ? "none" : "waiting";
  const out = { autopay, next_charge_at: autopay === "active" ? provider.next_charge_at ?? sub.next_charge_at : null, period_start: null, period_end: null };
  if (paid.length) {
    // Each payment is for one more term after the first one.
    out.period_start = addMonths(paid[0].paid_at, sub.months * (paid.length - 1));
    out.period_end = later(addMonths(paid[0].paid_at, sub.months * paid.length), sub.credit_days || 0);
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

/** Asks the payment company how [sub] stands and saves it. Returns the subscription as it now is. */
export async function reconcile(env, sub) {
  if (sub.provider !== "cashfree") return sub;
  const c = await gatewayOf(env);
  if (!c || c.mode !== sub.mode) throw new GatewayError(0, "No keys for this payment.");
  const at = encodeURIComponent(sub.id);
  const [s, list] = [await cashfree(c, "GET", `/subscriptions/${at}`), await cashfree(c, "GET", `/subscriptions/${at}/payments`)];
  const DB = env.DB, ts = nowIso(), rows = Array.isArray(list) ? list : list.payments || [];
  const stmts = [];
  for (const p of rows) {
    const kind = p.payment_type === "AUTH" ? "auth" : "charge", status = payStatus(p.payment_status);
    const paise = Math.round(Number(p.payment_amount) * 100);
    if (!Number.isFinite(paise)) continue;
    const when = toIso(p.payment_initiated_date) || ts;
    stmts.push(DB.prepare(`INSERT INTO payments (id, subscription_id, user_id, mode, kind, amount_paise, status, failure, due_at, paid_at, created_at, updated_at)
      VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?11)
      ON CONFLICT (id) DO UPDATE SET status = CASE WHEN payments.status = 'paid' THEN 'paid' ELSE excluded.status END, failure = excluded.failure,
        due_at = excluded.due_at, paid_at = COALESCE(payments.paid_at, excluded.paid_at), updated_at = excluded.updated_at`)
      .bind(String(p.cf_payment_id || p.payment_id), sub.id, sub.user_id, sub.mode, kind, paise, status, status === "failed" ? String(p.failure_details?.failure_reason || "").slice(0, 160) : null,
        toIso(p.payment_schedule_date), status === "paid" ? [when, toIso(p.payment_schedule_date) || when].sort()[1] : null, ts));
  }
  // A number for the receipt, once, in the order the payments came in.
  stmts.push(DB.prepare(`UPDATE payments SET receipt_no = (SELECT COALESCE(MAX(receipt_no), 0) + 1 FROM payments)
    WHERE id = (SELECT id FROM payments WHERE subscription_id = ? AND status = 'paid' AND receipt_no IS NULL AND (kind = 'charge' OR amount_paise > 100) ORDER BY paid_at LIMIT 1)`).bind(sub.id));
  await DB.batch(stmts);
  const mine = (await DB.prepare("SELECT * FROM payments WHERE subscription_id = ?").bind(sub.id).all()).results || [];
  const next = stateOf(sub, { status: s.subscription_status, next_charge_at: toIso(s.next_schedule_date) }, mine, ts);
  if (next.status === "trial" && sub.status !== "trial") {
    // Only the first one of a person counts, however many are agreed to at once.
    await DB.prepare(`INSERT INTO trials (user_id, subscription_id, started_at) VALUES (?1, ?2, ?3)
      ON CONFLICT (user_id) DO UPDATE SET subscription_id = excluded.subscription_id, started_at = excluded.started_at, allowed_again_at = NULL WHERE trials.allowed_again_at IS NOT NULL`)
      .bind(sub.user_id, sub.id, ts).run();
    const t = await DB.prepare("SELECT subscription_id FROM trials WHERE user_id = ?").bind(sub.user_id).first();
    if (t?.subscription_id !== sub.id) {
      await cashfree(c, "POST", `/subscriptions/${at}/manage`, { subscription_id: sub.id, action: "CANCEL" }).catch(() => {});
      next.status = "failed";
      next.autopay = "cancelled";
    }
  }
  await DB.prepare("UPDATE subscriptions SET status = ?, autopay = ?, period_start = ?, period_end = ?, next_charge_at = ?, updated_at = ?, checked_at = ? WHERE id = ?")
    .bind(next.status, next.autopay, next.period_start, next.period_end, next.next_charge_at, ts, ts, sub.id).run();
  if (["trial", "active", "scheduled"].includes(next.status) && next.autopay === "active") await stopOthers(env, c, sub);
  return { ...sub, ...next };
}

/**
 * A person is charged for one plan only: the last one they agreed to. What was paid for an
 * earlier one stays usable.
 */
async function stopOthers(env, c, sub) {
  const { results } = await env.DB.prepare(`SELECT * FROM subscriptions WHERE user_id = ? AND id <> ? AND provider = 'cashfree' AND mode = ?
    AND created_at <= ? AND autopay IN ('active', 'paused', 'on_hold')`).bind(sub.user_id, sub.id, sub.mode, sub.created_at).all();
  for (const old of results || []) {
    await cashfree(c, "POST", `/subscriptions/${encodeURIComponent(old.id)}/manage`, { subscription_id: old.id, action: "CANCEL" }, `${old.id}-cancel`);
    await reconcile(env, old);
  }
}

/** Tells a person's own object, and through it their open apps, that their plan changed. */
export const tellPerson = (env, userId) =>
  env.USERS.get(env.USERS.idFromName(userId)).fetch(new Request("https://bike-api/internal/plan-changed", { method: "POST", headers: { "X-Internal-User": userId } }))
    .catch((e) => logEvent("plan_not_told", { error: String(e?.message || e).slice(0, 120) }));

// ---------- What a customer does ----------
const phoneOf = (v) => String(v || "").replace(/\D/g, "").slice(-10);

/** What someone would agree to, worked out here and shown before anything is agreed. */
export async function quote(env, user, { plan_id, months, price_id }) {
  const settings = await settingsOf(env.DB);
  const plan = forSale(await catalogOf(env.DB)).find((p) => p.id === plan_id);
  const price = plan?.prices.find((p) => p.months === Number(months));
  if (!price) return { error: "This plan is not available right now." };
  if (price_id && price.id !== price_id) return { error: "The price has just changed. Look at it again.", changed: true };
  const now = nowIso();
  const subs = (await env.DB.prepare("SELECT * FROM subscriptions WHERE user_id = ?").bind(user.id).all()).results || [];
  const { on } = currentOf(subs, now, settings.plans.grace_days);
  const had = await env.DB.prepare("SELECT allowed_again_at FROM trials WHERE user_id = ?").bind(user.id).first();
  const trial = settings.trial.on && settings.trial.plans.includes(plan_id) && settings.trial.days > 0 && !on && (!had || !!had.allowed_again_at) && !subs.some((s) => s.period_start && s.provider !== "manual");
  const out = { plan_id, plan_name: plan.name, months: price.months, price_id: price.id, amount_paise: price.amount_paise, normal_paise: price.normal_paise ?? null, trial_days: trial ? settings.trial.days : 0, credit_days: 0, replaces: null };
  if (trial) return { ...out, first_charge_at: later(now, settings.trial.days), today_paise: 100, today_back: true };
  const paidTill = on && on.provider === "cashfree" && ["active", "cancelled", "past_due"].includes(on.status) && on.period_end > now ? on.period_end : null;
  if (on?.provider === "cashfree") out.replaces = on.id;
  if (paidTill && PLAN_IDS.indexOf(plan_id) <= PLAN_IDS.indexOf(on.plan_id)) {
    // The same or a smaller plan begins when what is already paid for ends.
    return { ...out, first_charge_at: paidTill, today_paise: 100, today_back: true, starts_after: paidTill };
  }
  if (paidTill) {
    // A larger plan begins at once. What is left of the old one becomes extra days.
    const left = Date.parse(paidTill) - Date.parse(now), term = Date.parse(on.period_end) - Date.parse(on.period_start);
    const worth = term > 0 ? (on.amount_paise * left) / term : 0;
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
  const ts = nowIso(), id = uid("sub");
  // A second tap goes on with the first one.
  const open = await env.DB.prepare("SELECT * FROM subscriptions WHERE user_id = ? AND status = 'pending' AND price_id = ? AND mode = ? AND session_id IS NOT NULL AND created_at > ? ORDER BY created_at DESC LIMIT 1")
    .bind(user.id, q.price_id, c.mode, new Date(Date.now() - 10 * 60000).toISOString()).first();
  const checkout = (session) => `${origin}/pay#${new URLSearchParams({ s: session, m: c.mode })}`;
  if (open) return jsonRes({ ok: true, id: open.id, checkout: checkout(open.session_id) });
  // Written down before the payment company hears of it, so that none can be lost.
  await env.DB.batch([
    env.DB.prepare("UPDATE subscriptions SET status = 'failed', updated_at = ? WHERE user_id = ? AND status = 'pending' AND created_at < ?").bind(ts, user.id, later(ts, -1)),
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
    await env.DB.prepare("UPDATE subscriptions SET status = 'failed', autopay = 'none', updated_at = ? WHERE id = ?").bind(nowIso(), id).run();
    return errRes("The payment page could not be opened. Try again.", 502);
  }
}

export async function handlePlan(request, env, user, path, method, isAdmin) {
  const mine = (id) => env.DB.prepare("SELECT * FROM subscriptions WHERE id = ? AND user_id = ?").bind(String(id || ""), user.id).first();
  if (method !== "POST") return errRes("Not found", 404);
  const body = await request.json().catch(() => ({}));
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
        const c = await gatewayOf(env);
        if (!c || c.mode !== sub.mode) return errRes("Payments cannot be reached right now. Try again.", 503);
        await cashfree(c, "POST", `/subscriptions/${encodeURIComponent(sub.id)}/manage`, { subscription_id: sub.id, action: "CANCEL" }, `${sub.id}-cancel`);
      }
      const now = await reconcile(env, sub);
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
  const names = Object.fromEntries(((await DB.prepare("SELECT id, name FROM plans").all()).results || []).map((p) => [p.id, p.name]));
  const pays = (await DB.prepare("SELECT id, kind, amount_paise, status, failure, paid_at, due_at, created_at, refunded_paise, receipt_no, mode, subscription_id FROM payments WHERE user_id = ? ORDER BY COALESCE(paid_at, due_at, created_at) DESC LIMIT 60").bind(userId).all()).results || [];
  return {
    ok: true, enforced: policy.enforced && !isAdmin, super_admin: isAdmin === true, can_buy: show, test_mode: mode === "sandbox",
    current: tidy(policy.current), next: tidy(policy.next), valid_until: policy.until,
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
  const c = await gatewayOf(env);
  if (!c) return errRes("Not set up", 503);
  if (!stamp || !timingSafeEq(await signatureOf(c.client_secret, stamp, raw), said)) return errRes("Wrong signature", 401);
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
  if (!sub) return jsonRes({ ok: true, known: false });
  // Also when it came before: the first time may have failed half way. An error makes them send it again.
  if (String(m.type).includes("REFUND")) await checkRefunds(env, c, sub);
  await reconcile(env, sub);
  await tellPerson(env, sub.user_id);
  return jsonRes({ ok: true });
}

// ---------- Refunds ----------
const refundStatus = (s) => (s === "SUCCESS" ? "done" : ["CANCELLED", "FAILED"].includes(s) ? "failed" : "waiting");
async function countRefunds(DB, paymentId) {
  await DB.prepare("UPDATE payments SET refunded_paise = (SELECT COALESCE(SUM(amount_paise), 0) FROM refunds WHERE payment_id = ?1 AND status = 'done'), updated_at = ?2 WHERE id = ?1").bind(paymentId, nowIso()).run();
}
export async function checkRefunds(env, c, sub) {
  const open = (await env.DB.prepare("SELECT r.* FROM refunds r JOIN payments p ON p.id = r.payment_id WHERE p.subscription_id = ? AND r.status = 'waiting'").bind(sub.id).all()).results || [];
  for (const r of open) {
    const now = await cashfree(c, "GET", `/subscriptions/${encodeURIComponent(sub.id)}/refunds/${encodeURIComponent(r.id)}`);
    await env.DB.prepare("UPDATE refunds SET status = ?, updated_at = ? WHERE id = ?").bind(refundStatus(now.refund_status), nowIso(), r.id).run();
    await countRefunds(env.DB, r.payment_id);
  }
}
export async function refund(env, payment, amountPaise, note) {
  const taken = (await env.DB.prepare("SELECT COALESCE(SUM(amount_paise), 0) AS n FROM refunds WHERE payment_id = ? AND status <> 'failed'").bind(payment.id).first()).n;
  if (payment.status !== "paid" || !Number.isInteger(amountPaise) || amountPaise <= 0 || amountPaise > payment.amount_paise - taken) return { error: "That is more than was paid." };
  const c = await gatewayOf(env);
  if (!c || c.mode !== payment.mode) return { error: "Payments are not set up." };
  const id = uid("rfd"), ts = nowIso();
  await env.DB.prepare("INSERT INTO refunds (id, payment_id, amount_paise, status, note, created_at, updated_at) VALUES (?, ?, ?, 'waiting', ?, ?, ?)").bind(id, payment.id, amountPaise, note, ts, ts).run();
  try {
    const r = await cashfree(c, "POST", `/subscriptions/${encodeURIComponent(payment.subscription_id)}/refunds`,
      { subscription_id: payment.subscription_id, cf_payment_id: payment.id, refund_id: id, refund_amount: rupees(amountPaise), refund_note: note || "Refund", refund_speed: "STANDARD" }, id);
    await env.DB.prepare("UPDATE refunds SET status = ?, updated_at = ? WHERE id = ?").bind(refundStatus(r.refund_status), nowIso(), id).run();
  } catch (e) {
    // Refused for certain; anything else may still have gone through and is asked about later.
    if (e instanceof GatewayError && e.status >= 400 && e.status < 500) {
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
