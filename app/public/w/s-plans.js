// Selling: when plans are on sale, what they cost, and what each of them opens.
import { date, html, Icon, own, rs, shortDate, today, tr, useGet, useState } from "./core.js";
import { Area, ask, Button, Form, Input, Loaded, Panel, Select, sheet, Switch } from "./ui.js";
import { askFor, change, Head, Mark, PLAN, rupees, TERM, whole } from "./s-common.js";

const IDS = ["basic", "plus", "premium"];
export default function Plans() {
  const of = useGet("/api/admin/plans");
  return html`<div class="page"><${Head} title="Plans and prices" /><${Loaded} of=${of}>${(d) => {
    const s = d.settings.plans, t = d.settings.trial, priced = d.plans.reduce((n, p) => n + new Set(p.prices.map((x) => x.months)).size, 0);
    const force = async (on) => { if (on && !(await ask("Let plans decide?", "From now on people without a plan have only what the table gives them. Their records stay readable. You can switch it off again at any time.", "Switch on"))) return; change("PUT", "settings/plans", { enforced: on }); };
    return html`<div class="cols"><div><${Panel} title="Prices"><p class="muted gap">A new price is for new customers. Whoever pays already keeps the price they agreed to.</p><div class="scroll"><table class="grid"><thead><tr><th />${IDS.map((id) => { const p = d.plans.find((x) => x.id === id); return html`<th key=${id}><b>${own(p.name)}</b><small>${d.counts[id] === 1 ? "One person" : `${d.counts[id] || 0} people`}</small></th>`; })}</tr></thead>
          <tbody>${d.terms.map((m) => html`<tr key=${m}><th>${TERM[m]}</th>${IDS.map((id) => { const p = d.plans.find((x) => x.id === id).prices.find((x) => x.months === m); return html`<td key=${id}><button type="button" class=${`cell ${p ? "" : "none"}`} onClick=${() => price(id, m, d)}>${p ? html`<b>${rs(p.amount_paise)}</b>${p.offer_until ? html`<small>${p.offer_until ? `Offer until ${shortDate(p.offer_until)}` : "Offer"}</small>` : m > 1 ? html`<small>${`${rs(Math.round(p.amount_paise / m))} a month`}</small>` : ""}` : html`<span>Enter</span>`}</button></td>`; })}</tr>`)}</tbody></table></div><//>
        <div class="three">${IDS.map((id) => { const p = d.plans.find((x) => x.id === id); return html`<${Panel} key=${id} title=${own(p.name)} more=${html`<${Mark} tone=${p.available ? "good" : ""}>${p.available ? "Published" : "Not published"}<//>`}><p class="muted">${own(p.description || "")}</p><ul class="ticks">${p.benefits.map((b) => html`<li key=${b}><${Icon} n="check" s=${16} />${own(b)}</li>`)}</ul><div class="acts start"><${Button} icon="edit" onClick=${() => edit(p)}>Edit<//><${Button} disabled=${!p.available && !p.prices.length} onClick=${() => change("PUT", `plans/${id}`, { available: !p.available })}>${p.available ? "Take it back" : "Publish"}<//></div><//>`; })}</div></div>
      <aside><${Panel} title="Sale"><p class=${`muted gap ${d.gateway ? "" : "soon"}`}>${{ live: "Live keys: payments are real.", sandbox: "Test keys: only you see the plans, and no money is taken." }[d.gateway] || "First add your Cashfree keys in API keys."}</p><dl><div><dt>Prices entered</dt><dd>${`${priced} / 12`}</dd></div></dl>
          <${Switch} label="Sell plans to everyone" text="Works with live keys only" on=${s.open} set=${(on) => change("PUT", "settings/plans", { open: on })} /><${Switch} label="Plans decide what is open" text=${s.enforced ? "On: the table counts" : "Off: everyone has everything, as until now"} on=${s.enforced} set=${force} />
          <button type="button" class="row" onClick=${() => askFor("Days of grace", { label: "Days", start: s.grace_days, text: "How long everything stays open after a payment failed.", read: (v) => whole(v, { most: 30 }), send: (n) => change("PUT", "settings/plans", { grace_days: n }, { loud: true }) })}><span class="grow"><b>Days of grace</b><small>After a failed payment</small></span><span class="end"><b>${s.grace_days}</b></span><span class="pen">Change</span></button><//>
        <${Panel} title="Free trial"><p class="muted gap">A trial begins only after the bank confirms UPI AutoPay. Everyone can have one, once. The first payment comes when it ends.</p><${Switch} label="Offer a free trial" on=${t.on} set=${(on) => change("PUT", "settings/trial", { on })} />
          <button type="button" class="row" onClick=${() => askFor("How long", { label: "Days", start: t.days, read: (v) => whole(v, { least: 1, most: 90 }), send: (days) => change("PUT", "settings/trial", { days }, { loud: true }) })}><span class="grow"><b>How long</b></span><span class="end"><b>${`${t.days} days`}</b></span><span class="pen">Change</span></button>
          <p class="sub">With these plans</p>${IDS.map((id) => html`<${Switch} key=${id} label=${PLAN[id]} on=${t.plans.includes(id)} set=${(on) => change("PUT", "settings/trial", { plans: on ? [...t.plans, id] : t.plans.filter((x) => x !== id) })} />`)}<//></aside></div>`;
  }}<//></div>`;
}
const edit = (p) => sheet("Edit plan", (close) => html`<${Edit1} p=${p} close=${close} />`);
function Edit1({ p, close }) {
  const [name, setName] = useState(p.name), [text, setText] = useState(p.description || ""), [good, setGood] = useState(p.benefits.join("\n"));
  return html`<${Form} send=${async () => { await change("PUT", `plans/${p.id}`, { name, description: text, benefits: good.split("\n").map((x) => x.trim()).filter(Boolean) }, { loud: true }); close(); }}><${Input} label="Name" wide value=${name} set=${setName} /><${Input} label="Description" wide value=${text} set=${setText} /><${Area} label="What is good about it, one on each line" rows="5" value=${good} set=${setGood} /><//>`;
}
const price = (plan, months, d) => sheet(own(`${tr(PLAN[plan])}, ${tr(TERM[months])}`), (close) => html`<${Price} plan=${plan} months=${months} d=${d} close=${close} />`);
function Price({ plan, months, d, close }) {
  const [v, set] = useState(""), [kind, setKind] = useState("normal"), [ends, setEnds] = useState(""), past = d.history.filter((h) => h.plan_id === plan && h.months === months);
  const send = async () => { const amount_paise = rupees(v); if (kind === "offer" && !ends) throw new Error("An offer needs a last day."); const r = await change("POST", "prices", { plan_id: plan, months, amount_paise, kind, ends_on: kind === "offer" ? ends : undefined }, { loud: true }); close(r); };
  return html`<${Form} send=${send}><${Input} label="Price in rupees" unit="₹" inputmode="decimal" value=${v} set=${setV(set)} autofocus /><${Select} label="What it is" value=${kind} set=${setKind} of=${[["normal", "Normal price"], ["offer", "Offer"]]} />${kind === "offer" && html`<${Input} label="Last day of the offer" type="date" min=${today()} value=${ends} set=${setEnds} wide />`}<//>
    ${past.length > 0 && html`<p class="sub">Prices until now</p>${past.map((h) => html`<div class="alert" key=${h.id}><span class="grow"><b>${rs(h.amount_paise)}</b><small>${[h.kind === "offer" ? "Offer" : "Normal price", `Since ${date(h.starts_on)}`, h.ends_on && `Until ${date(h.ends_on)}`].filter(Boolean).join(" · ")}</small></span>${h.withdrawn_at ? html`<${Mark}>Withdrawn<//>` : html`<${Button} onClick=${async () => { if (await change("DELETE", `prices/${h.id}`)) close(); }}>Withdraw<//>`}</div>`)}`}`;
}
const setV = (set) => (x) => set(x.replace(/[^\d.]/g, ""));

/** The table of what is open, for people without a plan, with each plan, and during a trial. */
export function Opens() {
  const of = useGet("/api/admin/plans");
  return html`<div class="page"><${Head} title="What each plan opens" text="Premium always has everything; only how much can be limited. Reading, correcting and deleting one's own records is always possible." /><${Loaded} of=${of}>${(d) => html`<${Table} key=${JSON.stringify(d.columns)} d=${d} />`}<//></div>`;
}
function Table({ d }) {
  const cols = ["none", ...IDS, ...(d.columns.trial ? ["trial"] : [])], [v, set] = useState(() => structuredClone(d.columns)), [busy, setBusy] = useState(false);
  const was = JSON.stringify(d.columns), dirty = JSON.stringify(v) !== was, put = (c, f, x) => set({ ...v, [c]: { ...v[c], [f]: { ...v[c][f], ...x } } });
  const save = async () => { setBusy(true); const body = {}; for (const c of cols) { const ch = Object.fromEntries(Object.entries(v[c]).filter(([f, x]) => JSON.stringify(x) !== JSON.stringify(d.columns[c][f]))); if (Object.keys(ch).length) body[c] = ch; } await change("PUT", "settings/features", body); setBusy(false); };
  return html`${!d.settings.plans.enforced && html`<a class="tell" href="/studio/plans"><${Icon} n="gauge" /><span class="grow"><b>Plans do not decide yet</b><small>Everyone has everything, so this table has no effect until you switch it on in Plans and prices.</small></span><${Icon} n="chevron" s=${17} c="go" /></a>`}
    <${Panel} class="tablep"><div class="scroll"><table class="matrix"><thead><tr><th>What</th>${cols.map((c) => html`<th key=${c}>${PLAN[c]}</th>`)}</tr></thead><tbody>${d.features.map((f) => html`<tr key=${f.id}><th>${f.name}${f.unit && html`<small>${f.unit}</small>`}</th>${cols.map((c) => { const x = v[c][f.id]; return html`<td key=${c}><span><input type="checkbox" class="tick" aria-label=${own(`${tr(f.name)}, ${tr(PLAN[c])}`)} checked=${x.on} disabled=${c === "premium"} onChange=${(e) => put(c, f.id, { on: e.target.checked })} />
      ${f.unit && x.on && html`<input class="lim" inputmode="numeric" aria-label=${own(`${tr(f.name)}, ${tr(PLAN[c])}, ${tr("Limit")}`)} placeholder="No limit" value=${x.limit ?? ""} onInput=${(e) => { const n = e.target.value.replace(/\D/g, ""); put(c, f.id, { limit: n === "" || n === "0" ? null : Number(n) }); }} />`}</span></td>`; })}</tr>`)}</tbody></table></div><//>
    <${Panel} title="Limits during a trial"><${Switch} label="Smaller limits during the trial" text=${d.columns.trial ? "They are in the last column above" : "The same as in the plan that was chosen"} on=${!!d.columns.trial} set=${(on) => change("PUT", "settings/features", { trial: on ? {} : null })} /><//>
    ${dirty && html`<div class="savebar"><span class="grow">Changed, not saved yet</span><${Button} onClick=${() => set(structuredClone(d.columns))}>Undo<//><${Button} kind="main" busy=${busy} onClick=${save}>Save<//></div>`}`;
}
