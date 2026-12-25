// The keys My Bike works with. They go in, are kept encrypted, and never come out again.
import { call, clock, date, html, Icon, news, own, useGet, useState } from "./core.js";
import { ask, Button, Form, Input, Loaded, Panel, say, Select, sheet, Switch } from "./ui.js";
import { Numbers } from "./s-number.js";
import { askFor, change, Edit, Head, Mark, SERVER, whole } from "./s-common.js";
const HOOK = `${SERVER}/api/pay/cashfree`;
const WHAT = {
  anthropic: ["Claude", "Reads bills and documents, answers as Sufi", "Create a key at platform.claude.com. Claude bills you for each photo it reads."],
  google: ["Google Maps", "Finds places and compares two-wheeler routes", "Create a key at console.cloud.google.com and switch on Routes, Places and Geocoding for it. One key is enough."],
  cashfree: ["Cashfree", "Takes payments for plans by UPI AutoPay", "In the Cashfree dashboard: Payment Gateway, Developers, API Keys. There, also enter this address for webhooks:"],
  cashfree_test: ["Cashfree test", "To try everything out. Only you see it, and no money moves.", "In the Cashfree dashboard, switch to Test, then: Payment Gateway, Developers, API Keys. There, also enter this address for webhooks:"],
  cloudflare_analytics: ["Cloudflare usage", "Measures requests, rows and storage of My Bike", "Make an API token at dash.cloudflare.com with only \"Account Analytics: Read\". The account ID is on the same page."],
  resend: ["Resend", "Sends the e-mails: help after an accident, codes, reminders", "At resend.com: add your domain under Domains and verify it, then make a key under API Keys. Paste it here; it works at once."],
  whatsapp: ["WhatsApp", "Checks mobile numbers", "At developers.facebook.com, open your app: App settings, Basic. There are the App ID and the App secret."],
  anthropic_admin: ["Claude costs", "Reads what Claude really charged", "Make an Admin key at platform.claude.com. If other projects use the same account, give My Bike its own workspace and enter its ID."],
};
const PARTS = { client_id: "Client ID", client_secret: "Secret key", account_id: "Account ID", token: "Key", app_id: "App ID", workspace_id: "Workspace ID, if there is one", from: "Sender address, if you want your own" };
export default function Keys() {
  const of = useGet("/api/integrations?all=1"), ai = useGet("/api/ai/status").data;
  return html`<div class="page"><${Head} title="API keys" text="They are kept encrypted. Nobody can read them again, not even here." /><${Loaded} of=${of}>${({ integrations: all }) => {
    const get = (id) => all.find((x) => x.id === id), g = all.filter((x) => x.id.startsWith("google_")), claude = get("anthropic");
    return html`<div class="cols even"><div><${One} id="anthropic" of=${[claude]} /><${One} id="google" of=${g} /><${One} id="resend" of=${[get("resend")]} /><${One} id="whatsapp" of=${[get("whatsapp")]} /></div><div><${One} id="cashfree" of=${[get("cashfree")]} /><${One} id="cashfree_test" of=${[get("cashfree_test")]} /><${One} id="cloudflare_analytics" of=${[get("cloudflare_analytics")]} /><${One} id="anthropic_admin" of=${[get("anthropic_admin")]} /></div></div>
      <${Panel} title="Sufi: model and limit"><div class="fields"><${Select} label="Model" value=${claude.model_id} set=${(model_id) => change("PUT", "/api/ai/settings", { model_id })} of=${claude.available_models.map((m) => [m.id, own(m.label)])} /></div><${Edit} title="Requests each month" text=${`${ai?.used_this_month ?? 0} used this month`} value=${ai?.monthly_limit ?? claude.monthly_limit} onClick=${() => askFor("Requests each month", { label: "How many", start: ai?.monthly_limit ?? claude.monthly_limit, read: (v) => whole(v, { least: 10, most: 10000 }), send: (monthly_limit) => change("PUT", "/api/ai/settings", { monthly_limit }, { loud: true }) })} /><//>`;
  }}<//><${Numbers} /></div>`;
}
const STATE = { connected: ["good", "Working"], pending_update: ["good", "Working"], disabled: ["", "Switched off"], not_configured: ["", "Not added"] };
function One({ id, of }) {
  const [name, what] = WHAT[id], set = of.some((x) => x.configured), worst = of.find((x) => x.configured && !STATE[x.status]) || of.find((x) => x.configured) || of[0], [tone, state] = set ? STATE[worst.status] || ["bad", "Not working"] : ["", "Not added"], [busy, setBusy] = useState(false);
  const test = async () => { setBusy(true); try { for (const x of of.filter((y) => y.configured)) await call("POST", `/api/integrations/${x.id}/test`, {}); say("Working"); } catch (e) { say(e.message, { bad: true }); } news(); setBusy(false); };
  const remove = async () => { if (await ask("Remove this key?", "What it does in My Bike will stop working.", "Remove", { danger: true })) for (const x of of.filter((y) => y.configured)) if (!(await change("DELETE", `/api/integrations/${x.id}`, {}, { done: "Removed." }))) break; };
  const toggle = async (enabled) => { for (const x of of) if (!(await change("POST", `/api/integrations/${x.id}/toggle`, { enabled }))) break; };
  return html`<${Panel} title=${name} more=${html`<${Mark} tone=${tone}>${state}<//>`}><p class="muted">${what}</p>${of.length > 1 && set && of.map((x) => html`<p class="svcs" key=${x.id}><${Icon} n=${x.configured ? "check" : "x"} s=${16} />${own(x.label)}</p>`)}
    ${set && html`<p class="code gap">${own(worst.masked_key || "")}</p>`}${worst.last_error && html`<p class="low">${worst.last_error}</p>`}${worst.last_tested_at && html`<p class="muted tiny0">${`Tested ${date(worst.last_tested_at)}, ${clock(worst.last_tested_at)}`}</p>`}
    ${set && html`<${Switch} label="Switched on" on=${worst.enabled} set=${toggle} />`}
    <div class="acts start"><${Button} kind=${set ? "" : "main"} icon="key" onClick=${() => sheet(name, (close) => html`<${Enter} id=${id} close=${close} parts=${of[0].parts} />`)}>${set ? "Replace key" : "Add key"}<//>${set && html`<${Button} busy=${busy} onClick=${test}>Test now<//><${Button} icon="trash" onClick=${remove}>Remove key<//>`}</div><//>`;
}
function Enter({ id, parts, close }) {
  const [v, set] = useState({}), put = (k) => (x) => set((o) => ({ ...o, [k]: x.trim() })), ask1 = (parts || ["api_key"]).filter((k) => k !== "mode"), cash = id.startsWith("cashfree");
  const send = async () => { const r = await change("PUT", `/api/integrations/${id}`, { ...v, ...(cash ? { mode: id === "cashfree" ? "live" : "sandbox" } : {}) }, { loud: true, done: null }); say(r?.problem || "Key saved. It is working now.", { bad: !!r?.problem }); close(); };
  return html`<p class="muted gap">${WHAT[id][2]}</p>${cash && html`<pre>${own(HOOK)}</pre><p class=${id === "cashfree" ? "soon gap" : "muted gap"}>${id === "cashfree" ? "Live keys take real money from customers." : "Test keys never take money."}</p>`}<${Form} act="Test and save" send=${send}>${ask1.map((k) => html`<${Input} key=${k} wide label=${PARTS[k] || "Key"} type=${/secret|token|key/.test(k) ? "password" : "text"} autocomplete="off" spellcheck="false" value=${v[k]} set=${put(k)} />`)}<//>`;
}
