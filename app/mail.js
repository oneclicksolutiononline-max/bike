// Every e-mail My Bike sends goes through here. With a Resend key (My Bike Studio, API keys) it goes
// by Resend, from the moment the key is saved; without one, or when Resend cannot, by Cloudflare,
// which on its free plan only reaches addresses that were confirmed there.
import { getIntegrationSecret, logEvent, safeJsonParse, todayIst, withKeys } from "./user_api.js";

export const MAIL_FROM = { email: "login@mail.oneclicksolution.online", name: "My Bike" };
const API = "https://api.resend.com", domainOf = (address) => address.split("@")[1];
const failed = (message, code, status) => Object.assign(new Error(message), { code, status });

async function resend(token, method, path, body, once) {
  const headers = { Authorization: `Bearer ${token}`, "User-Agent": "my-bike/1", "Content-Type": "application/json", ...(once ? { "Idempotency-Key": once } : {}) };
  for (let tries = 0; ; tries++) {
    const r = await fetch(API + path, { method, headers, signal: AbortSignal.timeout(8000), ...(body ? { body: JSON.stringify(body) } : {}) });
    const d = await r.json().catch(() => ({}));
    if (r.ok) return d;
    // A few a second are allowed; a family of three is written to at once.
    if (r.status === 429 && d.name === "rate_limit_exceeded" && tries < 3) {
      await new Promise((go) => setTimeout(go, 600 * (tries + 1)));
      continue;
    }
    throw failed(String(d.message || `HTTP ${r.status}`).slice(0, 200), String(d.name || "unknown"), r.status);
  }
}

/** Which addresses to write from, the best first: the one that was entered, or one of a domain that Resend has confirmed. */
async function sendersOf({ token, from }) {
  let domains = null;
  try {
    domains = (await resend(token, "GET", "/domains")).data ?? [];
  } catch (e) {
    // A key that may only send cannot look; then sending itself shows whether it is right.
    if (e.code !== "restricted_api_key") throw e;
  }
  if (!domains) return from ? [from] : [MAIL_FROM.email, `mybike@${domainOf(MAIL_FROM.email).replace(/^[^.]+\./, "")}`];
  const good = domains.filter((d) => d.status === "verified" && d.capabilities?.sending !== "disabled").map((d) => d.name);
  if (from ? good.includes(domainOf(from)) : good.includes(domainOf(MAIL_FROM.email))) return [from || MAIL_FROM.email];
  if (!from && good.length) return [`mybike@${good[0]}`];
  throw failed(`${from ? domainOf(from) : "Your domain"} is not verified in Resend yet. Verify it there under Domains; e-mails go through Resend from then on.`, "domain_not_ready", 403);
}

/** Looked up once an hour in each running copy; only a sender that worked is kept. */
const senders = new Map();
async function byResend(key, mail, once) {
  const c = safeJsonParse(key, {}), have = senders.get(key), from = have && have.till > Date.now() ? [have.from] : await sendersOf(c);
  for (const [i, address] of from.entries()) {
    try {
      // The same mail from another address is another request to Resend.
      await resend(c.token, "POST", "/emails", { from: `${MAIL_FROM.name} <${address}>`, to: [mail.to], subject: mail.subject, text: mail.text, ...(mail.html ? { html: mail.html } : {}) }, once && `${once}-${i}`);
      senders.set(key, { from: address, till: Date.now() + 3600e3 });
      return;
    } catch (e) {
      senders.delete(key);
      // Only a sender that is not allowed is a reason to try the next one.
      if (i === from.length - 1 || ![400, 403].includes(e.status)) throw e;
    }
  }
}

/** Tries a key: {ok, status, error}. A wrong key is "invalid"; a domain that is not ready yet is "error". */
export async function checkResend(key) {
  try {
    senders.delete(key);
    // Resend's own address for tests; nobody gets this mail.
    await byResend(key, { to: "delivered@resend.dev", subject: "My Bike", text: "Test" });
    return { ok: true, status: "connected", error: null };
  } catch (e) {
    logEvent("resend_check_failed", { code: e.code || e.name || "unknown", status: e.status ?? null, message: String(e.message).slice(0, 160) });
    const wrong = e.status === 401 || e.code === "invalid_api_key" || /api key is invalid/i.test(e.message);
    return wrong ? { ok: false, status: "invalid", error: "Resend did not accept this key." } : { ok: false, status: "error", error: e.code === "domain_not_ready" ? e.message : `Resend: ${e.message}` };
  }
}

/** Sends {to, subject, text, html}; throws with a code when it could not be sent. */
export async function sendMail(env, mail) {
  const { key } = await getIntegrationSecret(env.ownerKeys ? env : withKeys(env), "resend").catch(() => ({ key: null }));
  let problem = null, by = "resend.email";
  if (key) {
    try {
      await byResend(key, mail, crypto.randomUUID());
    } catch (e) {
      logEvent("resend_failed", { code: e.code || e.name || "unknown", status: e.status ?? null });
      problem = e;
    }
  }
  if (!key || problem) {
    if (!env.EMAIL) throw problem ?? failed("E-mail is not set up on the server.", "not_set_up", 503);
    by = "cf.email";
    try {
      await env.EMAIL.send({ from: MAIL_FROM, ...mail });
    } catch (e) {
      throw problem ?? e;
    }
  }
  await env.DB.prepare("INSERT INTO usage_total (day, metric, units) VALUES (?, ?, 1) ON CONFLICT (day, metric) DO UPDATE SET units = units + 1").bind(todayIst(), by).run().catch(() => {});
}
