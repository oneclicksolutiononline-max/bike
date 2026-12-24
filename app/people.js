// People who use a vehicle again and again: the family, or a driver. Everyone has a link of their
// own that stays good. With it they start and end their own trips and enter petrol they paid for,
// and see their own account; nobody has to sign in. The owner sees everyone's.
import { errRes, jsonRes, nowIso, rsToPaise, toIstDateStr, uid } from "./user_api.js";
import { cleanName, hashOf, newToken } from "./shares.js";

// Their tables are in schema.sql. In people_money, 'gave' means that this person gave the owner
// money, and 'got' the other way round.
const MOST = 20;

export class People {
  constructor(storage, accounts) {
    Object.assign(this, { sql: storage.sql, storage, accounts });
  }
  all(query, ...a) { return this.sql.exec(query, ...a).toArray(); }
  one(query, ...a) { return this.all(query, ...a)[0] ?? null; }

  /** What nobody else rode or paid for: the owner's own part. */
  own(bikeId) {
    const month = `${toIstDateStr(null).slice(0, 7)}%`;
    const r = this.one("SELECT COUNT(*) AS month_trips, COALESCE(SUM(distance_m), 0) AS month_m, COALESCE(SUM(est_fuel_cost_paise), 0) AS month_cost_paise FROM rides WHERE bike_id = ? AND person_id IS NULL AND status != 'open' AND business_date LIKE ?", bikeId, month);
    return { ...r, month_petrol_paise: this.one("SELECT COALESCE(SUM(amount_paise), 0) AS n FROM fuel_logs WHERE bike_id = ? AND paid_by IS NULL AND business_date LIKE ?", bikeId, month).n };
  }

  byToken(token) { return this.one("SELECT p.* FROM people p JOIN bikes b ON b.id = p.bike_id AND b.is_active = 1 WHERE p.token = ? AND p.gone_at IS NULL", token); }

  /** What the trips of someone cost, and what they have paid. Above zero the owner owes them. */
  account(id) {
    const month = `${toIstDateStr(null).slice(0, 7)}%`;
    const trips = this.one(`SELECT COUNT(*) AS trips, COALESCE(SUM(distance_m), 0) AS distance_m, COALESCE(SUM(est_fuel_cost_paise), 0) AS cost_paise,
      COALESCE(SUM(CASE WHEN business_date LIKE ?1 THEN 1 END), 0) AS month_trips, COALESCE(SUM(CASE WHEN business_date LIKE ?1 THEN distance_m END), 0) AS month_m,
      COALESCE(SUM(CASE WHEN business_date LIKE ?1 THEN est_fuel_cost_paise END), 0) AS month_cost_paise FROM rides WHERE person_id = ?2 AND status != 'open'`, month, id);
    const { n: petrol, month: monthPetrol } = this.one("SELECT COALESCE(SUM(amount_paise), 0) AS n, COALESCE(SUM(CASE WHEN business_date LIKE ? THEN amount_paise END), 0) AS month FROM fuel_logs WHERE paid_by = ?", month, id);
    const money = this.one("SELECT COALESCE(SUM(CASE kind WHEN 'gave' THEN amount_paise ELSE -amount_paise END), 0) AS n FROM people_money WHERE person_id = ?", id).n;
    return { ...trips, petrol_paise: petrol, month_petrol_paise: monthPetrol, money_paise: money, balance_paise: petrol + money - trips.cost_paise };
  }

  /** Everything of one person, newest first. */
  entries(id, most = 60) {
    return [
      ...this.all("SELECT id, 'trip' AS kind, start_at AS at, business_date, distance_m, est_fuel_cost_paise AS amount_paise, start_place, end_place FROM rides WHERE person_id = ? AND status != 'open' ORDER BY start_at DESC LIMIT ?", id, most),
      ...this.all("SELECT id, 'petrol' AS kind, filled_at AS at, business_date, qty_ml, amount_paise FROM fuel_logs WHERE paid_by = ? ORDER BY filled_at DESC LIMIT ?", id, most),
      ...this.all("SELECT id, kind, created_at AS at, business_date, amount_paise, note FROM people_money WHERE person_id = ? ORDER BY created_at DESC LIMIT ?", id, most),
    ].sort((a, b) => (a.at < b.at ? 1 : -1)).slice(0, most);
  }

