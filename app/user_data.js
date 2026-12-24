// One Durable Object per account. Its SQLite database holds only that person's data.
import { handleUserRequest, errRes, jsonRes, logEvent, toIstDateStr } from "./user_api.js";
import { USER_SCHEMA } from "./user_schema.js";
import { SUFI_SCHEMA } from "./sufi.js";
import { OLD_TOKENS_UNTIL, SESSION_SCHEMA, Sessions } from "./sessions.js";
import { Hub, isHub } from "./hub.js";
import { wakeHub } from "./admin.js";
import { DEFAULTS, FEATURES, columnOf, featureFor, gatewayOf, googleMetric, paidService, planPage, policyOf } from "./plans.js";
import { Meter, USAGE_SCHEMA, roomOf } from "./usage.js";
import { CONSENT_SCHEMA, Consents, whole } from "./consents.js";
import { Erase } from "./erase.js";
import { Help } from "./help.js";
import { People } from "./people.js";
import { REPORT_SCHEMA, Reports } from "./reports.js";
import { SHARE_SCHEMA, Shares } from "./shares.js";
import { DAY, Lru, Revisions, SYNC_SCHEMA, depsOf, difference } from "./sync.js";

/** The part of the D1 interface that user_api.js uses, on this object's own SQLite. */
function databaseOf(storage, meter) {
  const sql = storage.sql;
  const run = (query, params) => {
    const cursor = sql.exec(query, ...params), rows = cursor.toArray();
    // What Cloudflare counts for each statement.
    meter.add("cf.sql.read", cursor.rowsRead);
    meter.add("cf.sql.written", cursor.rowsWritten);
    return rows;
  };
  const statement = (query, params = []) => ({
    bind: (...args) => statement(query, args),
    async first() {
      return run(query, params)[0] ?? null;
    },
    async all() {
      return { success: true, results: run(query, params) };
    },
    async run() {
      return this.runNow();
    },
    runNow() {
      run(query, params);
      const changes = sql.exec("SELECT changes() AS n").toArray()[0].n;
      return { success: true, meta: { changes } };
    },
  });
  return {
    prepare: (query) => statement(query),
    async batch(statements) {
      return storage.transactionSync(() => statements.map((s) => s.runNow()));
    },
  };
}

/** Files of one person: every key is kept under their own folder. */
function mediaOf(bucket, userId, meter) {
  const full = (key) => `u/${userId}/${key}`;
  const counted = (metric, work) => (meter.add(metric), work);
  return {
    put: (key, ...rest) => counted("cf.r2.a", bucket.put(full(key), ...rest)),
    get: (key) => counted("cf.r2.b", bucket.get(full(key))),
    delete: (key) => bucket.delete(full(key)),
    has: async (key) => (await counted("cf.r2.b", bucket.head(full(key)))) !== null,
  };
}

// Columns added after the first accounts were made.
const ADDED_COLUMNS = [["rides", "stats_json", "TEXT"], ["rides", "rider_name", "TEXT"], ["rides", "gap_m", "INTEGER"], ["rides", "person_id", "TEXT"], ["fuel_logs", "paid_by", "TEXT"], ["shares", "person_id", "TEXT"], ["bikes", "parked_json", "TEXT"], ["bikes", "fuel_budget_paise", "INTEGER"], ["bikes", "seen_fuel_ml", "INTEGER"], ["bikes", "seen_fuel_odo_m", "INTEGER"], ["bikes", "seen_fuel_at", "TEXT"], ["maintenance_bills", "client_id", "TEXT"], ["idempotency_keys", "path", "TEXT"]];

const SCHEMA_MARK = String([...JSON.stringify([USER_SCHEMA, ADDED_COLUMNS, SHARE_SCHEMA, SYNC_SCHEMA, SUFI_SCHEMA, SESSION_SCHEMA, USAGE_SCHEMA, REPORT_SCHEMA, CONSENT_SCHEMA])].reduce((h, c) => (Math.imul(h, 31) + c.charCodeAt(0)) | 0, 7));

// Copied once for the account that owns the data from before accounts existed.
const LEGACY_TABLES = [
  "bikes", "readings", "rides", "ride_jobs", "ride_expenses", "income_entries", "fuel_logs", "vendors", "items",
  "maintenance_bills", "maintenance_items", "documents", "service_schedules", "saved_places", "audit_logs",
  "media_files", "route_traces", "integrations", "ai_usage_logs", "sync_conflicts",
];

// How long a session is believed without asking the accounts database again. Signing out
// everywhere tells this object at once; this is only the limit if that message is lost.
const TRUST_MS = 10 * 60 * 1000;
// A key the owner changes reaches everyone else within this time.
const KEYS_MS = 5 * 60 * 1000;
// Until then phones that have not been given a session of their own yet stay signed in.
// Requests of one person in a minute. A phone needs a handful.
const MOST_IN_A_MINUTE = 600;
// What someone may do is read again this often; a change by the admin arrives at once.
const PLAN_MS = 5 * 60 * 1000;
/** Counted when it worked: feature -> what the admin sees it as. */
const ACTIVITY = { sufi: "ai.sufi", ocr: "ai.ocr", doc_scan: "ai.ocr", voice: "ai.voice", analytics: "ai.analysis" };
// Longer lists of changes are not worth a header: the phone checks everything instead.
const HEADER_MAX = 3000;

