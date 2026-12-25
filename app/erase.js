// Deleting. People can empty their records and start afresh, or delete their account with
// everything in it. Both can be taken back for some days, longer for those who pay, unless
// they ask for it to be gone at once. Then nothing is left, here or in the file store.
//
// The records wait inside the person's own object, in tables named "gone_...", where nothing
// else reads them. An account that waits is closed: nobody is signed in and its links are over.
import { currentOf, settingsOf } from "./plans.js";
import { hashOf } from "./shares.js";
import { errRes, jsonRes, logEvent, nowIso, toHex } from "./user_api.js";

/** How many days it can be taken back. */
export const KEEP_DAYS = { free: 7, paid: 90 };
export const daysFor = (current) => (isPaying(current) ? KEEP_DAYS.paid : KEEP_DAYS.free);
/** Someone who pays with their own money now; not a trial, a gift or a test. */
export const isPaying = (current) => !!current && current.provider === "cashfree" && current.mode === "live" && current.status !== "trial";
export async function currentPlan(DB, userId) {
  const { results } = await DB.prepare("SELECT * FROM subscriptions WHERE user_id = ? AND status NOT IN ('failed', 'ended') ORDER BY created_at DESC LIMIT 20").bind(userId).all();
  return currentOf(results || [], nowIso(), (await settingsOf(DB)).plans.grace_days).on;
}

/** What waits, each after what it belongs to. */
const WAITS = ["bikes", "vendors", "items", "readings", "rides", "fuel_logs", "ride_jobs", "ride_expenses", "income_entries", "maintenance_bills", "maintenance_items", "documents",
  "service_schedules", "saved_places", "route_traces", "journeys", "people", "people_money", "sufi_chats", "sufi_messages", "sufi_memory", "media_files"];
const ID = { media_files: "key" };
/** What the first account's records were copied from. The keys everyone's app uses are not among them. */
const LEGACY_COPY = ["bikes", "readings", "rides", "ride_jobs", "ride_expenses", "income_entries", "fuel_logs", "vendors", "items", "maintenance_bills", "maintenance_items", "documents",
  "service_schedules", "saved_places", "audit_logs", "media_files", "route_traces", "ai_usage_logs", "sync_conflicts"];
/** Of no use to anyone later. */
const DROPS = ["share_points", "shares", "sync_conflicts", "audit_logs", "idempotency_keys"];
/** Stays with the vehicle when that is kept. */
const WITH_BIKE = ["bikes", "documents", "people"];
/** Files that a kept record still shows. */
const SHOWN = ["SELECT photo_key FROM bikes WHERE photo_key IS NOT NULL", "SELECT file_key FROM documents WHERE file_key IS NOT NULL", "SELECT back_file_key FROM documents WHERE back_file_key IS NOT NULL"].join(" UNION ");
/** Files in what someone wrote to My Bike: that is about the app, not one of their records. */
const WRITTEN = "SELECT j.value FROM reports r, json_each(r.photos_json) j";
const COUNTS = {
  trips: "SELECT COUNT(*) AS n FROM rides", petrol: "SELECT COUNT(*) AS n FROM fuel_logs", bills: "SELECT COUNT(*) AS n FROM maintenance_bills",
  expenses: "SELECT COUNT(*) AS n FROM ride_expenses", income: "SELECT (SELECT COUNT(*) FROM income_entries) + (SELECT COUNT(*) FROM ride_jobs) AS n", services: "SELECT COUNT(*) AS n FROM service_schedules",
  journeys: "SELECT COUNT(*) AS n FROM journeys", documents: "SELECT COUNT(*) AS n FROM documents", photos: "SELECT COUNT(*) AS n FROM media_files",
  vehicles: "SELECT COUNT(*) AS n FROM bikes WHERE is_active = 1", people: "SELECT COUNT(*) AS n FROM people WHERE gone_at IS NULL",
};

