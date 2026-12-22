// One Durable Object per account. Its SQLite database holds only that person's data.
import { handleUserRequest, errRes, logEvent, toIstDateStr } from "./user_api.js";
import { USER_SCHEMA } from "./user_schema.js";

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
  };
}

// Columns added after the first accounts were made.
const ADDED_COLUMNS = [["rides", "stats_json", "TEXT"]];

// Copied once for the account that owns the data from before accounts existed.
const LEGACY_TABLES = [
  "bikes", "readings", "rides", "ride_jobs", "ride_expenses", "income_entries", "fuel_logs", "vendors", "items",
  "maintenance_bills", "maintenance_items", "documents", "service_schedules", "saved_places", "audit_logs",
  "media_files", "route_traces", "integrations", "ai_usage_logs", "sync_conflicts",
];

// Answers that depend only on this person's records and today's date.
const KEEPABLE = /^\/api\/(dashboard|history|transactions|reports|documents|services|items|vendors|fuel|maintenance|bikes|places|integrations|income\/sources|trips\/months|rides\/[^/]+)$/;
// Sent as POST, but change nothing.
const CHANGES_NOTHING = /^\/api\/routes\/compute$/;
const KEEP_AT_MOST = 40;

/**
 * Every change of this person's records gets the next number. The tag made of it says whether
 * what a phone already has is still right, and is pushed to open apps, so nobody has to keep asking.
 */
export class UserData {
  constructor(state, env) {
    this.state = state;
    this.env = env;
    this.db = databaseOf(state.storage);
    this.ready = false;
    this.kept = { tag: null, answers: new Map() };
  }

  async prepare(legacy) {
    if (this.ready) return;
    await this.state.blockConcurrencyWhile(async () => {
      const sql = this.state.storage.sql;
      this.state.storage.transactionSync(() => {
        for (const s of USER_SCHEMA) sql.exec(s);
        for (const [table, column, type] of ADDED_COLUMNS) {
          const has = sql.exec(`PRAGMA table_info(${table})`).toArray().some((c) => c.name === column);
          if (!has) sql.exec(`ALTER TABLE ${table} ADD COLUMN ${column} ${type}`).toArray();
        }
      });
      const done = sql.exec("SELECT value FROM app_config WHERE key = 'legacy_import'").toArray()[0];
      if (legacy && !done) await this.importLegacy();
      this.rev = Number(sql.exec("SELECT value FROM app_config WHERE key = 'rev'").toArray()[0]?.value || 0);
      this.ready = true;
    });
  }

  /** Number of the last change, today's date in India, and the server version. */
  tag() {
    return `${this.rev}.${toIstDateStr(null)}.${String(this.env.VERSION?.id || "dev").slice(0, 8)}`;
  }

  changed() {
    this.rev += 1;
    this.state.storage.sql.exec("INSERT OR REPLACE INTO app_config (key, value, updated_at) VALUES ('rev', ?, ?)", String(this.rev), new Date().toISOString()).toArray();
    const tag = this.tag();
    for (const ws of this.state.getWebSockets?.() ?? []) {
      try {
        ws.send(tag);
      } catch {
        // That app has just gone away.
      }
    }
  }

  connect(request) {
    if (request.headers.get("Upgrade")?.toLowerCase() !== "websocket") return errRes("This address is for live updates.", 426);
    const { 0: client, 1: server } = new WebSocketPair();
    // The object may sleep while phones stay connected.
    this.state.acceptWebSocket(server);
    server.send(this.tag());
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

  /** Runs [make] only when neither the phone nor this object has the current answer. */
  async answer(request, path, make) {
    const tag = this.tag();
    const headers = { ETag: tag, "Cache-Control": "no-store" };
    if (request.headers.get("If-None-Match") === tag) return new Response(null, { status: 304, headers });
    if (this.kept.tag !== tag) this.kept = { tag, answers: new Map() };
    const { answers } = this.kept;
    const key = path + new URL(request.url).search;
    let body = answers.get(key);
    if (body === undefined) {
      const res = await make();
      if (res.status !== 200) return res;
      body = await res.text();
      if (answers.size >= KEEP_AT_MOST) answers.delete(answers.keys().next().value);
      if (this.tag() === tag) answers.set(key, body);
    }
    return new Response(body, { headers: { ...headers, "Content-Type": "application/json; charset=utf-8" } });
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
    const legacy = request.headers.get("X-Internal-Legacy") === "1";
    await this.prepare(legacy);
    const own = mediaOf(this.env.MEDIA, userId);
    // Photos from before accounts keep their old place.
    const media = legacy
      ? { ...own, get: async (key) => (await own.get(key)) ?? this.env.MEDIA.get(key) }
      : own;
    const path = new URL(request.url).pathname;
    if (path === "/api/live") return this.connect(request);
    const make = () => handleUserRequest(request, {
      DB: this.db,
      MEDIA: media,
      CREDENTIALS_MASTER_KEY: this.env.CREDENTIALS_MASTER_KEY,
    });
    if (request.method === "GET") return KEEPABLE.test(path) ? this.answer(request, path, make) : make();
    const res = await make();
    if (res.status < 400 && !CHANGES_NOTHING.test(path)) this.changed();
    const out = new Response(res.body, res);
    out.headers.set("X-Data-Tag", this.tag());
    return out;
  }
}