/**
 * Holds one person's records, knows the number of the last change of each kind, bike and
 * month (sync.js), and tells open apps which of them changed. Answers and the sums inside
 * them are made again only when something they were made from has changed.
 */
export class UserData {
  constructor(state, env) {
    this.state = state;
    this.env = env;
    this.meter = new Meter(state.storage, () => toIstDateStr(null));
    this.db = databaseOf(state.storage, this.meter);
    this.ready = false;
    this.writing = 0;
    this.session = null;
    this.sessionChecks = 0;
    this.people = new People(state.storage, env.DB);
    this.shares = new Shares(state.storage, env.DB, this.people);
    this.help = new Help(state.storage, env.DB);
    this.erase = new Erase(state.storage, env);
    this.reports = new Reports(state.storage, env);
    this.consents = new Consents(state.storage);
    this.sessions = new Sessions(state.storage.sql);
    this.minute = { at: 0, n: 0 };
    this.held = new Map();
    this.answers = new Lru(60, 6e6);
    this.parts = new Lru(160, 6e6);
    this.version = String(env.VERSION?.id || "dev").slice(0, 8);
  }

  /** An object wakes up often; its tables only need a look after an update of this code. */
  upToDate() {
    const { sql } = this.state.storage;
    if (!sql.exec("SELECT 1 FROM sqlite_master WHERE name = 'app_config'").toArray().length) return false;
    return sql.exec("SELECT value FROM app_config WHERE key = 'schema'").toArray()[0]?.value === SCHEMA_MARK;
  }

  async prepare(legacy) {
    if (this.ready) return;
    await this.state.blockConcurrencyWhile(async () => {
      if (this.ready) return;
      const sql = this.state.storage.sql;
      if (!this.upToDate()) this.state.storage.transactionSync(() => {
        const isTable = (s) => s.startsWith("CREATE TABLE");
        for (const s of [...USER_SCHEMA, ...SHARE_SCHEMA].filter(isTable)) sql.exec(s);
        for (const [table, column, type] of ADDED_COLUMNS) {
          const has = sql.exec(`PRAGMA table_info(${table})`).toArray().some((c) => c.name === column);
          if (!has) sql.exec(`ALTER TABLE ${table} ADD COLUMN ${column} ${type}`).toArray();
        }
        // An index can be on a column that has only just been added.
        for (const s of USER_SCHEMA.filter((x) => !isTable(x))) sql.exec(s);
        for (const t of sql.exec("SELECT name FROM sqlite_master WHERE type = 'trigger' AND name LIKE 'sync_%'").toArray()) sql.exec(`DROP TRIGGER ${t.name}`);
        for (const s of [...SHARE_SCHEMA, ...SYNC_SCHEMA, ...SUFI_SCHEMA, ...SESSION_SCHEMA, ...USAGE_SCHEMA, ...REPORT_SCHEMA, ...CONSENT_SCHEMA]) sql.exec(s);
        sql.exec("INSERT OR REPLACE INTO app_config (key, value, updated_at) VALUES ('schema', ?, ?)", SCHEMA_MARK, new Date().toISOString()).toArray();
      });
      const done = sql.exec("SELECT value FROM app_config WHERE key = 'legacy_import'").toArray()[0];
      if (legacy && !done) await this.importLegacy();
      const rows = sql.exec("SELECT * FROM revisions").toArray();
      const saved = Number(sql.exec("SELECT value FROM app_config WHERE key = 'rev'").toArray()[0].value);
      this.revisions = new Revisions();
      this.revisions.load(rows);
      // After a stop between a change and its announcement the records are ahead.
      this.rev = rows.reduce((n, r) => Math.max(n, r.rev), saved);
      if (this.rev !== saved) this.saveRev();
      this.ready = true;
    });
  }

  // ---------- Changes ----------
  saveRev() {
    this.state.storage.sql.exec("UPDATE app_config SET value = ?, updated_at = ? WHERE key = 'rev'", String(this.rev), new Date().toISOString()).toArray();
  }

  /** Takes up what was changed since the last time, and tells every open app. */
  settle() {
    const rows = this.state.storage.sql.exec("SELECT * FROM revisions WHERE rev > ?", this.rev).toArray();
    if (!rows.length) return null;
    const from = this.rev;
    this.rev += 1;
    this.saveRev();
    this.revisions.load(rows);
    const news = this.news(rows.map((r) => `${r.bike_id}|${r.module}|${r.period}`), from);
    const text = JSON.stringify(news);
    for (const ws of this.state.getWebSockets?.() ?? []) {
      const about = ws.deserializeAttachment?.() || {};
      try {
        if (about.until && about.until < Date.now()) ws.close(4001, "signed out");
        else ws.send(about.v === 2 ? text : this.globalTag());
      } catch {
        // That app has just gone away.
      }
    }
    return news;
  }