const waiting = (DB, userId, kind) => DB.prepare("SELECT * FROM deletions WHERE user_id = ? AND kind = ?").bind(userId, kind).first();
const wait = (DB, userId, kind, by, days) => DB.prepare("INSERT OR REPLACE INTO deletions (user_id, kind, asked_by, asked_at, erase_at) VALUES (?, ?, ?, ?, ?)")
  .bind(userId, kind, by, nowIso(), new Date(Date.now() + days * 864e5).toISOString());

/** The part that lives in the person's own object. */
export class Erase {
  constructor(storage, env) {
    this.storage = storage;
    this.sql = storage.sql;
    this.env = env;
  }
  rows(query, ...args) { return this.sql.exec(query, ...args).toArray(); }
  columns(table) { return this.rows(`PRAGMA table_info(${table})`).map((c) => c.name); }
  has(table) { return this.rows("SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?", table).length > 0; }

  counts() { return Object.fromEntries(Object.entries(COUNTS).map(([k, q]) => [k, Number(this.rows(q)[0].n)])); }
  busy() { return this.rows("SELECT 1 FROM rides WHERE status = 'open'").length > 0; }

  /** Everything goes to where it waits. With [keep] the vehicles stay, with their papers and people. */
  setAside(keep, photo) {
    this.storage.transactionSync(() => {
      const now = nowIso(), bikes = keep ? this.asTheyAre() : [];
      for (const t of WAITS) {
        const id = ID[t] || "id", gone = `gone_${t}`;
        const of = t === "media_files" ? ` WHERE key <> ? AND key NOT IN (${WRITTEN})${keep ? ` AND key NOT IN (${SHOWN})` : ""}` : "", args = t === "media_files" ? [photo || ""] : [];
        // Whatever waits from an earlier time waits on together with this.
        if (!this.has(gone)) this.rows(`CREATE TABLE ${gone} AS SELECT * FROM ${t}${of ? " WHERE 0" : ""}`);
        const theirs = this.columns(gone), mine = this.columns(t);
        for (const c of mine) if (!theirs.includes(c)) this.rows(`ALTER TABLE ${gone} ADD COLUMN ${c}`);
        this.rows(`INSERT INTO ${gone} (${mine.join(", ")}) SELECT ${mine.join(", ")} FROM ${t}${of || " WHERE 1"} AND ${id} NOT IN (SELECT ${id} FROM ${gone})`, ...args);
      }
      this.rows(`DELETE FROM media_files WHERE key <> ? AND key NOT IN (${WRITTEN})${keep ? ` AND key NOT IN (${SHOWN})` : ""}`, photo || "");
      for (const t of DROPS) this.rows(`DELETE FROM ${t}`);
      for (const t of [...WAITS].reverse()) if (t !== "media_files" && !(keep && WITH_BIKE.includes(t))) this.rows(`DELETE FROM ${t}`);
      // The meter goes on from where it stands.
      for (const b of bikes) this.rows("UPDATE bikes SET initial_odo_m = ?, virtual_odo_base_m = ?, initial_fuel_ml = NULL, parked_json = NULL, updated_at = ? WHERE id = ?", b.odo, b.virtual, now, b.id);
    });
  }
  asTheyAre() {
    return this.rows("SELECT id, initial_odo_m, virtual_odo_base_m FROM bikes").map((b) => {
      const last = this.rows("SELECT odo_m, reading_at FROM readings WHERE bike_id = ? ORDER BY odo_m DESC, reading_at DESC LIMIT 1", b.id)[0];
      const since = Number(this.rows("SELECT COALESCE(SUM(distance_m), 0) AS n FROM rides WHERE bike_id = ? AND distance_source <> 'odo' AND start_at >= ?", b.id, last?.reading_at ?? "")[0].n);
      // What the meter was last seen at, and what it should show by now.
      return { id: b.id, odo: last?.odo_m ?? b.initial_odo_m, virtual: (last?.odo_m ?? b.virtual_odo_base_m ?? b.initial_odo_m) + since };
    });
  }

