// The signed-in phones of one person, kept with that person's own records. The object that
// answers every request also decides here whether the phone may ask, so signing a phone out
// works at once and no message about it can get lost.

/** Tokens from before phones had sessions of their own are taken until then. */
export const OLD_TOKENS_UNTIL = Date.parse("2027-04-01");
export const SESSION_DAYS = 60;
const DAY_MS = 864e5;
/** How long answers may still be on their way to a phone that has just been given a new token. */
const LATE_MS = 2 * 60 * 1000;
const MOST = 20;

export const SESSION_SCHEMA = [
  `CREATE TABLE IF NOT EXISTS sessions (id TEXT PRIMARY KEY, device TEXT NOT NULL, created_at TEXT NOT NULL, seen_at INTEGER NOT NULL,
    expires_at INTEGER NOT NULL, sv INTEGER NOT NULL, gen INTEGER NOT NULL DEFAULT 1, taken INTEGER NOT NULL DEFAULT 1, old_until INTEGER NOT NULL DEFAULT 0)`,
];

export class Sessions {
  #known = new Map();
  constructor(sql) {
    this.sql = sql;
  }

  #row(id) {
    if (!this.#known.has(id)) this.#known.set(id, this.sql.exec("SELECT * FROM sessions WHERE id = ?", id).toArray()[0] ?? null);
    return this.#known.get(id);
  }

  #save(row, change) {
    const next = { ...row, ...change };
    const names = Object.keys(change);
    this.sql.exec(`UPDATE sessions SET ${names.map((n) => `${n} = ?`).join(", ")} WHERE id = ?`, ...names.map((n) => change[n]), row.id).toArray();
    this.#known.set(row.id, next);
    return next;
  }

  open(device, sv) {
    const now = Date.now();
    const id = crypto.randomUUID();
    this.sql.exec("DELETE FROM sessions WHERE expires_at < ? OR sv <> ?", now, sv).toArray();
    // The one that was not used for the longest time makes room.
    this.sql.exec("DELETE FROM sessions WHERE id NOT IN (SELECT id FROM sessions ORDER BY seen_at DESC LIMIT ?)", MOST - 1).toArray();
    this.#known.clear();
    this.sql.exec("INSERT INTO sessions (id, device, created_at, seen_at, expires_at, sv) VALUES (?, ?, ?, ?, ?, ?)",
      id, String(device || "").slice(0, 80) || "Phone", new Date(now).toISOString(), now, now + SESSION_DAYS * DAY_MS, sv).toArray();
    return { id, gen: 1 };
  }

  /**
   * [gen] counts the tokens given to one phone. The one before the newest is good until the
   * newest has arrived, because the answer that carried it can be lost.
   */
  allows(id, gen, sv) {
    const row = this.#row(id);
    const now = Date.now();
    if (!row || row.sv !== sv || row.expires_at < now) return false;
    if (gen === row.gen) {
      if (!row.taken) this.#save(row, { taken: 1, old_until: now + LATE_MS });
      else if (now - row.seen_at > 36e5) this.#save(row, { seen_at: now });
      return true;
    }
    return gen === row.gen - 1 && (!row.taken || now < row.old_until);
  }

  /** A new token for the same phone. Asked for twice, it is the same one. */
  renew(id, gen, sv) {
    if (!this.allows(id, gen, sv)) return null;
    const row = this.#row(id);
    this.#save(row, {
      seen_at: Date.now(), expires_at: Date.now() + SESSION_DAYS * DAY_MS,
      ...(gen === row.gen ? { gen: gen + 1, taken: 0 } : {}),
    });
    return { id, gen: this.#row(id).gen };
  }

  close(id) {
    this.sql.exec("DELETE FROM sessions WHERE id = ?", id).toArray();
    this.#known.set(id, null);
  }

  closeAll() {
    this.sql.exec("DELETE FROM sessions").toArray();
    this.#known.clear();
  }

  list(current) {
    return this.sql.exec("SELECT id, device, created_at, seen_at FROM sessions WHERE expires_at > ? ORDER BY seen_at DESC", Date.now()).toArray()
      .map((r) => ({ id: r.id, device: r.device, created_at: r.created_at, seen_at: new Date(r.seen_at).toISOString(), current: r.id === current }));
  }
}
