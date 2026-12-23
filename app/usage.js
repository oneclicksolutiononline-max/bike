// Counting what one person uses, inside their own object, and handing it in.
//
// Counting must not cost more than what it counts: most of it stays in memory and is written
// together with something that costs real money, or after a number of requests.
import { logEvent } from "./user_api.js";

export const USAGE_SCHEMA = [
  "CREATE TABLE IF NOT EXISTS usage_open (day TEXT NOT NULL, metric TEXT NOT NULL, units INTEGER NOT NULL, PRIMARY KEY (day, metric)) WITHOUT ROWID",
  // What is on its way, under a number. It is sent again under the same number until it has arrived.
  "CREATE TABLE IF NOT EXISTS usage_sent (one INTEGER PRIMARY KEY CHECK (one = 1), seq INTEGER NOT NULL, rows_json TEXT)",
  "CREATE TABLE IF NOT EXISTS quota (feature TEXT NOT NULL, period TEXT NOT NULL, n INTEGER NOT NULL, PRIMARY KEY (feature, period)) WITHOUT ROWID",
];

/** Requests that may be counted in memory only. */
const LOOSE = 60;
const SOON_MS = 2000, FIRST_MS = 60000, LATE_MS = 30 * 60000;
const paid = (metric) => metric.startsWith("claude.") || metric.startsWith("google.") || metric.startsWith("ai.");

export class Meter {
  constructor(storage, today) {
    this.storage = storage;
    this.today = today;
    this.open = new Map();
    this.loose = 0;
  }
  add(metric, units = 1) {
    if (!(units > 0)) return;
    this.open.set(metric, (this.open.get(metric) || 0) + Math.round(units));
  }

  /** At the end of a request. */
  async keep() {
    const urgent = [...this.open.keys()].some(paid), first = this.seen !== this.today();
    if (!urgent && !first && ++this.loose < LOOSE) return;
    // The first request of a day also says that this person is around.
    this.seen = this.today();
    this.write();
    const at = await this.storage.getAlarm?.();
    const when = Date.now() + (urgent ? SOON_MS : first ? FIRST_MS : LATE_MS);
    if (at === undefined) return;
    if (at === null || at > when) await this.storage.setAlarm(when);
  }
  write() {
    const day = this.today(), sql = this.storage.sql;
    for (const [metric, units] of this.open) {
      sql.exec("INSERT INTO usage_open (day, metric, units) VALUES (?, ?, ?) ON CONFLICT (day, metric) DO UPDATE SET units = units + excluded.units", day, metric, units).toArray();
    }
    this.open.clear();
    this.loose = 0;
  }

  // ---------- Limits for one person ----------
  used(feature, period) {
    return Number(this.storage.sql.exec("SELECT n FROM quota WHERE feature = ? AND period = ?", feature, period).toArray()[0]?.n || 0);
  }
  count(feature, period) {
    const sql = this.storage.sql;
    sql.exec("INSERT INTO quota (feature, period, n) VALUES (?, ?, 1) ON CONFLICT (feature, period) DO UPDATE SET n = n + 1", feature, period).toArray();
    // Only this month's numbers are of use.
    sql.exec("DELETE FROM quota WHERE period < ?", period.slice(0, 7)).toArray();
  }