  /** All of it back, beside whatever has been entered since. */
  bringBack() {
    const there = WAITS.filter((t) => this.has(`gone_${t}`));
    if (!there.length) return false;
    this.storage.transactionSync(() => {
      // A garage or part that has been entered again since is one and the same.
      for (const [t, uses] of [["vendors", [["maintenance_bills", "vendor_id"]]], ["items", [["maintenance_items", "item_id"]]]]) {
        for (const [table, column] of uses) if (this.has(`gone_${table}`) && this.has(`gone_${t}`)) {
          this.rows(`UPDATE gone_${table} SET ${column} = (SELECT n.id FROM gone_${t} o JOIN ${t} n ON n.normalized_name = o.normalized_name WHERE o.id = gone_${table}.${column})
            WHERE ${column} IN (SELECT o.id FROM gone_${t} o JOIN ${t} n ON n.normalized_name = o.normalized_name)`);
        }
      }
      for (const t of there) {
        const now = this.columns(t), both = this.columns(`gone_${t}`).filter((c) => now.includes(c)).join(", ");
        this.rows(`INSERT OR IGNORE INTO ${t} (${both}) SELECT ${both} FROM gone_${t}`);
      }
      // A kept vehicle counts from where it once began again.
      if (there.includes("bikes")) for (const c of ["initial_odo_m", "virtual_odo_base_m", "initial_fuel_ml"]) {
        this.rows(`UPDATE bikes SET ${c} = (SELECT g.${c} FROM gone_bikes g WHERE g.id = bikes.id) WHERE id IN (SELECT id FROM gone_bikes)`);
      }
      this.dropAside();
    });
    return true;
  }
  dropAside() {
    for (const t of WAITS) this.rows(`DROP TABLE IF EXISTS gone_${t}`);
  }

  /** What waits is gone for good, its files first: tried again, nothing has been forgotten. */
  async forget(userId, legacy) {
    const files = this.has("gone_media_files") ? this.rows("SELECT key FROM gone_media_files WHERE key NOT IN (SELECT key FROM media_files)").map((r) => r.key) : [];
    if (this.has("gone_route_traces")) files.push(...this.rows("SELECT object_key AS key FROM gone_route_traces WHERE object_key NOT IN (SELECT object_key FROM route_traces)").map((r) => r.key));
    // Photos from before accounts are also in their old place.
    for (const key of files) { await this.env.MEDIA.delete(`u/${userId}/${key}`); if (legacy && !key.startsWith("u/")) await this.env.MEDIA.delete(key); }
    const links = this.has("gone_people") ? this.rows("SELECT token FROM gone_people WHERE token IS NOT NULL AND id NOT IN (SELECT id FROM people)") : [];
    await this.unlink(links.map((l) => l.token));
    // The first account was copied from a time before there were accounts. Nothing reads that copy any more.
    if (legacy) await this.env.DB.batch([...LEGACY_COPY].reverse().map((t) => this.env.DB.prepare(`DELETE FROM ${t}`)));
    this.storage.transactionSync(() => this.dropAside());
    await this.env.DB.prepare("DELETE FROM deletions WHERE user_id = ? AND kind = 'records'").bind(userId).run();
  }
  async unlink(tokens) {
    for (const t of tokens) await this.env.DB.prepare("DELETE FROM vehicle_links WHERE hash = ?").bind(await hashOf(t)).run();
  }

  // ---------- Starting afresh ----------
  async records(userId, { keep, now, by, days, legacy }) {
    if (this.busy()) return errRes("A trip is still open. End it first.", 409, { riding: true });
    const links = this.rows("SELECT token FROM shares WHERE link_gone = 0").map((s) => s.token);
    const photo = (await this.env.DB.prepare("SELECT photo_key FROM users WHERE id = ?").bind(userId).first())?.photo_key;
    // Written down first: whatever happens then, the night finds it.
    await wait(this.env.DB, userId, "records", by, days).run();
    this.setAside(keep, photo);
    await this.unlink(links);
    if (now) await this.forget(userId, legacy);
    logEvent("records_deleted", { by, now: !!now });
    return jsonRes({ ok: true, waiting: await this.state(userId) });
  }
  async state(userId) {
    const w = await waiting(this.env.DB, userId, "records");
    return w && this.has("gone_rides") ? { erase_at: w.erase_at, by: w.asked_by, trips: Number(this.rows("SELECT COUNT(*) AS n FROM gone_rides")[0].n) } : null;
  }

