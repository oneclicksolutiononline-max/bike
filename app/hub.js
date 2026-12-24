// One object for the whole business. It wakes up a few seconds after something was used, looks
// at the budgets, tells the Super Admin's open app, and once a day checks payments and asks the
// providers for their own numbers. Between that it sleeps and costs nothing.
import { HUB, daily, review } from "./admin.js";
import { sweep } from "./erase.js";
import { errRes, jsonRes, logEvent, todayIst, withKeys } from "./user_api.js";

const SOON_MS = 2000;
/** Half past three in the morning in India. */
const nextNight = () => { const d = new Date(Date.now() + 198e5); d.setUTCHours(3, 30, 0, 0); let t = d.getTime() - 198e5; while (t <= Date.now()) t += 864e5; return t; };

export const isHub = (userId) => userId === HUB;

export class Hub {
  constructor(state, env) {
    this.storage = state.storage;
    // With the keys, as the addresses have them: at night nobody is there to bring them.
    this.env = withKeys(env);
    this.storage.sql.exec("CREATE TABLE IF NOT EXISTS hub (key TEXT PRIMARY KEY, value TEXT)").toArray();
  }
  get(key) {
    return this.storage.sql.exec("SELECT value FROM hub WHERE key = ?", key).toArray()[0]?.value ?? null;
  }
  set(key, value) {
    this.storage.sql.exec("INSERT OR REPLACE INTO hub (key, value) VALUES (?, ?)", key, value).toArray();
  }

  async fetch(path) {
    if (path === "/internal/hub/state") return jsonRes({ last_review: this.get("reviewed"), last_daily: this.get("daily"), daily_result: JSON.parse(this.get("daily_result") || "null") });
    if (path !== "/internal/hub/used") return errRes("Not found", 404);
    const at = await this.storage.getAlarm();
    this.set("due", "1");
    // Many people at the same moment are looked at together.
    if (at === null || at > Date.now() + SOON_MS) await this.storage.setAlarm(Date.now() + SOON_MS);
    return jsonRes({ ok: true });
  }

  async alarm() {
    let next = null;
    try {
      if (this.get("daily") !== todayIst() && new Date(Date.now() + 198e5).getUTCHours() >= 3) {
        // First, so that a failure half way is not repeated all day.
        this.set("daily", todayIst());
        this.set("daily_result", JSON.stringify(await daily(this.env)));
        this.set("due", "1");
      }
      // On its own: what people asked to be deleted does not depend on anything else going well.
      if (this.get("swept") !== todayIst() && new Date(Date.now() + 198e5).getUTCHours() >= 3) {
        const { left } = await sweep(this.env);
        if (!left) this.set("swept", todayIst());
        else if (Number(this.get("sweeps") || 0) < 5) { this.set("sweeps", String(Number(this.get("sweeps") || 0) + 1)); next = Date.now() + 3600000; }
        else { this.set("swept", todayIst()); this.set("sweeps", "0"); }
      }
      if (this.get("due") === "1") {
        this.set("due", "0");
        await review(this.env);
        this.set("reviewed", new Date().toISOString());
        const admin = await this.env.DB.prepare("SELECT user_id FROM super_admin").first();
        if (admin) await this.env.USERS.get(this.env.USERS.idFromName(admin.user_id)).fetch(new Request("https://bike-api/internal/admin-news", { method: "POST", headers: { "X-Internal-User": admin.user_id } }));
      }
    } catch (e) {
      logEvent("hub_failed", { error: String(e?.message || e).slice(0, 160) });
      this.set("due", "1");
      next = Date.now() + 10 * 60000;
    }
    // Something may have been used while this was looking.
    await this.storage.setAlarm(next ?? (this.get("due") === "1" ? Date.now() + SOON_MS : nextNight()));
  }
}
