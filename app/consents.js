// What people approved, and when they took it back.
//
// The Digital Personal Data Protection Act, 2023 wants a notice before every consent (section 5),
// a consent that is specific and can be taken back as easily as it was given (section 6), and that
// whoever keeps the data can prove both (section 6(10)). So each answer is one row: which wording,
// in which language, given or taken back, when, and from which phone. Rows are only ever added.
// Each one is sealed with the one before it, so a row that was changed or left out later shows.
import { NOW, TEXTS } from "./consent-texts.js";
import { errRes, jsonRes, nowIso, toHex } from "./user_api.js";

export const PURPOSES = Object.keys(TEXTS[NOW].en).filter((k) => k !== "common");
const CHOICES = ["given", "refused", "taken_back"];
export const CONSENT_SCHEMA = [
  `CREATE TABLE IF NOT EXISTS consents (n INTEGER PRIMARY KEY AUTOINCREMENT, id TEXT NOT NULL UNIQUE, purpose TEXT NOT NULL, version TEXT NOT NULL, lang TEXT NOT NULL,
    choice TEXT NOT NULL, at TEXT NOT NULL, phone_at TEXT, app_version TEXT, device TEXT, about TEXT, seal TEXT NOT NULL)`,
  "CREATE TRIGGER IF NOT EXISTS consents_stay BEFORE UPDATE ON consents BEGIN SELECT RAISE(ABORT, 'A consent is never changed'); END",
  "CREATE TRIGGER IF NOT EXISTS consents_kept BEFORE DELETE ON consents BEGIN SELECT RAISE(ABORT, 'A consent is never removed'); END",
];
const FIELDS = ["id", "purpose", "version", "lang", "choice", "at", "phone_at", "app_version", "device", "about"];
const line = (v, n) => String(v ?? "").replace(/[^\p{L}\p{N} ().:_+-]/gu, "").trim().slice(0, n) || null;

/** Words that people no longer see in the app, for their receipt. */
function oldWords(r) {
  const all = TEXTS[r.version]?.[r.lang], t = all?.[r.purpose], now = TEXTS[NOW][r.lang]?.[r.purpose];
  if (!t || JSON.stringify(t) === JSON.stringify(now)) return {};
  return { words: { title: t.title, parts: ["data", "use", "who", "without"].map((k) => ({ head: all.common[k], text: t[k] })) } };
}

/** What is sealed: the row, the exact words that were shown, and the seal before it. */
async function sealOf(row, before) {
  const words = TEXTS[row.version]?.[row.lang]?.[row.purpose] ?? null;
  // Without the name of a rider, so that it still proves something once names are gone.
  const said = JSON.stringify([before, ...FIELDS.filter((f) => f !== "about").map((f) => row[f] ?? null), words && Object.values(words)]);
  return toHex(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(said)));
}

export class Consents {
  constructor(storage) {
    this.sql = storage.sql;
  }
  rows() { return this.sql.exec("SELECT * FROM consents ORDER BY n").toArray(); }

  /** One after the other, because each is sealed with the one before. */
  add(row) {
    const mine = (this.turn ?? Promise.resolve()).then(async () => {
      if (this.sql.exec("SELECT 1 FROM consents WHERE id = ?", row.id).toArray().length) return;
      const last = this.sql.exec("SELECT seal FROM consents ORDER BY n DESC LIMIT 1").toArray()[0]?.seal ?? "";
      const seal = await sealOf(row, last);
      this.sql.exec(`INSERT INTO consents (${FIELDS.join(", ")}, seal) VALUES (${FIELDS.map(() => "?").join(", ")}, ?)`, ...FIELDS.map((f) => row[f] ?? null), seal).toArray();
    });
    this.turn = mine.catch(() => {});
    return mine;
  }

  /** The newest answer for each purpose. */
  state() {
    const out = {};
    for (const r of this.rows()) if (PURPOSES.includes(r.purpose)) out[r.purpose] = { choice: r.choice, version: r.version, at: r.at };
    return out;
  }

  async owner(request, url) {
    const what = `${request.method} ${url.pathname}`;
    if (what === "GET /api/consents") return jsonRes({ ok: true, version: NOW, state: this.state(), rows: this.rows().filter((r) => PURPOSES.includes(r.purpose)).map((r) => ({ ...r, ...oldWords(r) })), whole: await whole(this.rows()) });
    if (what !== "POST /api/consents") return errRes("Not found", 404);
    const body = await request.json(), answers = Array.isArray(body.answers) ? body.answers.slice(0, 20) : [], at = nowIso();
    const good = answers.filter((a) => PURPOSES.includes(a?.purpose) && CHOICES.includes(a.choice) && TEXTS[a.version]?.[a.lang]?.[a.purpose] && /^[A-Za-z0-9-]{8,60}$/.test(a.id || ""));
    if (!good.length || good.length !== answers.length) return errRes("This approval is not known. Update My Bike.", 422);
    for (const a of good) {
      await this.add({ id: a.id, purpose: a.purpose, version: a.version, lang: a.lang, choice: a.choice, at, phone_at: line(a.at, 40), app_version: line(body.version, 30), device: line(body.device, 80) });
    }
    return jsonRes({ ok: true, version: NOW, state: this.state() });
  }

  /** Someone with a link agreed on its page, by starting, that the owner sees where the vehicle is. */
  rider(rideId, name, { lang, app }) {
    return this.add({ id: `ride-${rideId}`, purpose: "rider", version: "ride-1", lang: line(lang, 5) || "en", choice: "given", at: nowIso(), phone_at: null, app_version: null, device: app ? "My Bike" : "Browser", about: line(name, 80) });
  }
}

/** Whether every row is there as it was written. */
export async function whole(rows) {
  let before = "";
  for (const r of rows) {
    if ((await sealOf(r, before)) !== r.seal) return false;
    before = r.seal;
  }
  return true;
}