  /** [changed] is null when the phone has to check everything it has. */
  news(changed, from) {
    return { rev: this.rev, from, version: this.version, day: toIstDateStr(null), changed };
  }

  newsSince(url) {
    const since = Number(url.searchParams.get("since") ?? NaN);
    const known = since >= 0 && since <= this.rev && url.searchParams.get("version") === this.version;
    return this.news(known ? this.revisions.since(since) : null, known ? since : null);
  }

  /** Read by app versions that know only one number for everything. */
  globalTag() {
    return `${this.rev}.${toIstDateStr(null)}.${this.version}`;
  }

  tagOf(deps) {
    // A read can come in the middle of someone else's change.
    if (this.writing) this.settle();
    return `${this.revisions.newest(deps)}.${deps.includes(DAY) ? toIstDateStr(null) : "-"}.${this.version}`;
  }

  // ---------- Live connection ----------
  connect(request, url) {
    if (request.headers.get("Upgrade")?.toLowerCase() !== "websocket") return errRes("This address is for live updates.", 426);
    const { 0: client, 1: server } = new WebSocketPair();
    const v = url.searchParams.get("v") === "2" ? 2 : 1;
    // The object may sleep while phones stay connected.
    this.state.acceptWebSocket(server);
    server.serializeAttachment({ v, sid: request.headers.get("X-Internal-Sid"), until: Number(request.headers.get("X-Internal-Until")) * 1000 || null });
    server.send(v === 2 ? JSON.stringify(this.newsSince(url)) : this.globalTag());
    return new Response(null, { status: 101, webSocket: client });
  }

  webSocketMessage() {}
  webSocketError() {}
  webSocketClose(ws) {
    try {
      ws.close(1000);
    } catch {
      // Already closed.
    }
  }

  // ---------- Sessions ----------
  /** Whether sessions of version [sv] are still good. Asks the accounts database only now and then. */
  async allows(userId, sv) {
    const known = this.session;
    if (known && known.sv === sv && Date.now() < known.until) return true;
    for (;;) {
      const check = this.sessionChecks;
      const user = await this.account(userId);
      // Signed out everywhere while asking: that answer may be from before.
      if (check !== this.sessionChecks) continue;
      this.session = user ? { sv: user.session_version, legacy: user.legacy === 1, admin: user.super === 1 || (user.legacy === 1 && !user.bound), until: Date.now() + TRUST_MS } : null;
      return user?.session_version === sv;
    }
  }

  async account(userId) {
    try {
      return await this.env.DB.prepare(`SELECT session_version, legacy, (SELECT 1 FROM super_admin WHERE user_id = users.id AND google_sub = users.google_sub) AS super,
        (SELECT 1 FROM super_admin) AS bound FROM users WHERE id = ?`).bind(userId).first();
    } catch {
      // The accounts database has not been brought up to date yet.
      return this.env.DB.prepare("SELECT session_version, legacy FROM users WHERE id = ?").bind(userId).first();
    }
  }

  // ---------- What this person may do ----------
  async policy(userId) {
    if (this.plan && Date.now() < this.plan.until) return this.plan.policy;
    let policy;
    try {
      policy = await policyOf(this.env.DB, userId);
    } catch (e) {
      // Nobody is locked out because the plans cannot be read.
      logEvent("policy_unread", { error: String(e?.message || e).slice(0, 120) });
      policy = this.plan?.policy ?? { enforced: false, suspended: false, features: columnOf({}, "none"), stopped: [], limits: DEFAULTS.limits, current: null, next: null, until: null };
    }
    const mark = JSON.stringify(policy), before = this.plan?.mark;
    this.plan = { policy, mark, until: Date.now() + PLAN_MS };
    if (before && before !== mark) this.announce("plan");
    return policy;
  }

  /** Something changed that is not in this database: open apps are told to look at it again. */
  announce(module) {
    this.state.storage.sql.exec(`INSERT INTO revisions (bike_id, module, period, rev) VALUES ('-', ?, '', ?)
      ON CONFLICT (bike_id, module, period) DO UPDATE SET rev = excluded.rev`, module, this.rev + 1).toArray();
    this.settle();
  }

  async planChanged(userId) {
    // Nobody is there to be told, and the next request reads it anyway.
    const known = !!this.plan;
    if (this.plan) this.plan.until = 0;
    if (known || this.state.getWebSockets?.().length) {
      await this.prepare(false);
      const first = !this.plan;
      await this.policy(userId);
      if (first) this.announce("plan");
    }
    return jsonRes({ ok: true });
  }

