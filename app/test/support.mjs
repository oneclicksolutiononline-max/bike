// A Worker, its accounts database and its objects in memory, for the tests.
import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { DatabaseSync } from "node:sqlite";
import worker, { UserData } from "../worker.js";
import { hashPin } from "../user_api.js";
import { USER_SCHEMA } from "../user_schema.js";

export const APP_DIR = path.resolve(import.meta.dirname, "..");

export function createD1Shim(db) {
  const wrapStmt = (sql, params = []) => ({
    bind(...args) {
      return wrapStmt(sql, args);
    },
    async first() {
      const stmt = db.prepare(sql);
      const row = stmt.get(...params);
      return row ?? null;
    },
    async all() {
      const stmt = db.prepare(sql);
      const results = stmt.all(...params);
      return { results, success: true };
    },
    async run() {
      const stmt = db.prepare(sql);
      // As D1 does it: a statement that gives rows back is asked for them.
      if (/^\s*(SELECT|PRAGMA)/i.test(sql)) return { success: true, results: stmt.all(...params), meta: { changes: 0 } };
      const info = stmt.run(...params);
      return { success: true, meta: { changes: Number(info.changes || 0), last_row_id: Number(info.lastInsertRowid || 0) } };
    },
  });
  return {
    prepare: (sql) => wrapStmt(sql),
    async batch(stmts) {
      db.exec("BEGIN");
      try {
        const out = [];
        for (const s of stmts) out.push(await s.run());
        db.exec("COMMIT");
        return out;
      } catch (e) {
        db.exec("ROLLBACK");
        throw e;
      }
    },
  };
}

export function createMediaShim() {
  const map = new Map();
  return {
    async put(key, buf, opts = {}) {
      map.set(key, { uploaded: new Date(), bytes: new Uint8Array(buf), contentType: opts.httpMetadata?.contentType || "application/octet-stream" });
    },
    async get(key) {
      const item = map.get(key);
      if (!item) return null;
      return {
        body: item.bytes,
        httpMetadata: { contentType: item.contentType },
        writeHttpMetadata(h) { h.set("Content-Type", item.contentType); },
        async arrayBuffer() { return item.bytes.buffer.slice(item.bytes.byteOffset, item.bytes.byteOffset + item.bytes.byteLength); },
      };
    },
    async delete(key) {
      for (const k of [key].flat()) map.delete(k);
    },
    async head(key) {
      return map.has(key) ? {} : null;
    },
    async list({ limit = 1000, cursor, prefix = "" } = {}) {
      const keys = [...map.keys()].filter((k) => k.startsWith(prefix)).sort(), from = Number(cursor || 0), objects = keys.slice(from, from + limit).map((key) => ({ key, size: map.get(key).bytes.length, uploaded: map.get(key).uploaded }));
      return { objects, truncated: from + limit < keys.length, cursor: String(from + limit) };
    },
    _age: (key, date) => { map.get(key).uploaded = date; },
    _keys: () => Array.from(map.keys()),
  };
}

/** The storage a Durable Object gets, on a private in-memory database. */
export function createObjectStorage() {
  const db = new DatabaseSync(":memory:");
  let inTransaction = false, alarm = null;
  return {
    db,
    getAlarm: async () => alarm,
    setAlarm: async (t) => { alarm = Number(t); },
    deleteAlarm: async () => { alarm = null; },
    deleteAll: async () => {
      db.exec("PRAGMA foreign_keys = OFF");
      for (const { type, name } of db.prepare("SELECT type, name FROM sqlite_master WHERE type IN ('table', 'trigger') AND name NOT LIKE 'sqlite_%' ORDER BY type DESC").all()) db.exec(`DROP ${type} IF EXISTS ${name}`);
      db.exec("PRAGMA foreign_keys = ON");
    },
    sql: {
      exec(query, ...params) {
        const rows = db.prepare(query).all(...params);
        return { toArray: () => rows, rowsRead: rows.length, rowsWritten: /^\s*(INSERT|UPDATE|DELETE|REPLACE)/i.test(query) ? 1 : 0, [Symbol.iterator]: () => rows[Symbol.iterator]() };
      },
      get databaseSize() {
        return db.prepare("PRAGMA page_count").get().page_count * 4096;
      },
    },
    async transaction(run) {
      assert.equal(inTransaction, false, "two transactions at once");
      inTransaction = true;
      db.exec("BEGIN");
      try {
        const out = await run();
        db.exec("COMMIT");
        return out;
      } catch (e) {
        db.exec("ROLLBACK");
        throw e;
      } finally {
        inTransaction = false;
      }
    },
    transactionSync(run) {
      if (inTransaction) {
        db.exec("SAVEPOINT inner_one");
        try {
          const out = run();
          db.exec("RELEASE inner_one");
          return out;
        } catch (e) {
          db.exec("ROLLBACK TO inner_one; RELEASE inner_one");
          throw e;
        }
      }
      inTransaction = true;
      db.exec("BEGIN");
      try {
        const out = run();
        db.exec("COMMIT");
        return out;
      } catch (e) {
        db.exec("ROLLBACK");
        throw e;
      } finally {
        inTransaction = false;
      }
    },
  };
}

