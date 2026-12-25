// The app's versions, whether everything works, what was done here, and the one who does it.
import { addDays, app, call, clock, count, date, html, Icon, lang, LANGUAGES, news, own, setLang, shortDate, today, tr, useApp, useGet, useState } from "./core.js";
import { Button, Chips, Loaded, Panel, say } from "./ui.js";
import { Bars } from "./charts.js";
import { bytes, DID, Facts, Head, Mark, SERVER, Sums } from "./s-common.js";
import { signOut } from "./studio.js";

export default function Versions() {
  const of = useGet("/api/admin/app"), link = `${SERVER}/get`;
  const copy = async () => { try { await navigator.clipboard.writeText(link); say("Copied"); } catch { say("Copying did not work.", { bad: true }); } };
  return html`<div class="page"><${Head} title="App and downloads"><${Button} icon="copy" onClick=${copy}>Copy the download link<//><//><${Loaded} of=${of}>${(d) => {
    const v = d.versions, last = v?.find((x) => !x.test), days = Array.from({ length: 30 }, (_, i) => addDays(today(), i - 29)), seen = Object.fromEntries(d.seen.map((x) => [x.day, x.n]));
    return html`${last ? html`<${Sums} of=${[["Newest version", last.version], ["Since", shortDate(last.at)], ["Its downloads", count(last.downloads)], ["All downloads", count(v.reduce((s, x) => s + x.downloads, 0))]]} />` : html`<${Panel}><p class="muted">The versions could not be read from GitHub right now. Try again in a few minutes.</p><//>`}
      <${Panel} title="Last seen"><p class="muted gap">How many people were last here on each of the past 30 days.</p><${Bars} rows=${days.map((x) => ({ at: x, v: [seen[x] || 0] }))} of=${["People"]} tones=${["s2"]} scale=${1} say=${count} /><//>
      ${v && html`<${Panel} title="Versions" class="tablep"><div class="scroll"><table class="list"><thead><tr><th>Version</th><th>Published</th><th>Size</th><th>Downloads</th><th /></tr></thead><tbody>${v.map((x) => html`<tr key=${x.version}><td><b>${x.version}</b> ${x === last ? html`<${Mark} tone="good">Newest<//>` : x.test ? html`<${Mark}>Test<//>` : ""}</td><td>${date(x.at)}</td><td>${x.bytes ? bytes(x.bytes) : "—"}</td><td>${count(x.downloads)}</td><td><a class="more" href=${x.page} target="_blank" rel="noopener noreferrer">GitHub</a></td></tr>`)}</tbody></table></div><//>`}`;
  }}<//></div>`;
}
const KEY = { anthropic: "Claude", google_routes: "Routes", google_places: "Places", google_geocoding: "Geocoding", cashfree: "Cashfree", cashfree_test: "Cashfree test", cloudflare_analytics: "Cloudflare usage", anthropic_admin: "Claude costs", resend: "Resend", whatsapp: "WhatsApp" };
export function Health() {
  const of = useGet("/api/admin/health");
  return html`<div class="page"><${Head} title="Health"><${Button} icon="undo" onClick=${news}>Look again<//><//><${Loaded} of=${of}>${(d) => {
    const line = (name, ok, text) => html`<div class="alert" key=${name}><span class=${`dot ${ok ? "ok" : "bad"}`}><${Icon} n=${ok ? "check" : "warn"} s=${18} /></span><span class="grow"><b>${name}</b><small>${text}</small></span></div>`, n = d.hub?.daily_result;
    return html`<div class="cols even"><div><${Panel} title="Server">${line("Accounts database", true, `Answers in ${d.d1_ms} ms`)}${line("Photo storage", d.r2_ms !== null, d.r2_ms === null ? "Not reachable" : `Answers in ${d.r2_ms} ms`)}${line("Email", d.email, d.email ? "Working" : "Not set up")}
        <${Facts} of=${[["Version", own(d.version)], ["Database version", d.schema], ["Budgets last looked at", d.hub?.last_review ? own(`${tr(date(d.hub.last_review))}, ${clock(d.hub.last_review)}`) : "Not yet"], ["Nightly check", d.hub?.last_daily ? date(d.hub.last_daily) : "Not yet"], n && ["Plans checked", n.checked], n && ["Reminders sent", n.reminded]]} /><//>
        <${Panel} title="Waiting"><${Facts} of=${[["AutoPay not confirmed by the bank yet", String(d.waiting.payments)], ["Money on its way back", String(d.waiting.refunds)]]} /><//></div>
      <div><${Panel} title="Keys" more=${html`<a class="more" href="/studio/keys">API keys</a>`}>${d.keys.map((k) => html`<div class="alert" key=${k.id}><span class=${`dot ${k.set && k.enabled && !k.error ? "ok" : k.error ? "bad" : ""}`}><${Icon} n=${k.set && k.enabled && !k.error ? "check" : k.error ? "warn" : "key"} s=${18} /></span><span class="grow"><b>${KEY[k.id] || own(k.id)}</b><small>${k.error || (!k.set ? "Not added" : !k.enabled ? "Switched off" : "Working")}</small></span></div>`)}<//></div></div>`;
  }}<//></div>`;
}
export function Record() {
  const [before, setBefore] = useState(null), [old, setOld] = useState([]), of = useGet(`/api/admin/audit${before ? `?before=${encodeURIComponent(before)}` : ""}`);
  return html`<div class="page narrow"><${Head} title="What was done here" text="Every change to plans, prices, people and bills is written down here and cannot be removed." /><${Loaded} of=${of}>${(d) => { const all = [...old, ...d.entries]; return html`<${Panel}>${all.map((e) => html`<details class="did" key=${e.id}><summary><span class="dot"><${Icon} n="history" s=${18} /></span><span class="grow"><b>${DID[e.action] || own(e.action)}</b><small>${[own(`${tr(date(e.at))}, ${clock(e.at)}`), e.reason && own(e.reason)].filter(Boolean).join(" · ")}</small></span><${Icon} n="down" s=${16} /></summary>${[["Before", e.before_json], ["After", e.after_json]].filter(([, x]) => x).map(([k, x]) => html`<p class="sub" key=${k}>${k}</p><pre>${own(JSON.stringify(JSON.parse(x), null, 2))}</pre>`)}${/^usr_/.test(e.target || "") && html`<a class="more" href=${`/studio/people/${e.target}`}>Open this person</a>`}</details>`)}${!all.length && html`<p class="muted">Nothing yet</p>`}<//>
    ${d.entries.length === 60 && html`<${Button} onClick=${() => { setOld(all); setBefore(d.entries.at(-1).at); }}>Earlier<//>`}`; }}<//></div>`;
}
export function You() {
  const a = useApp(), of = useGet("/api/auth/devices"), h = useGet("/api/admin/health").data;
  const end = async (id) => { try { await call("POST", "/api/auth/devices/sign-out", { id }); news(); say("Signed out"); } catch (e) { say(e.message, { bad: true }); } };
  return html`<div class="page narrow"><${Head} title="You and this browser"><${Button} icon="logout" onClick=${signOut}>Sign out<//><//>
    <${Panel} title=${own([a.user.first_name, a.user.surname].filter(Boolean).join(" ") || a.user.email)}><p class="muted">${own(a.user.email)}</p>${h?.admin_since && html`<p class="gap1">${`You are the Super Admin since ${date(h.admin_since)}. It is tied to your Google account for good; nobody else can become it.`}</p>`}<//>
    <${Panel} title="Language"><${Chips} of=${LANGUAGES.map(([c, n]) => [c, own(n)])} at=${lang} pick=${async (c) => { await setLang(c); app.set({}); }} /><//>
    <${Panel} title="Look"><${Chips} of=${[["auto", "As the computer"], ["light", "Light"], ["dark", "Dark"]]} at=${a.theme} pick=${(theme) => app.set({ theme })} /><//>
    <${Panel} title="Signed-in phones and browsers"><${Loaded} of=${of}>${({ devices }) => devices.map((x) => html`<div class="alert" key=${x.id}><span class="dot"><${Icon} n=${/ on /.test(x.device) ? "globe" : "phone"} s=${18} /></span><span class="grow"><b>${own(x.device)}</b><small>${x.current || x.here ? "This one" : x.seen_at || x.last_seen_at ? `Last here ${date(x.seen_at || x.last_seen_at)}` : ""}</small></span>${!(x.current || x.here) && html`<${Button} onClick=${() => end(x.id)}>Sign out<//>`}</div>`)}<//><//></div>`;
}