  /** What the person asks, under /api/erase. */
  async owner(request, url, userId, { current, legacy, admin }) {
    const what = `${request.method} ${url.pathname.slice("/api/erase".length)}`, days = daysFor(current);
    if (what === "GET ") return jsonRes({ ok: true, counts: this.counts(), waiting: await this.state(userId), days, paying: isPaying(current), riding: this.busy(), can_close: !legacy && !admin });
    const body = await request.json().catch(() => ({}));
    if (what === "POST ") {
      if (body.confirm !== "DELETE") return errRes("Write DELETE to confirm.");
      return this.records(userId, { keep: body.keep_vehicles !== false, now: body.now === true, by: "person", days, legacy });
    }
    if (what === "POST /undo") {
      if (this.busy()) return errRes("A trip is still open. End it first.", 409, { riding: true });
      return this.undo(userId);
    }
    if (what === "POST /now") {
      if (body.confirm !== "DELETE") return errRes("Write DELETE to confirm.");
      await this.forget(userId, legacy);
      return jsonRes({ ok: true, waiting: null });
    }
    return errRes("Not found", 404);
  }
  async undo(userId) {
    if (!this.bringBack()) return errRes("There is nothing left to bring back.", 410);
    await this.env.DB.prepare("DELETE FROM deletions WHERE user_id = ? AND kind = 'records'").bind(userId).run();
    return jsonRes({ ok: true, waiting: null });
  }
}

// ---------- The whole account ----------
export const askKeeper = (env, userId, what, body = {}) => env.USERS.get(env.USERS.idFromName(userId)).fetch(
  new Request(`https://bike-api/internal/erase/${what}`, { method: "POST", headers: { "Content-Type": "application/json", "X-Internal-User": userId }, body: JSON.stringify(body) }));

