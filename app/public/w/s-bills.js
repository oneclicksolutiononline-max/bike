// The dollar rate, bills, regular costs, and the list prices everything is estimated with.
import { addMonths, call, count, date, html, Icon, lastDay, news, own, rs, today, tr, useGet, useState } from "./core.js";
import { Area, ask, Button, Empty, Form, Input, Loaded, Panel, say, Select, sheet, Tabs } from "./ui.js";
import { change, Head, usd } from "./s-common.js";

const money = (minor, cur) => (cur === "USD" ? `$${(minor / 100).toFixed(2)}` : rs(minor));
const KIND = { invoice: "Invoice", credit: "Credit", refund: "Refund", correction: "Correction" }, CUR = [["INR", "₹ Rupees"], ["USD", "$ Dollars"]];
export default function Bills() {
  const of = useGet("/api/admin/costs");
  return html`<div class="page"><${Head} title="Costs and bills" /><${Loaded} of=${of}>${(d) => {
    const rate = d.rates[0], fixed = d.fixed.filter((f) => !f.ends_on || f.ends_on >= today());
    return html`<div class="cols"><div>
      <${Panel} title="Bills" more=${html`<div class="tools"><${Button} onClick=${() => paste(d)}>Paste several<//><${Button} kind="main" icon="plus" onClick=${() => bill(d)}>Add a bill<//></div>`}><p class="muted gap">A bill takes the place of the estimate for its days. Enter the invoice, or paste several lines.</p>
        ${d.bills.length ? d.bills.map((b) => html`<div class="alert" key=${b.id}><span class="dot"><${Icon} n="receipt" s=${18} /></span><span class="grow"><b>${own(`${tr(d.services[b.service])}, ${tr(KIND[b.kind])}`)}</b><small>${[own(`${tr(date(b.period_from))} – ${tr(date(b.period_to))}`), b.reference && own(b.reference), b.source === "report" && tr("From the provider itself"), b.status === "pending" && tr("Not final"), b.share_bps < 10000 && `My Bike: ${b.share_bps / 100}%`].filter(Boolean).join(" · ")}</small></span>
          <span class="end"><b>${money((b.kind === "credit" || b.kind === "refund" ? -1 : 1) * (b.amount_minor + b.tax_minor), b.currency)}</b>${b.tax_minor > 0 && html`<small>${`${money(b.tax_minor, b.currency)} tax`}</small>`}</span><${Button} class="ibtn" icon="trash" aria-label="Remove" onClick=${async () => (await ask("Remove this bill?", "Its days are estimated again. The removal is written down under What was done here.", "Remove", { danger: true })) && change("DELETE", `bills/${b.id}`, {}, { done: "Removed." })} /></div>`) : html`<${Empty} icon="receipt" title="No bills yet" text="Until a bill is entered, everything is an estimate from what was used." />`}<//>
      <${Prices} d=${d} /></div>
    <aside><${Panel} title="Dollar rate">${rate ? html`<p class="huge">${`₹${(rate.inr_e4 / 10000).toFixed(2)}`}</p><p class="muted">${`For 1 dollar, since ${date(rate.effective_from)}`}</p>` : html`<p class="soon">Not entered yet</p><p class="muted">Most providers bill in dollars. Without a rate their costs cannot be added up in rupees.</p>`}<div class="acts start"><${Button} kind=${rate ? "" : "main"} icon="edit" onClick=${() => rateForm(rate)}>${rate ? "New rate" : "Enter the rate"}<//></div>
        ${d.rates.slice(1, 5).map((r) => html`<div class="alert" key=${r.effective_from}><span class="grow"><small>${date(r.effective_from)}</small></span><span class="end">${`₹${(r.inr_e4 / 10000).toFixed(2)}`}</span></div>`)}<//>
      <${Panel} title="Every month or year" more=${html`<${Button} icon="plus" onClick=${() => fixedForm(d)}>Add<//>`}>${fixed.length ? fixed.map((f) => html`<div class="alert" key=${f.id}><span class="grow"><b>${own(f.name)}</b><small>${own(`${tr(d.services[f.service])}, ${tr(f.every === "year" ? "Every year" : "Every month")}`)}</small></span><span class="end"><b>${money(f.amount_minor, f.currency)}</b></span>${f.ends_on ? html`<small>${`Until ${date(f.ends_on)}`}</small>` : html`<${Button} onClick=${async () => (await ask("End this cost?", "It stays in the months it was paid for.", "End today")) && change("DELETE", `fixed/${f.id}`)}>End<//>`}</div>`) : html`<p class="muted">For example the Workers plan or the domain.</p>`}<//>
      <${Panel} title="Numbers from the providers"><p class="muted gap">Asked once every night. It needs a key for each, in API keys.</p>${[["cloudflare", "Cloudflare usage"], ["claude", "Claude costs"]].map(([k, n]) => html`<${Provider} key=${k} k=${k} n=${n} s=${d.sync.find((x) => x.provider === k)} />`)}<//></aside></div>`;
  }}<//></div>`;
}
function Provider({ k, n, s }) {
  const [busy, setBusy] = useState(false);
  const go = async () => { setBusy(true); try { await call("POST", `/api/admin/sync/${k}`, {}); news(); say("Up to date."); } catch (e) { say(e.message, { bad: true }); } setBusy(false); };
  return html`<div class="alert"><span class="grow"><b>${n}</b><small class=${s?.error ? "low" : ""}>${s?.error ? s.error : s?.complete_until ? `Complete until ${date(s.complete_until)}` : "Not asked yet"}</small></span><${Button} busy=${busy} onClick=${go}>Ask now<//></div>`;
}
const rateForm = (r) => sheet("Dollar rate", (close) => html`<${Rate} r=${r} close=${close} />`);
function Rate({ r, close }) {
  const [v, set] = useState(r ? (r.inr_e4 / 10000).toFixed(2) : ""), [day, setDay] = useState(r ? today() : `${today().slice(0, 7)}-01`), [src, setSrc] = useState("");
  return html`<${Form} send=${async () => { const n = Math.round(Number(v) * 10000); if (!(n > 0)) throw new Error("Enter the rate."); await change("POST", "rates", { currency: "USD", effective_from: day, inr_e4: n, source: src }, { loud: true }); close(); }}><${Input} label="Rupees for 1 dollar" unit="₹" inputmode="decimal" value=${v} set=${set} /><${Input} label="Counts from" type="date" value=${day} set=${setDay} /><${Input} label="Where it is written" wide value=${src} set=${setSrc} /><//>`;
}
const cents = (v) => { const n = Number(String(v).replace(/[,₹$\s]/g, "")); if (!Number.isFinite(n)) throw new Error("Enter the amount."); return Math.round(n * 100); };
const bill = (d) => sheet("Add a bill", (close) => html`<${Bill} d=${d} close=${close} />`);
function Bill({ d, close }) {
  const last = addMonths(today().slice(0, 7), -1), [v, set] = useState({ service: "cloudflare", kind: "invoice", amount: "", tax: "", currency: "USD", from: `${last}-01`, to: lastDay(last), share: "100", ref: "", note: "" }), put = (k) => (x) => set((o) => ({ ...o, [k]: x }));
  const send = async () => { await change("POST", "bills", { service: v.service, kind: v.kind, amount_minor: cents(v.amount || "x"), tax_minor: v.tax ? cents(v.tax) : 0, currency: v.currency, period_from: v.from, period_to: v.to, share_bps: Math.round(Number(v.share || 100) * 100), reference: v.ref, note: v.note }, { loud: true }); close(); };
  return html`<${Form} send=${send}><${Select} label="From" value=${v.service} set=${put("service")} of=${Object.entries(d.services)} /><${Select} label="What it is" value=${v.kind} set=${put("kind")} of=${Object.entries(KIND)} /><${Input} label="Amount without tax" inputmode="decimal" value=${v.amount} set=${put("amount")} /><${Select} label="Currency" value=${v.currency} set=${put("currency")} of=${CUR} /><${Input} label="Tax" inputmode="decimal" value=${v.tax} set=${put("tax")} /><${Input} label="Bill number" value=${v.ref} set=${put("ref")} />
    <${Input} label="First day" type="date" value=${v.from} set=${put("from")} /><${Input} label="Last day" type="date" value=${v.to} set=${put("to")} /><${Input} label="My Bike's part of it, in %" inputmode="decimal" value=${v.share} set=${put("share")} hint="Less than 100 when other projects are on the same bill" /><${Input} label="Note" value=${v.note} set=${put("note")} /><//>`;
}
const paste = () => sheet("Paste several bills", (close) => html`<${Paste} close=${close} />`, { wide: true });
function Paste({ close }) {
  const [v, set] = useState("");
  const send = async () => {
    const rows = v.trim().split("\n").map((l) => l.split(/[,\t]/).map((x) => x.trim())).filter((r) => r.length > 1 && r[0] !== "service").map((r) => { if (r.length < 7) throw new Error("A line cannot be read."); return { service: r[0], kind: r[1], amount_minor: cents(r[2]), tax_minor: r[3] ? cents(r[3]) : 0, currency: r[4], period_from: r[5], period_to: r[6], reference: r[7] || "", share_bps: r[8] ? Math.round(Number(r[8]) * 100) : 10000 }; });
    if (!rows.length) throw new Error("There is nothing to save.");
    await change("POST", "bills", { rows }, { loud: true });
    close();
  };
  return html`<p class="muted gap">One bill on each line, in this order:</p><pre>${own("service, kind, amount, tax, currency, first day, last day, number, %\ncloudflare,invoice,5.00,0.90,USD,2026-12-01,2026-12-31,INV-1,100")}</pre><${Form} send=${send}><${Area} label="Lines" rows="8" value=${v} set=${set} /><//>`;
}
const fixedForm = (d) => sheet("Add a regular cost", (close) => html`<${Fixed} d=${d} close=${close} />`);
function Fixed({ d, close }) {
  const [v, set] = useState({ service: "cloudflare", name: "", amount: "", currency: "USD", every: "month", from: `${today().slice(0, 7)}-01`, share: "100" }), put = (k) => (x) => set((o) => ({ ...o, [k]: x }));
  return html`<${Form} send=${async () => { await change("POST", "fixed", { service: v.service, name: v.name, amount_minor: cents(v.amount || "x"), currency: v.currency, every: v.every, starts_on: v.from, share_bps: Math.round(Number(v.share || 100) * 100) }, { loud: true }); close(); }}><${Input} label="Name" value=${v.name} set=${put("name")} placeholder="Workers plan" /><${Select} label="Service" value=${v.service} set=${put("service")} of=${Object.entries(d.services)} /><${Input} label="Amount" inputmode="decimal" value=${v.amount} set=${put("amount")} /><${Select} label="Currency" value=${v.currency} set=${put("currency")} of=${CUR} /><${Select} label="How often" value=${v.every} set=${put("every")} of=${[["month", "Every month"], ["year", "Every year"]]} /><${Input} label="Counts from" type="date" value=${v.from} set=${put("from")} /><${Input} label="My Bike's part of it, in %" inputmode="decimal" value=${v.share} set=${put("share")} /><//>`;
}

