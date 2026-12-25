// What the pages of the Studio share: changes that need a fresh proof, words for states, and small pieces.
import { app, call, html, news, own, useEffect, useRef, useState } from "./core.js";
import { Button, Form, Input, say, sheet } from "./ui.js";
import { askGoogle } from "./google.js";

/** Where phones, Cashfree and shared links go, also when the Studio has an address of its own. */
export const SERVER = location.hostname.startsWith("studio.") ? "https://bike-api.oneclicksolution-online.workers.dev" : location.origin;

/** Whatever changes money, access or keys asks for Google once more, at most every five minutes. */
export async function proof() {
  if (app.proof && app.proof.until > Date.now() + 5000) return app.proof.token;
  const token = await sheet("Is it you?", (close) => html`<${Prove} close=${close} />`);
  return token || null;
}
function Prove({ close }) {
  const at = useRef(), [wrong, setWrong] = useState("");
  useEffect(() => {
    askGoogle(at.current, async (id_token) => {
      try {
        const r = await call("POST", "/api/auth/step-up/verify", { id_token });
        app.proof = { token: r.step_up_token, until: Date.now() + r.expires_in_sec * 1000 };
        close(r.step_up_token);
      } catch (e) { setWrong(e.message); }
    }).then((ok) => { if (ok === false) setWrong("Google could not be reached."); });
  }, []);
  return html`<p class="muted">Changes here concern everyone and can cost money. Choose your Google account once more; it holds for 5 minutes.</p><div class="gbtn prove" ref=${at} />${wrong && html`<p class="wrong" role="alert">${wrong}</p>`}<p class="muted tiny0">${`If Google says that this address is not allowed, add ${own(location.origin)} to the authorised JavaScript origins of the web client in Google Cloud Console.`}</p>`;
}
/** Sends a change with the proof. True when it worked; throws what the server says when [loud]. */
export async function change(method, path, body, { done = "Saved", loud = false } = {}) {
  const token = await proof();
  if (!token) { if (loud) throw new Error("Confirm that it is you first."); return null; }
  try {
    const r = await call(method, path.startsWith("/") ? path : `/api/admin/${path}`, body ?? {}, { headers: { "X-Step-Up-Token": token } });
    news();
    if (done) say(done);
    return r;
  } catch (e) {
    if (e.data?.needs_step_up || e.data?.needs_google) app.proof = null;
    if (loud) throw e;
    say(e.message, { bad: true });
    return null;
  }
}
/** Asks for one thing. [read] turns the text into what is sent, or throws what is wrong with it. */
export const askFor = (title, { label, help, start = "", unit, type = "text", act = "Save", text, read = (x) => x, send, danger }) => sheet(title, (close) => html`<${One} ...${{ label, help, start, unit, type, act, text, read, send, danger, close }} />`);
function One({ label, help, start, unit, type, act, text, read, send, danger, close }) {
  const [v, set] = useState(String(start ?? ""));
  return html`${text && html`<p class="muted gap">${text}</p>`}<${Form} act=${act} danger=${danger} send=${async () => { const x = read(v.trim()); if (send) await send(x); close(x); }}><${Input} label=${label} hint=${help} unit=${unit} type=${type} value=${v} set=${set} wide autofocus /><//>`;
}
export const whole = (v, { least = 0, most = 1e9, none = false } = {}) => { const n = Number(v.replace(/,/g, "")); if (none && (v === "" || n === 0)) return null; if (!Number.isInteger(n) || n < least || n > most) throw new Error("Enter a whole number."); return n; };
export const rupees = (v, { none = false } = {}) => { const n = Number(v.replace(/[,₹\s]/g, "")); if (none && (v === "" || n === 0)) return null; if (!Number.isFinite(n) || n < 0) throw new Error("Enter the amount."); return Math.round(n * 100); };
export const reason = (v) => { if (!v) throw new Error("Write down why."); return v; };

export const STATUS = { trial: "Trial", active: "Active", past_due: "Payment failed", cancelled: "Stopped, runs out", scheduled: "Starts later", pending: "Waiting for the bank", failed: "Not set up", ended: "Ended" };
export const PLAN = { basic: "Basic", plus: "Plus", premium: "Premium", none: "Without", trial: "Trial" };
export const TERM = { 1: "1 month", 3: "3 months", 6: "6 months", 12: "12 months" };
export const DID = { number_key: "Key for number checks made", number_set: "Number check changed", suspend: "Account paused", restore: "Account opened", records_deleted: "Records deleted", account_deleted: "Account deleted", brought_back: "Brought back", gift: "Plan given for free", extend: "Days added", trial_again: "Another trial allowed", plan_stopped: "Plan stopped", plan_stop_asked: "Asked to stop the plan", refund: "Money given back", refund_refused: "Giving money back was refused", plan_changed: "Plan changed", price_added: "Price entered", price_withdrawn: "Price withdrawn", service_price_added: "Provider price entered", rate_added: "Dollar rate entered", fixed_cost_added: "Regular cost added", fixed_cost_ended: "Regular cost ended", bill_added: "Bill added", bill_removed: "Bill removed", files_removed: "Unused files removed", settings_features: "What plans open was changed", settings_plans: "Sale of plans changed", settings_trial: "Free trial changed", settings_limits: "Limits for each person changed", settings_budgets: "Spending limits changed", settings_billing: "Billing settings changed" };
export const Mark = ({ tone = "", children }) => html`<span class=${`mark ${tone}`}>${children}</span>`;
export const Head = ({ title, text, children }) => html`<header class="head"><div><h1>${title}</h1>${text && html`<p class="muted">${text}</p>`}</div>${children && html`<div class="tools">${children}</div>`}</header>`;
export const Sums = ({ of }) => html`<section class="sums">${of.filter(Boolean).map(([name, v, tone, sub]) => html`<div key=${name}><b class=${tone || ""}>${v}</b><span>${name}</span>${sub && html`<small>${sub}</small>`}</div>`)}</section>`;
export const Facts = ({ of }) => html`<dl>${of.filter((x) => x && x[1] !== null && x[1] !== undefined && x[1] !== "" && x[1] !== false).map(([k, v]) => html`<div key=${k}><dt>${k}</dt><dd>${v}</dd></div>`)}</dl>`;
export const Edit = ({ title, text, value, onClick, disabled, tone }) => html`<button type="button" class="row" onClick=${onClick} disabled=${disabled}><span class="grow"><b>${title}</b>${text && html`<small class=${tone || ""}>${text}</small>`}</span><span class="end"><b>${value}</b></span><span class="pen">Change</span></button>`;
export const bytes = (n) => (n >= 1e9 ? `${(n / 1e9).toFixed(2)} GB` : n >= 1e6 ? `${(n / 1e6).toFixed(1)} MB` : n >= 1000 ? `${Math.round(n / 1000)} KB` : `${n || 0} B`);
export const usd = (micro) => `$${(micro / 1e6).toLocaleString("en-US", { minimumFractionDigits: 2, maximumFractionDigits: 6 })}`;
export const Pager = ({ page, more, set }) => (page || more ? html`<div class="pager"><${Button} icon="left" disabled=${!page} onClick=${() => set(page - 1)}>Before<//><span>${`Page ${page + 1}`}</span><${Button} disabled=${!more} onClick=${() => set(page + 1)}>Next<//></div>` : null);