export async function markOf(env, user) {
  const secret = env.CREDENTIALS_MASTER_KEY || "my-bike", enc = new TextEncoder();
  const key = await crypto.subtle.importKey("raw", enc.encode(String(secret)), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  return toHex(await crypto.subtle.sign("HMAC", key, enc.encode(`trial|${user.number || user.google_sub || user.email}`)));
}
/** A new account of someone whose free trial was used before. */
export async function trialOf(env, user) {
  const had = await env.DB.prepare("SELECT started_at FROM trial_marks WHERE mark = ?").bind(await markOf(env, user)).first();
  if (had) await env.DB.prepare("INSERT OR IGNORE INTO trials (user_id, subscription_id, started_at) VALUES (?, 'before', ?)").bind(user.id, had.started_at).run();
}

/** Why the account cannot be closed now, as an answer, or null. */
export async function cannotClose(env, user) {
  const boss = await env.DB.prepare("SELECT 1 AS x FROM super_admin WHERE user_id = ?").bind(user.id).first();
  if (boss || user.legacy === 1) return errRes("This account runs My Bike and cannot be deleted. Its records can.", 409);
  const pays = await env.DB.prepare("SELECT 1 AS x FROM subscriptions WHERE user_id = ? AND autopay IN ('active', 'paused', 'on_hold') LIMIT 1").bind(user.id).first();
  if (pays) return errRes("AutoPay is still on. Stop the plan first, so that nothing more is charged.", 409, { autopay: true });
  const res = await askKeeper(env, user.id, "busy");
  if (!res.ok) return errRes("That did not work. Try again in a minute.", 503);
  return (await res.json()).riding ? errRes("A trip is still open. End it first.", 409, { riding: true }) : null;
}

/** Nobody can sign in to it any more, and after [days] nothing is left of it. */
export async function close(env, user, by, days) {
  await env.DB.batch([
    env.DB.prepare("UPDATE users SET closed_at = ?, session_version = session_version + 1 WHERE id = ?").bind(nowIso(), user.id),
    wait(env.DB, user.id, "account", by, days),
  ]);
  logEvent("account_closed", { by });
  return waiting(env.DB, user.id, "account");
}
export async function reopen(env, userId) {
  await env.DB.batch([
    env.DB.prepare("UPDATE users SET closed_at = NULL WHERE id = ?").bind(userId),
    env.DB.prepare("DELETE FROM deletions WHERE user_id = ? AND kind = 'account'").bind(userId),
  ]);
  logEvent("account_reopened");
}
export const closing = (env, userId) => waiting(env.DB, userId, "account");

/** For good. The person's own object goes first and the account last, so a stop half way is finished later. */
export async function eraseAccount(env, userId) {
  const DB = env.DB, user = await DB.prepare("SELECT * FROM users WHERE id = ?").bind(userId).first();
  if (user && !user.closed_at) throw new Error("That account is open.");
  // That they agreed has to be provable for a while, also without the account.
  const agreed = user ? await (await askKeeper(env, userId, "consents")).json() : null;
  if (agreed?.rows?.length) {
    await DB.prepare("INSERT OR REPLACE INTO consent_proofs (id, mark, rows_json, closed_at, erase_at) VALUES (?, ?, ?, ?, ?)")
      .bind(await markOf(env, { email: userId }), await markOf(env, user), JSON.stringify(agreed.rows.map(({ about: _name, ...r }) => r)), nowIso(), new Date(Date.now() + 365 * 864e5).toISOString()).run();
  }
  const res = await askKeeper(env, userId, "everything");
  if (!res.ok) throw new Error(`Records not deleted: ${res.status}`);
  const gone = ["vehicle_links", "user_storage", "usage_user", "usage_seq", "stray_files", "reports", "number_checks", "proven_numbers"].map((t) => DB.prepare(`DELETE FROM ${t} WHERE user_id = ?`).bind(userId));
  if (user) {
    const trial = await DB.prepare("SELECT started_at, allowed_again_at FROM trials WHERE user_id = ?").bind(userId).first();
    if (trial && !trial.allowed_again_at) gone.push(DB.prepare("INSERT OR REPLACE INTO trial_marks (mark, started_at) VALUES (?, ?)").bind(await markOf(env, user), trial.started_at));
    gone.push(DB.prepare("DELETE FROM login_codes WHERE email = ?").bind(user.email), DB.prepare("DELETE FROM rate_limits WHERE bucket_key IN (?, ?)").bind(`code:to:${user.email}`, `plan:${userId}`));
  }
  await DB.batch([...gone,
    DB.prepare("DELETE FROM trials WHERE user_id = ?").bind(userId),
    // The law asks for the payments themselves to be kept. They name nobody.
    DB.prepare("DELETE FROM subscriptions WHERE user_id = ? AND id NOT IN (SELECT subscription_id FROM payments)").bind(userId),
    DB.prepare("DELETE FROM users WHERE id = ?").bind(userId),
    DB.prepare("DELETE FROM deletions WHERE user_id = ?").bind(userId),
  ]);
  logEvent("account_erased");
}

/** Every night: whatever has waited long enough. One that fails is tried again the next night. */
export async function sweep(env) {
  const { results } = await env.DB.prepare("SELECT user_id, kind FROM deletions WHERE erase_at <= ? ORDER BY kind, erase_at LIMIT 200").bind(nowIso()).all();
  await env.DB.prepare("DELETE FROM consent_proofs WHERE erase_at <= ?").bind(nowIso()).run();
  let done = 0;
  for (const d of results || []) {
    try {
      if (d.kind === "account") await eraseAccount(env, d.user_id);
      else if (!(await askKeeper(env, d.user_id, "forget")).ok) throw new Error("not done");
      done++;
    } catch (e) {
      logEvent("not_erased", { kind: d.kind, error: String(e?.message || e).slice(0, 120) });
    }
  }
  return { done, left: (results || []).length - done };
}