  /** Why [feature] cannot be used now, as an answer, or null. */
  refuse(policy, feature, admin) {
    const day = toIstDateStr(null), [name, , period] = FEATURES[feature], f = policy.features[feature];
    const upgrade = (error, status = 402) => errRes(error, status, { upgrade: { feature, name, plan: policy.plan } });
    if (policy.enforced && !admin) {
      if (!f.on) return upgrade(`${name} is not part of your plan.`);
      if (f.limit !== null) {
        const sql = this.state.storage.sql, one = (q) => Number(sql.exec(q).toArray()[0].n);
        const used = period ? this.meter.used(feature, period === "day" ? day : day.slice(0, 7)) + (this.held.get(feature) || 0)
          : feature === "bikes" ? one("SELECT COUNT(*) AS n FROM bikes WHERE is_active = 1")
            : feature === "documents" ? one("SELECT COUNT(*) AS n FROM documents WHERE is_current = 1")
              : feature === "storage" ? one("SELECT COALESCE(SUM(size_bytes), 0) / 1000000 AS n FROM media_files") : 0;
        if (used >= f.limit) return upgrade(`Your plan has ${f.limit} ${FEATURES[feature][1]}.`);
      }
    }
    const most = policy.limits.maps_per_user_day;
    if (feature === "routes" && !admin && most !== null && this.meter.used("maps", day) + (this.held.get("routes") || 0) >= most) return errRes("That was the most map searches for today. They are back tomorrow.", 429);
    return null;
  }

  usedNow() {
    const day = toIstDateStr(null), sql = this.state.storage.sql, one = (q) => Number(sql.exec(q).toArray()[0].n);
    const out = { bikes: one("SELECT COUNT(*) AS n FROM bikes WHERE is_active = 1"), documents: one("SELECT COUNT(*) AS n FROM documents WHERE is_current = 1"), storage: one("SELECT COALESCE(SUM(size_bytes), 0) / 1000000 AS n FROM media_files") };
    for (const [id, [, , period]] of Object.entries(FEATURES)) if (period) out[id] = this.meter.used(id, period === "day" ? day : day.slice(0, 7));
    return out;
  }

  // ---------- Handing in what was used ----------
  async alarm() {
    const { sql } = this.state.storage;
    if (sql.exec("SELECT 1 FROM sqlite_master WHERE name = 'hub'").toArray().length) return (this.hub ??= new Hub(this.state, this.env)).alarm();
    const who = sql.exec("SELECT value FROM app_config WHERE key = 'who'").toArray()[0]?.value;
    if (!who) return;
    const today = toIstDateStr(null), last = sql.exec("SELECT value FROM app_config WHERE key = 'room_day'").toArray()[0]?.value;
    // How much room everything takes is only added up once a day.
    const room = last === today ? null : roomOf(this.state.storage);
    try {
      if (await this.meter.handIn(this.env.DB, who, room)) await wakeHub(this.env);
      if (room) sql.exec("INSERT OR REPLACE INTO app_config (key, value, updated_at) VALUES ('room_day', ?, '')", today).toArray();
    } catch (e) {
      logEvent("usage_not_handed_in", { error: String(e?.message || e).slice(0, 120) });
      await this.state.storage.setAlarm(Date.now() + 10 * 60000);
    }
  }

