// The dashboard: this month beside the last one, where the costs go, who is new, and what was done.
import { addMonths, app, call, clock, count, date, html, Icon, lastDay, media, monthName, news, own, rs, rs0, shortDate, today, tr, useGet, useState } from "./core.js";
import { Button, Empty, Loaded, Panel, Tabs } from "./ui.js";
import { DID, Mark, PLAN } from "./s-common.js";
import { Lines, Ring } from "./charts.js";
import { STATE } from "./s-people.js";

// A service keeps its colour, whatever else there is that month.
const TONE = { claude: "s1", google: "s2", cloudflare: "s3", email: "s4" };
const spent = (d) => Object.values(d.services).reduce((s, x) => s + x.confirmed + (x.billed ? 0 : x.estimate), 0) + d.fees;
const WAYS = { in: ["Earned", (d) => d.revenue - d.refunds, rs0, rs], out: ["Costs", spent, rs0, rs], new: ["New people", (d) => d.joined, count, count] };

export default function Home() {
  const now = today(), month = now.slice(0, 7), before = addMonths(month, -1), of = useGet(`/api/admin/money?from=${month}-01&to=${now}`), last = useGet(`/api/admin/money?from=${before}-01&to=${lastDay(before)}`).data, plans = useGet("/api/admin/plans").data?.settings.plans;
  return html`<h1 class="unseen">Dashboard</h1><${Loaded} of=${of}>${(d) => {
    const p = d.people, needs = d.cost.needs_rate.length > 0, left = d.income.net - d.now.month, n = Number(now.slice(8));
    // The last month only up to the same day; a whole month would always look better.
    const sum = (days, from, f) => Array.from({ length: n }, (_, i) => days?.[`${from}-${String(i + 1).padStart(2, "0")}`]).reduce((a, x) => a + (x ? f(x) : 0), 0);
    const moved = (f, good) => last && html`<${Moved} now=${sum(d.days, month, f)} was=${sum(last.days, before, f)} good=${good} />`;
    return html`<div class="page">${needs && html`<a class="tell" href="/studio/bills"><${Icon} n="warn" /><span class="grow"><b>Enter the dollar rate</b><small>Most providers bill in dollars. Without a rate their costs cannot be added up in rupees.</small></span><${Icon} n="chevron" s=${17} c="go" /></a>`}
      <div class="wall"><div>
        <${Panel} title=${monthName(month)} more=${html`<span class="tools">${plans && html`<${Mark} tone=${plans.open ? "good" : ""}>${plans.open ? "Plans are on sale" : "Plans are not on sale"}<//>`}<${Button} icon="refresh" class="sign1" onClick=${news}>Refresh<//></span>`}><div class="figures">
          <${Fig} icon="wallet" tone="s3" name="Earned" v=${rs0(d.income.net)}>${moved(WAYS.in[1], true)}<//>
          <${Fig} icon="receipt" tone="s2" name=${d.now.month_pending ? "Costs, estimated" : "Costs"} v=${needs ? "—" : rs0(d.now.month)}>${!needs && moved(spent, false)}<//>
          <${Fig} icon="coins" tone="s1" name="Left over" v=${needs ? "—" : rs0(left)} low=${!needs && left < 0}><small>Earned less costs</small><//>
          <${Fig} icon="users" tone="s4" name="People" v=${count(p.total)}><small>${`${count(sum(d.days, month, (x) => x.joined))} new this month, ${count(p.paid)} paying`}</small><//></div><//>
        <div class="pair"><${Days} d=${d} last=${last} month=${month} before=${before} needs=${needs} /><${Costs} d=${d} needs=${needs} /></div>
        <${Newest} /><${Paid} /></div>
      <aside><${Warnings} of=${d.alerts} /><${Done} /><${Used} d=${d} /><${Versions} /></aside></div></div>`;
  }}<//>`;
}
const Fig = ({ icon, tone, name, v, low, children }) => html`<div class="fig" style=${{ "--tone": `var(--${tone})` }}><span><${Icon} n=${icon} s=${26} />${name}</span><b class=${low ? "low" : ""}>${v}</b>${children}</div>`;
function Moved({ now, was, good }) {
  if (!was) return html`<small>${now ? "Nothing last month by now" : "Nothing yet"}</small>`;
  const by = Math.round(((now - was) / was) * 100);
  return html`<small>${by !== 0 && html`<span class=${`moved ${by > 0 === good ? "up" : "down"}`}><${Icon} n=${by > 0 ? "rise" : "fall"} s=${13} />${own(`${Math.abs(by)}%`)}</span>`}${by === 0 ? "As much as last month by now" : "than last month by now"}</small>`;
}

/** One figure day by day, over the last month's dotted line. */
function Days({ d, last, month, before, needs }) {
  const [picked, pick] = useState(null), at = picked ?? (d.income.revenue > 0 ? "in" : needs ? "new" : "out"), [name, f, short, long] = WAYS[at], n = Number(lastDay(month).slice(8));
  const row = (days, from, to) => Array.from({ length: to }, (_, i) => { const x = days?.[`${from}-${String(i + 1).padStart(2, "0")}`]; return x ? f(x) : from === month ? null : 0; });
  const total = (g) => Object.values(d.days).reduce((a, x) => a + g(x), 0);
  return html`<${Panel} title="Day by day" more=${html`<a class="more" href="/studio/money">Details</a>`}>
    <div class="picks" role="tablist" aria-label="Day by day">${Object.entries(WAYS).map(([id, [text, g, say]]) => html`<button type="button" role="tab" key=${id} aria-selected=${id === at} class=${id === at ? "on" : ""} onClick=${() => pick(id)}>${text}<b>${id === "out" && needs ? "—" : say(total(g))}</b></button>`)}</div>
    <${Lines} name=${name} now=${row(d.days, month, n)} was=${last ? row(last.days, before, Math.min(n, Number(lastDay(before).slice(8)))) : []} day=${(i) => shortDate(`${month}-${String(i + 1).padStart(2, "0")}`)} say=${long} axis=${short} scale=${at === "new" ? 1 : 100} />
    <dl class="strip">${[["Costs today", rs(d.now.today)], ["Yesterday", rs(d.now.yesterday)], ["Whole month, about", d.now.projected === null ? "—" : rs0(d.now.projected)], ["Last month", rs0(d.now.last_month)]].map(([k, v]) => html`<div key=${k}><dt>${k}</dt><dd>${needs ? "—" : v}</dd></div>`)}</dl><//>`;
}
function Costs({ d, needs }) {
  const b = d.budgets.month_paise, used = b ? d.now.month / b : null, all = Object.entries(d.cost.services).map(([k, v]) => ({ id: k, name: d.services[k], v: v.best, tone: TONE[k] || "s0" })).filter((x) => x.v > 0).sort((x, y) => y.v - x.v);
  return html`<${Panel} title="Where the costs go" more=${html`<a class="more" href="/studio/bills">Bills</a>`}>${needs || !all.length ? html`<${Empty} icon="receipt" title=${needs ? "Enter the dollar rate" : "No costs this month"} />` : html`<${Ring} of=${all} name="This month" total=${rs0(d.now.month)} say=${rs0} />`}
    ${b && !needs && html`<div class=${`note ${used >= 1 ? "bad" : used >= 0.75 ? "soon" : ""}`}><${Icon} n="gauge" s=${17} /><span>${`${Math.round(used * 100)}% of your limit of ${rs0(b)}`}</span><a href="/studio/limits">Limits</a></div>`}<//>`;
}
function Newest() {
  const of = useGet("/api/admin/users");
  return html`<${Panel} title="Newest people" class="tablep" more=${html`<a class="more" href="/studio/people">Everyone</a>`}><${Loaded} of=${of}>${(d) => html`<div class="scroll"><table class="list"><thead><tr><th>Person</th><th class="st hide1">Joined</th><th class="st">Plan</th><th class="hide1">Last here</th></tr></thead>
    <tbody>${d.users.slice(0, 6).map((u) => html`<tr key=${u.id}><td><a href=${`/studio/people/${u.id}`}><${Face} u=${{ ...u, photo_key: null }} /><span><b>${own(u.name || u.email)}</b><small>${own(u.name ? u.email : "")}</small></span></a></td><td class="st hide1">${shortDate(u.joined_at)}</td>
      <td class="st">${u.closed_at ? html`<${Mark} tone="bad">Being deleted<//>` : u.suspended_at ? html`<${Mark} tone="bad">Paused<//>` : u.plan?.on ? html`<${Mark} tone="good">${PLAN[u.plan.plan_id]}<//>` : u.admin ? html`<${Mark} tone="ink">Admin<//>` : html`<${Mark}>Without<//>`}</td><td class="hide1">${u.last_seen_day ? shortDate(u.last_seen_day) : "Not known"}</td></tr>`)}</tbody></table></div>`}<//><//>`;
}
function Paid() {
  const [state, setState] = useState("all"), of = useGet(`/api/admin/payments?page=0${state === "all" ? "" : `&status=${state}`}`);
  return html`<${Panel} title="Payments" class="tablep" more=${html`<span class="tools"><${Tabs} label="State" at=${state} pick=${setState} of=${[["all", "All"], ["paid", "Paid"], ["waiting", "Waiting"], ["failed", "Failed"]]} /><a class="more" href="/studio/payments">Details</a></span>`}><${Loaded} of=${of}>${(d) => (d.payments.length ? html`<div class="scroll"><table class="list"><thead><tr><th>Person</th><th class="st hide1">Day</th><th class="st">State</th><th>Amount</th></tr></thead>
    <tbody>${d.payments.slice(0, 5).map((x) => { const name = [x.first_name, x.surname].filter(Boolean).join(" ") || x.email || "—", [tone, said] = STATE[x.status] || ["", x.status]; return html`<tr key=${x.id}><td><a href=${`/studio/people/${x.user_id}`}><${Face} u=${{ name }} /><span><b>${own(name)}</b><small>${PLAN[x.plan_id] || ""}</small></span></a></td><td class="st hide1">${shortDate(x.paid_at || x.due_at || x.created_at)}</td><td class="st"><${Mark} tone=${tone}>${said}<//></td><td><b>${rs(x.amount_paise)}</b></td></tr>`; })}</tbody></table></div>`
    : html`<${Empty} icon="card" title="No payments yet" text="They appear here as soon as someone pays." />`)}<//><//>`;
}
const Warnings = ({ of }) => html`<${Panel} title="Warnings" more=${of.length > 0 && html`<${Button} kind="plain" onClick=${async () => { await call("POST", "/api/admin/alerts/seen", {}).catch(() => {}); news(); }}>Seen<//>`}>${of.length ? of.map((a) => html`<div class="alert" key=${a.id}><span class=${`dot ${a.level === "error" ? "bad" : a.level === "warning" ? "soon" : ""}`}><${Icon} n=${a.level === "info" ? "gauge" : "warn"} s=${17} /></span><span class="grow"><b>${a.text}</b><small>${own(`${tr(shortDate(a.created_at))}, ${clock(a.created_at)}`)}</small></span></div>`) : html`<${Empty} icon="check" title="Nothing to worry about" text="Costs that rise fast, limits and failed payments show up here, and by email." />`}<//>`;
function Done() {
  const of = useGet("/api/admin/audit");
  return html`<${Panel} title="What was done here" more=${html`<a class="more" href="/studio/record">Everything</a>`}><${Loaded} of=${of}>${(d) => (d.entries.length ? d.entries.slice(0, 5).map((e) => html`<div class="line" key=${e.id}><${Icon} n="history" s=${26} /><b>${DID[e.action] || own(e.action)}</b><time>${shortDate(e.at)}</time><small>${[own(clock(e.at)), e.reason && own(e.reason)].filter(Boolean).join(" · ")}</small></div>`) : html`<p class="muted">Nothing yet</p>`)}<//><//>`;
}
function Used({ d }) {
  const act = (k) => d.activity[k]?.units || 0;
  return html`<${Panel} title="Used this month"><dl>${[["Active people", d.people.active], ["Sufi questions", act("ai.sufi")], ["Bills and papers read", act("ai.ocr")], ["Voice entries", act("ai.voice")], ["Maps opened", act("google.map_loads")]].map(([k, v]) => html`<div key=${k}><dt>${k}</dt><dd>${count(v)}</dd></div>`)}</dl><//>`;
}
function Versions() {
  const of = useGet("/api/admin/app"), list = of.data?.versions?.filter((v) => !v.test).slice(0, 3);
  return html`<${Panel} title="The app" more=${html`<a class="more" href="/studio/app">All versions</a>`}>${list?.length ? list.map((v) => html`<div class="alert" key=${v.version}><span class="dot"><${Icon} n="phone" s=${17} /></span><span class="grow"><b>${own(v.version)}</b><small>${date(v.at)}</small></span><small>${`${count(v.downloads)} downloads`}</small></div>`) : of.wait ? null : html`<p class="muted">The versions could not be read right now.</p>`}<//>`;
}
export const Face = ({ u }) => html`<span class="face">${u.photo_key ? html`<img src=${media(u.photo_key)} alt="" />` : own((u.name || u.email || "?")[0].toUpperCase())}</span>`;
export const PersonRow = ({ u }) => html`<a class="row" href=${`/studio/people/${u.id}`}><${Face} u=${{ ...u, photo_key: null }} /><span class="grow"><b>${own(u.name || u.email)}</b><small>${own(u.name ? u.email : "")}</small></span>
  <span class="tags">${u.admin && html`<${Mark} tone="ink">Admin<//>`}${u.closed_at ? html`<${Mark} tone="bad">Being deleted<//>` : u.suspended_at && html`<${Mark} tone="bad">Paused<//>`}${u.plan?.on && html`<${Mark} tone="good">${PLAN[u.plan.plan_id]}<//>`}</span><span class="end"><small>${u.last_seen_day ? shortDate(u.last_seen_day) : "Not known"}</small></span><${Icon} n="chevron" s=${16} c="go" /></a>`;