  /** What the owner asks, under /api/people. */
  async owner(request, url, userId) {
    const method = request.method, [, , , id, what, entry] = url.pathname.split("/");
    const body = ["POST", "PUT"].includes(method) ? await request.json().catch(() => ({})) : {};
    const link = (token) => (token ? `${url.origin}/ride#${token}` : null);
    if (!id && method === "GET") {
      const bikeId = url.searchParams.get("bike_id") || "";
      return jsonRes({ ok: true, me: this.own(bikeId), people: this.all("SELECT * FROM people WHERE bike_id = ? AND gone_at IS NULL ORDER BY created_at", bikeId).map((p) => ({ id: p.id, name: p.name, url: link(p.token), ...this.account(p.id) })) });
    }
    if (!id && method === "POST") {
      const bike = this.one("SELECT id FROM bikes WHERE id = ? AND is_active = 1", String(body.bike_id || "")), name = cleanName(body.name);
      if (!bike) return errRes("Bike not found.", 404);
      if (!name) return errRes("Enter a name.");
      const there = this.all("SELECT name FROM people WHERE bike_id = ? AND gone_at IS NULL", bike.id);
      if (there.some((p) => p.name.toLowerCase() === name.toLowerCase())) return errRes(`${name} is there already.`, 409);
      if (there.length >= MOST) return errRes(`A vehicle can have ${MOST} people.`, 409);
      const p = { id: uid("person"), token: await this.link(userId) };
      this.all("INSERT INTO people (id, bike_id, name, token, created_at) VALUES (?, ?, ?, ?, ?)", p.id, bike.id, name, p.token, nowIso());
      return jsonRes({ ok: true, person: { id: p.id, name, url: link(p.token), ...this.account(p.id) } }, 201);
    }
    const p = id && this.one("SELECT * FROM people WHERE id = ? AND gone_at IS NULL", id);
    if (!p) return errRes("Not found", 404);
    if (!what && method === "GET") return jsonRes({ ok: true, person: { id, name: p.name, url: link(p.token), ...this.account(id) }, entries: this.entries(id) });
    if ((!what && method === "DELETE") || (what === "link" && method === "POST")) {
      if (this.one("SELECT 1 FROM shares WHERE person_id = ? AND status = 'riding'", id)) return errRes(`${p.name} is on a trip now. End it first.`, 409);
      // First the new one, so that a failure leaves the old one good.
      const token = method === "POST" ? await this.link(userId) : null;
      if (p.token) await this.accounts.prepare("DELETE FROM vehicle_links WHERE hash = ?").bind(await hashOf(p.token)).run();
      this.all("UPDATE people SET token = ?, gone_at = ? WHERE id = ?", token, token ? null : nowIso(), id);
      return jsonRes({ ok: true, url: link(token) });
    }
    if (what === "money" && method === "POST") {
      const amount = rsToPaise(body.amount), key = typeof body.id === "string" && /^[A-Za-z0-9-]{8,64}$/.test(body.id) ? body.id : uid("money");
      if (!["gave", "got"].includes(body.kind)) return errRes("Invalid request.");
      if (!(amount > 0 && amount <= 1e8)) return errRes("Enter an amount.");
      this.all("INSERT OR IGNORE INTO people_money (id, person_id, kind, amount_paise, business_date, note, created_at) VALUES (?, ?, ?, ?, ?, ?, ?)",
        key, id, body.kind, amount, toIstDateStr(null), String(body.note ?? "").trim().slice(0, 120) || null, nowIso());
      return jsonRes({ ok: true, person: { id, name: p.name, ...this.account(id) } }, 201);
    }
    if (what === "money" && entry && method === "DELETE") {
      this.all("DELETE FROM people_money WHERE id = ? AND person_id = ?", entry, id);
      return jsonRes({ ok: true, person: { id, name: p.name, ...this.account(id) } });
    }
    return errRes("Not found", 404);
  }

  async link(userId) {
    const token = newToken();
    await this.accounts.prepare("INSERT INTO vehicle_links (hash, user_id, created_at) VALUES (?, ?, ?)").bind(await hashOf(token), userId, nowIso()).run();
    return token;
  }
}
