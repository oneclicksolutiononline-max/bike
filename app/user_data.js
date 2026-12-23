// One Durable Object per account. Its SQLite database holds only that person's data.
import { handleUserRequest, errRes, jsonRes, logEvent, toIstDateStr } from "./user_api.js";
import { USER_SCHEMA } from "./user_schema.js";
import { SUFI_SCHEMA } from "./sufi.js";
import { SESSION_SCHEMA, Sessions } from "./sessions.js";
import { DAY, Lru, Revisions, SYNC_SCHEMA, depsOf, difference } from "./sync.js";

/** The part of the D1 interface that user_api.js uses, on this object's own SQLite. */
function databaseOf(storage) {
  const sql = storage.sql;
  const statement = (query, params = []) => ({
    bind: (...args) => statement(query, args),
    async first() {
      return sql.exec(query, ...params).toArray()[0] ?? null;
    },
    async all() {
      return { success: true, results: sql.exec(query, ...params).toArray() };
    },
    async run() {
      return this.runNow();
    },
    runNow() {
      sql.exec(query, ...params).toArray();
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
function mediaOf(bucket, userId) {
  const full = (key) => `u/${userId}/${key}`;
  return {
    put: (key, ...rest) => bucket.put(full(key), ...rest),
    get: (key) => bucket.get(full(key)),
    delete: (key) => bucket.delete(full(key)),
    has: async (key) => (await bucket.head(full(key))) !== null,
  };
}

// Columns added after the first accounts were made.
const ADDED_COLUMNS = [["rides", "stats_json", "TEXT"], ["maintenance_bills", "client_id", "TEXT"], ["idempotency_keys", "path", "TEXT"]];

const SCHEMA_MARK = String([...JSON.stringify([USER_SCHEMA, ADDED_COLUMNS, SYNC_SCHEMA, SUFI_SCHEMA, SESSION_SCHEMA])].reduce((h, c) => (Math.imul(h, 31) + c.charCodeAt(0)) | 0, 7));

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
const OLD_TOKENS_UNTIL = Date.parse("2027-04-01");
// Requests of one person in a minute. A phone needs a handful.
const MOST_IN_A_MINUTE = 600;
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
    this.db = databaseOf(state.storage);
    this.ready = false;
    this.writing = 0;
    this.session = null;
    this.sessionChecks = 0;
    this.sessions = new Sessions(state.storage.sql);
    this.minute = { at: 0, n: 0 };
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
        for (const s of USER_SCHEMA.filter(isTable)) sql.exec(s);
        for (const [table, column, type] of ADDED_COLUMNS) {
          const has = sql.exec(`PRAGMA table_info(${table})`).toArray().some((c) => c.name === column);
          if (!has) sql.exec(`ALTER TABLE ${table} ADD COLUMN ${column} ${type}`).toArray();
        }
        // An index can be on a column that has only just been added.
        for (const s of USER_SCHEMA.filter((x) => !isTable(x))) sql.exec(s);
        for (const t of sql.exec("SELECT name FROM sqlite_master WHERE type = 'trigger' AND name LIKE 'sync_%'").toArray()) sql.exec(`DROP TRIGGER ${t.name}`);
        for (const s of [...SYNC_SCHEMA, ...SUFI_SCHEMA, ...SESSION_SCHEMA]) sql.exec(s);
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
      const user = await this.env.DB.prepare("SELECT session_version, legacy FROM users WHERE id = ?").bind(userId).first();
      // Signed out everywhere while asking: that answer may be from before.
      if (check !== this.sessionChecks) continue;
      this.session = user ? { sv: user.session_version, legacy: user.legacy === 1, until: Date.now() + TRUST_MS } : null;
      return user?.session_version === sv;
    }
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
    if (path === "/internal/sign-out-everywhere") return this.signOutEverywhere();
    if (path === "/internal/keys") return this.handOutKeys();
    if (path.startsWith("/internal/session/")) return this.sessionWork(path.split("/")[3], request);
    const signedOut = () => errRes("Please sign in.", 401, { needs_auth: true });
    const sv = Number(request.headers.get("X-Internal-Session"));
    if (!(await this.allows(userId, sv))) return signedOut();
    const { legacy } = this.session ?? {};
    await this.prepare(legacy);
    const sid = request.headers.get("X-Internal-Sid");
    if (sid ? !this.sessions.allows(sid, Number(request.headers.get("X-Internal-Gen")), sv) : Date.now() > OLD_TOKENS_UNTIL) return signedOut();
    if (this.tooBusy()) return errRes("Too many requests. Please wait a minute.", 429);
    const own = mediaOf(this.env.MEDIA, userId);
    // Photos from before accounts keep their old place.
    const media = legacy
      ? { ...own, get: async (key) => (await own.get(key)) ?? (key.startsWith("u/") ? null : this.env.MEDIA.get(key)),
        has: async (key) => (await own.has(key)) || (!key.startsWith("u/") && (await this.env.MEDIA.head(key)) !== null) }
      : own;
    if (path === "/api/live") return this.connect(request, url);
    if (path === "/api/sync" && request.method === "GET") return jsonRes({ ok: true, ...this.newsSince(url) });
    const make = () => handleUserRequest(request, {
      DB: this.db,
      MEDIA: media,
      CREDENTIALS_MASTER_KEY: this.env.CREDENTIALS_MASTER_KEY,
      part: (name, deps, run) => this.part(name, deps, run),
      atomic: (work) => this.atomic(work),
      admin: legacy === true,
      ...(legacy ? {} : { ownerKeys: () => this.ownerKeys() }),
    });
    if (request.method === "GET") {
      const deps = depsOf(url, toIstDateStr(null));
      return deps ? this.answer(request, url, deps, make) : make();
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
    const out = new Response(res.body, res);
    out.headers.set("X-Data-Tag", this.globalTag());
    if (news) {
      const text = JSON.stringify(news);
      out.headers.set("X-News", text.length > HEADER_MAX ? JSON.stringify({ ...news, changed: null }) : text);
    }
    return out;
  }
}