export const MIGRATIONS = fs.readdirSync(path.join(APP_DIR, "migrations")).sort();
export const readMigration = (f) => fs.readFileSync(path.join(APP_DIR, "migrations", f), "utf8");

/**
 * `accounts` is the shared D1 database, `db` the owner's private one, and
 * `dbOf(id)` anyone else's.
 */
export async function setupEnv({ seedV1 = "" } = {}) {
  const accounts = new DatabaseSync(":memory:");
  accounts.exec(readMigration(MIGRATIONS[0]));
  if (seedV1) accounts.exec(seedV1);
  for (const f of MIGRATIONS.slice(1)) accounts.exec(readMigration(f));
  accounts.exec(`INSERT INTO users (id, email, legacy, created_at, updated_at) VALUES ('usr_owner', 'owner@example.com', 1, '', '')`);
  const objects = new Map();
  const mails = [];
  const sockets = [];
  const env = {
    DB: createD1Shim(accounts),
    MEDIA: createMediaShim(),
    SESSION_SECRET: "test-secret-key-at-least-32-chars-long-012345",
    CREDENTIALS_MASTER_KEY: "0123456789abcdef0123456789abcdef",
    // The tests ask more in a minute than any phone does.
    MOST_IN_A_MINUTE: "1000000",
    EMAIL: { send: async (m) => { mails.push(m); return { messageId: "m" }; } },
  };
  const open = (id) => {
    if (!objects.has(id)) {
      const storage = createObjectStorage();
      for (const q of USER_SCHEMA) storage.db.exec(q);
      objects.set(id, { storage, object: new UserData({ storage, blockConcurrencyWhile: (f) => f(), getWebSockets: () => (id === "usr_owner" ? sockets : []) }, env) });
    }
    return objects.get(id);
  };
  env.USERS = { idFromName: (id) => id, get: (id) => ({ fetch: (r) => open(id).object.fetch(r) }) };
  /** Lets every alarm go off that is set, also those that are set by it. */
  const alarms = async () => {
    for (let round = 0; round < 6; round++) {
      let any = false;
      for (const { storage, object } of [...objects.values()]) {
        const at = await storage.getAlarm();
        if (at === null || at > Date.now() + 3600e3) continue;
        await storage.deleteAlarm();
        await object.alarm();
        any = true;
      }
      if (!any) return;
    }
  };
  return { accounts, sockets, alarms, objectOf: (id) => open(id).object, db: open("usr_owner").storage.db, dbOf: (id) => open(id).storage.db, env, mails };
}

export async function callApi(env, method, urlPath, { body, cookie, headers = {} } = {}) {
  const h = { ...headers };
  if (body !== undefined) h["Content-Type"] = "application/json";
  if (cookie) h["Cookie"] = cookie;
  const req = new Request(`https://bike-api.test${urlPath}`, {
    method,
    headers: h,
    body: body !== undefined ? JSON.stringify(body) : undefined,
  });
  const res = await worker.fetch(req, env, {});
  const text = await res.text();
  let json = null;
  try { json = JSON.parse(text); } catch { /* non-json */ }
  const setCookie = res.headers.get("Set-Cookie");
  return { status: res.status, json, text, setCookie };
}

export async function authCookie(env) {
  const salt = "00112233445566778899aabbccddeeff";
  for (const [k, v] of [["pin_salt", salt], ["pin_hash", await hashPin("1234", salt)]]) {
    await env.DB.prepare("INSERT OR REPLACE INTO app_config (key, value, updated_at) VALUES (?, ?, '')").bind(k, v).run();
  }
  const r = await callApi(env, "POST", "/api/auth/login", { body: { pin: "1234" } });
  assert.equal(r.status, 200, r.text);
  return r.setCookie.split(";")[0];
}

/** Signs a new person up by email and returns their cookie and id. */
export async function newPerson({ env, mails }, email, name = "Asha") {
  await callApi(env, "POST", "/api/auth/code", { body: { email }, headers: { "CF-Connecting-IP": email } });
  const v = await callApi(env, "POST", "/api/auth/code/verify", { body: { email, code: mails.at(-1).subject.slice(0, 6) } });
  assert.equal(v.json.new_user, true, v.text);
  const s = await callApi(env, "POST", "/api/auth/signup", {
    body: { signup_token: v.json.signup_token, first_name: name, surname: "Test", birth_date: "1995-04-03", country: "India", phone: "+91 9000000000" },
  });
  assert.equal(s.status, 200, s.text);
  return { cookie: s.setCookie.split(";")[0], id: s.json.user.id, user: s.json.user };
}