// ---------- List prices ----------
const big = (d, m) => ["tokens"].includes(d.metrics[m.split(":")[0]]?.unit) || d.metrics[m.split(":")[0]]?.service === "cloudflare";
function Prices({ d }) {
  const [at, setAt] = useState("google"), region = d.settings.billing.region, now = {};
  for (const p of [...d.prices].reverse()) if (p.effective_from <= today() && (!p.region || p.region === region)) now[p.metric] = p;
  const list = Object.values(now).filter((p) => d.metrics[p.metric.split(":")[0]]?.service === at);
  return html`<${Panel} title="List prices"><p class="muted gap">Read from the providers' own pages. A new price counts from its day on; the days before keep the old one.</p><div class="filter"><${Tabs} label="Service" at=${at} pick=${setAt} of=${[["google", "Google"], ["claude", "Claude"], ["cloudflare", "Cloudflare"], ["email", "Email"]]} />${at === "google" && html`<${Tabs} label="Google price list" at=${region} pick=${(r) => change("PUT", "settings/billing", { region: r })} of=${[["IN", "India"], ["GLOBAL", "Everywhere else"]]} />`}</div>
    <div class="scroll"><table class="list inner"><thead><tr><th>What</th><th>Price</th><th>Free each month</th><th>Since</th><th /></tr></thead><tbody>${list.map((p) => { const each = JSON.parse(p.tiers_json)[0][1], m = d.metrics[p.metric.split(":")[0]], model = p.metric.split(":")[1]; return html`<tr key=${p.id}><td>${model ? own(`${tr(m.name)}, ${model}`) : m.name}${/^https:/.test(p.source || "") && html` <a class="src" href=${p.source} target="_blank" rel="noopener noreferrer" aria-label="Where it is written"><${Icon} n="link" s=${13} /></a>`}</td><td>${big(d, p.metric) ? `${usd(each)} for 10,00,000` : `${usd(each / 1000)} for 1,000`}</td><td>${p.free_units ? count(p.free_units) : "—"}</td><td>${date(p.effective_from)}</td><td><${Button} onClick=${() => priceForm(d, p)}>New price<//></td></tr>`; })}</tbody></table></div><//>`;
}
const priceForm = (d, p) => sheet("New price", (close) => html`<${Price} d=${d} p=${p} close=${close} />`);
function Price({ d, p, close }) {
  const million = big(d, p.metric), k = million ? 1e6 : 1e3, old = JSON.parse(p.tiers_json), [v, set] = useState(String(old[0][1] / (million ? 1e6 : 1e9))), [free, setFree] = useState(String(p.free_units)), [day, setDay] = useState(today()), [src, setSrc] = useState(p.source || "");
  // Later steps move with the first, in the same proportion.
  const send = async () => { const each = Math.round(Number(v) * (million ? 1e6 : 1e9)); if (!(each >= 0) || v === "") throw new Error("Check the price."); const f = old[0][1] ? each / old[0][1] : 1; await change("POST", "service-prices", { metric: p.metric, region: p.region, free_units: Number(free) || 0, tiers: old.map(([to, e], i) => [to, i ? Math.round(e * f) : each]), effective_from: day, source: src }, { loud: true }); close(); };
  return html`<${Form} send=${send}><${Input} label=${`New price in dollars for ${count(k)}`} unit="$" inputmode="decimal" value=${v} set=${set} hint=${old.length > 1 ? `Cheaper in ${old.length - 1} steps for more; they change in the same proportion` : ""} /><${Input} label="Free units each month" inputmode="numeric" value=${free} set=${(x) => setFree(x.replace(/\D/g, ""))} /><${Input} label="Counts from" type="date" value=${day} set=${setDay} /><${Input} label="Where it is written" value=${src} set=${setSrc} /><//>`;
}