  // ---------- Files that no record uses, asked by the admin's clean-up ----------
  async files(what, request, userId) {
    await this.prepare((await this.account(userId))?.legacy === 1);
    const { keys, profile_photo: photo } = await request.json(), sql = this.state.storage.sql, used = new Set(photo ? [photo] : []);
    const looksLike = /[A-Za-z0-9_-]+\/[^\s"',;\\]+/g;
    const tables = sql.exec("SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT IN ('media_files', 'idempotency_keys', 'revisions') AND name NOT LIKE 'sqlite_%' AND name NOT LIKE '\\_%' ESCAPE '\\'").toArray();
    for (const { name } of tables) {
      const columns = sql.exec(`PRAGMA table_info(${name})`).toArray().filter((c) => /key|photo|image|file|json/i.test(c.name)).map((c) => c.name);
      for (const c of columns) {
        for (const row of sql.exec(`SELECT ${c} AS v FROM ${name} WHERE ${c} LIKE '%/%'`)) for (const m of String(row.v).match(looksLike) || []) used.add(m);
      }
    }
    const known = new Set(sql.exec("SELECT key FROM media_files").toArray().map((r) => r.key)), why = {};
    for (const key of keys) {
      if (used.has(key)) continue;
      why[key] = known.has(key) ? "not_used" : "not_known";
      if (what === "forget") sql.exec("DELETE FROM media_files WHERE key = ?", key).toArray();
    }
    return jsonRes({ ok: true, why });
  }

  hangUp(which) {
    for (const ws of this.state.getWebSockets?.() ?? []) {
      try {
        if (which(ws.deserializeAttachment?.() || {})) ws.close(4001, "signed out");
      } catch {
        // Already closed.
      }
    }
  }

  signOutEverywhere() {
    this.session = null;
    this.sessionChecks++;
    if (this.ready) this.sessions.closeAll();
    this.hangUp(() => true);
    return jsonRes({ ok: true });
  }

  // ---------- Deleting, asked by worker.js, the admin or the night ----------
  async eraseWork(what, request, userId) {
    if (what === "everything") return this.eraseEverything(userId);
    const legacy = (await this.account(userId))?.legacy === 1, q = await request.json();
    await this.prepare(legacy);
    if (what === "consents") return jsonRes({ ok: true, rows: this.consents.rows(), whole: await whole(this.consents.rows()) });
    if (what === "busy") return jsonRes({ ok: true, riding: this.erase.busy(), counts: this.erase.counts(), waiting: await this.erase.state(userId) });
    this.writing++;
    try {
      if (what === "records") return await this.erase.records(userId, { ...q, legacy });
      if (what === "undo") return await this.erase.undo(userId);
      if (what === "forget") {
        await this.erase.forget(userId, legacy);
        return jsonRes({ ok: true });
      }
      return errRes("Not found", 404);
    } finally {
      this.writing--;
      this.settle();
    }
  }

  /** The files first: as long as one is left, this can be done again. */
  async eraseEverything(userId) {
    this.hangUp(() => true);
    for (;;) {
      const { objects } = await this.env.MEDIA.list({ prefix: `u/${userId}/`, limit: 500 });
      if (!objects.length) break;
      await this.env.MEDIA.delete(objects.map((o) => o.key));
    }
    await this.state.storage.deleteAlarm();
    await this.state.storage.deleteAll();
    this.meter.open.clear();
    this.ready = this.remembered = false;
    this.session = this.plan = null;
    this.sessionChecks++;
    this.sessions = new Sessions(this.state.storage.sql);
    this.answers = new Lru(60, 6e6);
    this.parts = new Lru(160, 6e6);
    return jsonRes({ ok: true });
  }

  /** Asked by worker.js only; no request from outside reaches these addresses. */
  async sessionWork(what, request) {
    await this.prepare(request.headers.get("X-Internal-Legacy") === "1");
    const q = await request.json();
    switch (what) {
      case "open": return jsonRes(this.sessions.open(q.device, q.sv));
      case "check": return jsonRes({ ok: this.sessions.allows(q.sid, q.gen, q.sv) });
      case "renew": return jsonRes(this.sessions.renew(q.sid, q.gen, q.sv));
      case "list": return jsonRes(this.sessions.list(q.sid));
      case "close":
        this.sessions.close(q.sid);
        this.hangUp((about) => about.sid === q.sid);
        return jsonRes({ ok: true });
      default: return errRes("Not found", 404);
    }
  }

  /** Someone with a link to a lent vehicle. They can start its one trip and say where it is. */
  async riderWork(what, request, userId) {
    const q = await request.json();
    await this.prepare(false);
    this.meter.add("cf.worker.requests");
    this.meter.add("cf.do.requests");
    if ((await this.policy(userId)).suspended) return errRes("This link is over.", 410, { gone: true });
    if (what === "end" || what === "fuel") {
      try {
        return await this.personWork(what, q, userId);
      } finally {
        await this.meter.keep();
      }
    }
    this.writing++;
    try {
      const res = await this.shares.rider(what, q);
      // Started just now: whoever rides has agreed to be seen by the owner.
      if (what === "start" && res.ok) {
        const [ride] = this.state.storage.sql.exec("SELECT id, rider_name FROM rides WHERE status = 'open' AND rider_name IS NOT NULL ORDER BY created_at DESC LIMIT 1").toArray();
        if (ride) await this.consents.rider(ride.id, ride.rider_name, q);
      }
      return res;
    } finally {
      this.writing--;
      this.settle();
      this.remember(userId);
      await this.meter.keep();
    }
  }

  /** Someone with a link of their own ends their trip, or enters petrol they paid for. */
  async personWork(what, q, userId) {
    const p = this.people.byToken(String(q.token || "")), key = this.shares.keyOf(q);
    // Whoever was lent a vehicle for one trip cannot do either.
    if (!p || !key) return errRes("Not found", 404);
    if (this.tooBusy()) return errRes("Too many requests. Please wait a minute.", 429);
    const place = (v) => (typeof v === "string" ? v.trim().slice(0, 120) : undefined) || undefined;
    let path, body;
    if (what === "end") {
      const trip = this.shares.tripOf(p);
      // Tapped twice, or the owner was quicker.
      if (!trip) return this.shares.person(p, "state", q, key);
      if (trip.phone_key !== key) return errRes("This trip goes on with another phone.", 409, { other: true });
      [path, body] = [`/api/rides/${trip.ride_id}/close`, { start_place: place(q.start_place), place: place(q.place) }];
    } else {
      const last = this.state.storage.sql.exec("SELECT rate_paise FROM fuel_logs WHERE bike_id = ? ORDER BY filled_at DESC LIMIT 1", p.bike_id).toArray()[0];
      const bike = this.state.storage.sql.exec("SELECT default_fuel_price_paise AS rate FROM bikes WHERE id = ?", p.bike_id).toArray()[0], rate = last?.rate_paise || bike?.rate;
      if (!q.litres && !rate) return errRes("Enter the litres too.", 422, { litres: true });
      [path, body] = ["/api/fuel", { bike_id: p.bike_id, amount: q.amount, ...(q.litres ? { qty_l: q.litres } : { rate: rate / 100 }), client_id: `person:${String(q.id || crypto.randomUUID()).slice(0, 60)}`, paid_by: p.id }];
    }
    const url = new URL(path, "https://bike-api");
    const res = await this.run(new Request(url, { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(body) }), url,
      { policy: await this.policy(userId), admin: false, media: mediaOf(this.env.MEDIA, userId, this.meter), keys: {}, feature: () => null, may: () => null });
    if (!res.ok) return res;
    const { ride } = await res.json(), now = await (await this.shares.person(p, "state", q, key)).json();
    return jsonRes({ ...now, ...(ride ? { ride: { distance_m: ride.distance_m, elapsed_sec: ride.elapsed_sec, est_fuel_cost_paise: ride.est_fuel_cost_paise } } : {}) });
  }

  tooBusy() {
    const at = Math.floor(Date.now() / 60000);
    if (this.minute.at !== at) this.minute = { at, n: 0 };
    return ++this.minute.n > (Number(this.env.MOST_IN_A_MINUTE) || MOST_IN_A_MINUTE);
  }

  // ---------- The owner's API keys ----------
  /** Still encrypted; only this server can open them. */
  async handOutKeys() {
    await this.prepare(true);
    return jsonRes(this.state.storage.sql.exec("SELECT id, encrypted_key_b64, iv_b64, enabled, model_id, status FROM integrations").toArray());
  }

  async ownerKeys() {
    if (this.keys && Date.now() < this.keys.until) return this.keys.rows;
    const owner = await this.env.DB.prepare("SELECT id FROM users WHERE legacy = 1").first();
    let rows = [];
    if (owner) {
      const res = await this.env.USERS.get(this.env.USERS.idFromName(owner.id)).fetch(
        new Request("https://bike-api/internal/keys", { headers: { "X-Internal-User": owner.id } }));
      if (!res.ok) throw new Error("The keys could not be read.");
      rows = await res.json();
    }
    this.keys = { rows, until: Date.now() + KEYS_MS };
    return rows;
  }

  /** All of a change or nothing, one change after the other. */
  atomic(work) {
    const mine = (this.turn ?? Promise.resolve()).then(() => this.state.storage.transaction(work));
    this.turn = mine.catch(() => {});
    return mine;
  }

  // ---------- Reading ----------
  /** One sum or list inside an answer, made again only after a change in [deps]. */
  async part(name, deps, make) {
    const tag = this.tagOf(deps);
    const hit = this.parts.get(name);
    if (hit?.tag === tag) return hit.value;
    const value = await make();
    if (this.tagOf(deps) === tag) this.parts.set(name, { tag, value }, JSON.stringify(value ?? null).length);
    return value;
  }

  async answer(request, url, deps, make) {
    const modern = request.headers.get("X-Sync") === "2";
    const has = request.headers.get("If-None-Match");
    const tag = this.tagOf(deps);
    const headers = { "Cache-Control": "no-store", ETag: modern ? tag : this.globalTag() };
    if (modern) Object.assign(headers, { "X-Rev": String(this.rev), "X-Deps": deps.join(" ") });
    if (has === headers.ETag) return new Response(null, { status: 304, headers });

    const key = url.pathname + url.search;
    let kept = this.answers.get(key);
    if (kept?.tag !== tag) {
      const res = await make();
      if (res.status !== 200) return res;
      const body = await res.text();
      const before = kept && { tag: kept.tag, body: kept.body };
      kept = { tag, body, before };
      // Something may have changed while it was being made; then it is not kept and is marked as older.
      if (this.tagOf(deps) === tag) this.answers.set(key, kept, body.length + (before?.body.length || 0));
    }
    headers["Content-Type"] = "application/json; charset=utf-8";
    if (modern && has && kept.before?.tag === has) {
      const change = JSON.stringify(difference(JSON.parse(kept.before.body), JSON.parse(kept.body)) ?? { o: {} });
      if (change.length < kept.body.length * 0.6) return new Response(change, { headers: { ...headers, "X-Change-Of": has } });
    }
    return new Response(kept.body, { headers });
  }

  async importLegacy() {
    const sql = this.state.storage.sql;
    const tables = [];
    for (const name of LEGACY_TABLES) {
      const { results } = await this.env.DB.prepare(`SELECT * FROM ${name}`).all();
      tables.push([name, results || []]);
    }
    this.state.storage.transactionSync(() => {
      for (const [name, rows] of tables) {
        const known = new Set(sql.exec(`PRAGMA table_info(${name})`).toArray().map((c) => c.name));
        for (const row of rows) {
          const cols = Object.keys(row).filter((c) => known.has(c));
          sql.exec(
            `INSERT OR IGNORE INTO ${name} (${cols.join(", ")}) VALUES (${cols.map(() => "?").join(", ")})`,
            ...cols.map((c) => row[c])
          ).toArray();
        }
      }
      sql.exec("INSERT OR REPLACE INTO app_config (key, value, updated_at) VALUES ('legacy_import', '1', ?)", new Date().toISOString()).toArray();
    });
    logEvent("legacy_import", { rows: tables.reduce((n, [, r]) => n + r.length, 0) });
  }

  async fetch(request) {
    const userId = request.headers.get("X-Internal-User");
    if (!userId) return errRes("Please sign in.", 401, { needs_auth: true });
    const url = new URL(request.url);
    const path = url.pathname;
    if (isHub(userId)) return (this.hub ??= new Hub(this.state, this.env)).fetch(path);
    if (path === "/internal/plan-changed") return this.planChanged(userId);
    if (path === "/internal/admin-news") {
      // Only when the admin is looking.
      if (this.state.getWebSockets?.().length) { await this.prepare(false); this.announce("admin"); }
      return jsonRes({ ok: true });
    }
    if (path.startsWith("/internal/rider/")) return this.riderWork(path.split("/")[3], request, userId);
    if (path === "/internal/help") {
      await this.prepare(false);
      const q = await request.json();
      return this.help.ask(q.key, q.kind);
    }
    if (path.startsWith("/internal/files/")) return this.files(path.split("/")[3], request, userId);
    if (path.startsWith("/internal/erase/")) return this.eraseWork(path.split("/")[3], request, userId);
    if (path === "/internal/report-answer") {
      await this.prepare(false);
      const q = await request.json();
      this.reports.answered(q.id, q.answer);
      this.announce("reports");
      return jsonRes({ ok: true });
    }
    if (path === "/internal/sign-out-everywhere") return this.signOutEverywhere();
    if (path === "/internal/keys") return this.handOutKeys();
    if (path.startsWith("/internal/session/")) return this.sessionWork(path.split("/")[3], request);
    const signedOut = () => errRes("Please sign in.", 401, { needs_auth: true });
    const sv = Number(request.headers.get("X-Internal-Session"));
    if (!(await this.allows(userId, sv))) return signedOut();
    const { legacy, admin } = this.session ?? {};
    await this.prepare(legacy);
    const sid = request.headers.get("X-Internal-Sid");
    if (sid ? !this.sessions.allows(sid, Number(request.headers.get("X-Internal-Gen")), sv) : Date.now() > OLD_TOKENS_UNTIL) return signedOut();
    if (this.tooBusy()) return errRes("Too many requests. Please wait a minute.", 429);
    this.meter.add("cf.worker.requests");
    this.meter.add("cf.do.requests");
    const policy = await this.policy(userId);
    // Someone whose account is paused still sees what they pay for, and can stop it.
    if (policy.suspended && !(path === "/api/plan" && request.method === "GET")) return errRes("This account is paused. Write to My Bike to open it again.", 403, { suspended: true });
    try {
      return await this.serve(request, url, path, userId, legacy, admin, policy);
    } finally {
      this.remember(userId);
      await this.meter.keep();
    }
  }

  /** An alarm does not know whose object it is in. */
  remember(userId) {
    if (this.remembered) return;
    const sql = this.state.storage.sql;
    if (!sql.exec("SELECT 1 FROM app_config WHERE key = 'who'").toArray().length) sql.exec("INSERT INTO app_config (key, value, updated_at) VALUES ('who', ?, '')", userId).toArray();
    this.remembered = true;
  }

  async serve(request, url, path, userId, legacy, admin, policy) {
    const own = mediaOf(this.env.MEDIA, userId, this.meter);
    // Photos from before accounts keep their old place.
    const media = legacy
      ? { ...own, get: async (key) => (await own.get(key)) ?? (key.startsWith("u/") ? null : this.env.MEDIA.get(key)),
        has: async (key) => (await own.has(key)) || (!key.startsWith("u/") && (await this.env.MEDIA.head(key)) !== null) }
      : own;
    if (path === "/api/live") return this.connect(request, url);
    if (path === "/api/sync" && request.method === "GET") return jsonRes({ ok: true, ...this.newsSince(url) });
    const keys = legacy ? {} : { ownerKeys: () => this.ownerKeys() };
    if (path === "/api/plan" && request.method === "GET") {
      const c = await gatewayOf({ DB: this.db, CREDENTIALS_MASTER_KEY: this.env.CREDENTIALS_MASTER_KEY, ...keys }).catch(() => null);
      return jsonRes(await planPage(this.env.DB, policy, { userId, isAdmin: admin, used: this.usedNow(), mode: c?.mode ?? null }));
    }
    // Maps that open on the phone itself; Google counts each destination.
    if (path === "/api/maps/used" && request.method === "POST") {
      const { what } = await request.json().catch(() => ({}));
      if (this.meter.used("reported", toIstDateStr(null)) < 300 && ["navigation", "map_loads"].includes(what)) {
        this.meter.count("reported", toIstDateStr(null));
        this.meter.add(`google.${what}`);
      }
      return jsonRes({ ok: true });
    }
    // Without its key an AutoPay could not be stopped any more.
    if (request.method === "DELETE" && /^\/api\/integrations\/cashfree(_test)?$/.test(path) && !keys.ownerKeys) {
      const n = await this.env.DB.prepare("SELECT COUNT(*) AS n FROM subscriptions WHERE provider = 'cashfree' AND mode = ? AND autopay IN ('active', 'paused', 'on_hold')").bind(path.endsWith("_test") ? "sandbox" : "live").first().catch(() => null);
      if (n?.n) return errRes("People still pay with this key. Switch it off instead.", 409);
    }
    let feature = featureFor(path, request.method);
    const service = paidService(path);
    if (service && policy.stopped.includes(service)) return errRes(service === "claude" ? "Sufi and photo reading are paused until next month." : "Map search is paused until next month. Trips are recorded as always.", 503, { paused: true });
    let metric = googleMetric(url);
    // Without opening hours it is another kind, with a larger free part.
    if (metric === "google.places_more" && policy.stopped.includes(metric)) metric = "google.places_near";
    if (metric && policy.stopped.includes(metric)) return errRes("Google's free searches of this month are used up. Google Maps itself still works.", 503, { paused: true });
    // Counted from the start, so that many at the same moment cannot all be the last one.
    const mine = [], ask = (f) => {
      const no = this.refuse(policy, f, admin);
      if (!no) { mine.push(f); this.held.set(f, (this.held.get(f) || 0) + 1); }
      return no;
    };
    const no = feature && ask(feature);
    if (no) return no;
    try {
      return await this.run(request, url, { policy, admin, media, keys, feature: () => feature, may: (f) => ask((feature = f)) });
    } finally {
      for (const f of mine) this.held.set(f, this.held.get(f) - 1);
    }
  }

  async run(request, url, { policy, admin, media, keys, feature, may }) {
    const who = request.headers.get("X-Internal-User");
    const make = () => url.pathname === "/api/consents" ? this.consents.owner(request, url) : /^\/api\/feedback(\/|$)/.test(url.pathname) ? this.writeTo(request, url, who) : /^\/api\/erase(\/|$)/.test(url.pathname) ? this.erase.owner(request, url, who, { current: policy.current, legacy: this.session?.legacy === true, admin }) : /^\/api\/shares(\/|$)/.test(url.pathname) ? this.shares.owner(request, url, who) : /^\/api\/people(\/|$)/.test(url.pathname) ? this.people.owner(request, url, who) : url.pathname === "/api/help" ? this.help.owner(request, who) : handleUserRequest(request, {
      DB: this.db,
      MEDIA: media,
      CREDENTIALS_MASTER_KEY: this.env.CREDENTIALS_MASTER_KEY,
      part: (name, deps, run) => this.part(name, deps, run),
      atomic: (work) => this.atomic(work),
      admin: admin === true,
      meter: this.meter,
      limits: policy.limits,
      navigation: (admin || !policy.enforced || policy.features.navigation.on) && !policy.stopped.includes("google.navigation"),
      stopped: policy.stopped,
      // Known only once the request has been read.
      may,
      answers: () => this.reports.unread(),
      ...keys,
    });
    if (request.method === "GET") {
      const deps = depsOf(url, toIstDateStr(null));
      if (deps) return this.answer(request, url, deps, make);
      const res = await make();
      if (res.ok && feature()) this.wasUsed(feature());
      return res;
    }
    this.writing++;
    let res, news;
    try {
      res = await make();
    } finally {
      this.writing--;
      // Also after a failure: whatever was saved before it counts.
      news = this.settle();
    }
    if (res.ok && feature()) this.wasUsed(feature());
    if (res.ok && /^\/api\/rides\/[^/]+(\/close)?$/.test(url.pathname)) await this.shares.forget();
    const out = new Response(res.body, res);
    out.headers.set("X-Data-Tag", this.globalTag());
    if (news) {
      const text = JSON.stringify(news);
      out.headers.set("X-News", text.length > HEADER_MAX ? JSON.stringify({ ...news, changed: null }) : text);
    }
    return out;
  }

  async writeTo(request, url, who) {
    const res = await this.reports.owner(request, url, who);
    if (request.method !== "GET" && res.ok) this.announce("reports");
    return res;
  }

  wasUsed(feature) {
    const day = toIstDateStr(null), period = FEATURES[feature][2];
    if (period) this.meter.count(feature, period === "day" ? day : day.slice(0, 7));
    if (feature === "routes") this.meter.count("maps", day);
    if (ACTIVITY[feature]) this.meter.add(ACTIVITY[feature]);
  }
}