  // ---------- Handing in ----------
  /**
   * Adds everything counted so far to the accounts database. However often it is tried, each
   * number is added once. Returns whether something was handed in.
   */
  async handIn(DB, userId, room) {
    this.write();
    const sql = this.storage.sql;
    let sent = sql.exec("SELECT * FROM usage_sent").toArray()[0];
    if (!sent?.rows_json) {
      const rows = sql.exec("SELECT * FROM usage_open").toArray();
      if (!rows.length && !room) return false;
      sent = { seq: Number(sent?.seq || 0) + 1, rows_json: JSON.stringify({ rows, room }) };
      this.storage.transactionSync(() => {
        sql.exec("INSERT OR REPLACE INTO usage_sent (one, seq, rows_json) VALUES (1, ?, ?)", sent.seq, sent.rows_json).toArray();
        sql.exec("DELETE FROM usage_open").toArray();
      });
    }
    const { rows, room: size } = JSON.parse(sent.rows_json), now = new Date().toISOString(), day = this.today();
    const fresh = "COALESCE((SELECT seq FROM usage_seq WHERE user_id = ?), 0) < ?";
    const stmts = rows.flatMap((r) => [
      DB.prepare(`INSERT INTO usage_total (day, metric, units) SELECT ?, ?, ? WHERE ${fresh} ON CONFLICT (day, metric) DO UPDATE SET units = units + excluded.units`)
        .bind(r.day, r.metric, r.units, userId, sent.seq),
      DB.prepare(`INSERT INTO usage_user (month, user_id, metric, units) SELECT ?, ?, ?, ? WHERE ${fresh} ON CONFLICT (month, user_id, metric) DO UPDATE SET units = units + excluded.units`)
        .bind(r.day.slice(0, 7), userId, r.metric, r.units, userId, sent.seq),
    ]);
    if (size) {
      stmts.push(DB.prepare("INSERT OR REPLACE INTO user_storage (user_id, db_bytes, media_bytes, files, kinds_json, updated_at) VALUES (?, ?, ?, ?, ?, ?)")
        .bind(userId, size.db_bytes, size.media_bytes, size.files, JSON.stringify(size.kinds), now));
    }
    stmts.push(
      DB.prepare("UPDATE users SET last_seen_day = ? WHERE id = ? AND COALESCE(last_seen_day, '') < ?").bind(day, userId, day),
      DB.prepare("INSERT INTO usage_seq (user_id, seq) VALUES (?, ?) ON CONFLICT (user_id) DO UPDATE SET seq = excluded.seq WHERE excluded.seq > seq").bind(userId, sent.seq),
    );
    const done = await DB.batch(stmts);
    if (size) {
      // Adding up everyone is not repeated for each of many people.
      await DB.prepare(`INSERT OR REPLACE INTO storage_daily (day, db_bytes, media_bytes, d1_bytes, people, updated_at) SELECT ?1, SUM(db_bytes), SUM(media_bytes), ?2, COUNT(*), ?3 FROM user_storage
        WHERE NOT EXISTS (SELECT 1 FROM storage_daily WHERE day = ?1 AND people > 100 AND updated_at > ?4) HAVING COUNT(*) > 0`)
        .bind(day, Number(done.at(-1)?.meta?.size_after || 0), now, new Date(Date.now() - 36e5).toISOString()).run();
    }
    sql.exec("UPDATE usage_sent SET rows_json = NULL").toArray();
    return true;
  }
}

/** Counts one answer of Claude, by the model that really wrote it. */
export function countClaude(meter, data) {
  const u = data?.usage;
  if (!u) return;
  const read = Number(u.cache_read_input_tokens || 0), written = Number(u.cache_creation_input_tokens || 0), fresh = Number(u.input_tokens || 0);
  const kind = String(data.model || "unknown") + (String(data.model).startsWith("claude-haiku") && read + written + fresh > 100000 ? "+100k" : "");
  meter.add(`claude.in:${kind}`, fresh);
  meter.add(`claude.out:${kind}`, Number(u.output_tokens || 0));
  meter.add(`claude.cache_write:${kind}`, written);
  meter.add(`claude.cache_read:${kind}`, read);
}

/** What this person's records take up, by kind. */
export function roomOf(storage) {
  const sql = storage.sql, kinds = {};
  let media = 0, files = 0;
  for (const r of sql.exec("SELECT category, COUNT(*) AS n, SUM(size_bytes) AS bytes FROM media_files GROUP BY category").toArray()) {
    kinds[r.category] = Number(r.bytes || 0);
    media += Number(r.bytes || 0);
    files += Number(r.n);
  }
  const [gps] = sql.exec("SELECT COUNT(*) AS n, COALESCE(SUM(byte_size), 0) AS bytes FROM route_traces").toArray();
  files += Number(gps.n);
  media += Number(gps.bytes);
  const [lines] = sql.exec("SELECT COALESCE(SUM(LENGTH(track_polyline)), 0) AS bytes FROM rides").toArray();
  return { db_bytes: Number(storage.sql.databaseSize || 0), media_bytes: media, files, kinds: { ...kinds, gps_points: Number(gps.bytes), routes: Number(lines.bytes) } };
}
