// The dashboard: this month on one scale, warnings, people, what runs up costs, and the app itself.
import { app, call, clock, count, date, html, Icon, media, monthName, news, own, rs, rs0, shortDate, today, tr, useGet, useState } from "./core.js";
import { Button, Empty, Loaded, Panel } from "./ui.js";
import { Mark, PLAN } from "./s-common.js";

export default function Home() {
  const now = today(), from = `${now.slice(0, 7)}-01`, of = useGet(`/api/admin/money?from=${from}&to=${now}`), users = useGet("/api/admin/users"), ap = useGet("/api/admin/app"), plans = useGet("/api/admin/plans");
  return html`<${Loaded} of=${of}>${(d) => {
    const p = d.people, left = d.income.net - d.now.month, needs = d.cost.needs_rate.length > 0, b = d.budgets.month_paise, used = b ? d.now.month / b : null;
    const services = Object.entries(d.cost.services).map(([k, v]) => [d.services[k], v.best]).filter(([, v]) => v > 0).sort((x, y) => y[1] - x[1]), top = services[0]?.[1] || 1, act = (k) => d.activity[k]?.units || 0, last = ap.data?.versions?.find((v) => !v.test);
    const sale = plans.data?.settings.plans;
    return html`<div class="page"><section class="cluster"><div class="over"><header><div><h1>${app.user.first_name ? `Hello ${own(app.user.first_name)}` : "Hello"}</h1><p>${monthName(now.slice(0, 7))}</p></div>
        <div class="state">${sale && html`<${Mark} tone=${sale.open ? "good" : ""}>${sale.open ? "Plans are on sale" : "Plans are not on sale"}<//>`}</div></header>
        <div class="figures"><${Fig} name="People" v=${count(p.total)} /><${Fig} name="Paying" v=${count(p.paid)} /><${Fig} name="Earned" v=${rs0(d.income.net)} /><${Fig} name=${d.now.month_pending ? "Costs, estimated" : "Costs"} v=${needs ? "—" : rs0(d.now.month)} /><${Fig} name="Left over" v=${needs ? "—" : rs0(left)} tone=${left < 0 ? "low" : "up"} /></div>
        <${Scale} month=${now.slice(0, 7)} days=${d.days} /></div></section>
      ${needs && html`<a class="tell" href="/studio/bills"><${Icon} n="warn" /><span class="grow"><b>Enter the dollar rate</b><small>Most providers bill in dollars. Without a rate their costs cannot be added up in rupees.</small></span><${Icon} n="chevron" s=${17} c="go" /></a>`}
      <div class="cols"><div>
        <${Panel} title="Warnings" more=${d.alerts.length > 0 && html`<${Button} kind="plain" onClick=${async () => { await call("POST", "/api/admin/alerts/seen", {}).catch(() => {}); news(); }}>Seen<//>`}>${d.alerts.length ? d.alerts.map((a) => html`<div class="alert" key=${a.id}><span class=${`dot ${a.level === "error" ? "bad" : a.level === "warning" ? "soon" : ""}`}><${Icon} n=${a.level === "info" ? "gauge" : "warn"} s=${18} /></span><span class="grow"><b>${a.text}</b><small>${own(`${tr(shortDate(a.created_at))}, ${clock(a.created_at)}`)}</small></span></div>`) : html`<${Empty} icon="check" title="Nothing to worry about" text="Costs that rise fast, limits and failed payments show up here, and by email." />`}<//>
        <${Panel} title="Newest people" more=${html`<a class="more" href="/studio/people">Everyone</a>`}><${Loaded} of=${users}>${(u) => u.users.slice(0, 6).map((x) => html`<${PersonRow} key=${x.id} u=${x} />`)}<//><//></div>
        <aside><${Panel} title="Costs this month" more=${html`<a class="more" href="/studio/money">Details</a>`}><p class="huge">${needs ? "—" : rs0(d.now.month)}</p>
          ${b && html`<div class="level"><i class=${used >= 1 ? "bad" : used >= 0.75 ? "soon" : ""} style=${{ width: `${Math.min(100, used * 100)}%` }} /></div><p class="muted">${`${Math.round(used * 100)}% of your limit of ${rs0(b)}`}</p>`}
          <dl><div><dt>Today</dt><dd>${rs(d.now.today)}</dd></div><div><dt>Yesterday</dt><dd>${rs(d.now.yesterday)}</dd></div>${d.now.projected !== null && html`<div><dt>Whole month, about</dt><dd>${rs0(d.now.projected)}</dd></div>`}<div><dt>Last month</dt><dd>${rs0(d.now.last_month)}</dd></div></dl>
          ${services.map(([n, v]) => html`<div class="share" key=${n}><span>${n}</span><b>${rs0(v)}</b><i style=${{ width: `${(v / top) * 100}%` }} /></div>`)}<//>
        <${Panel} title="Used this month"><dl>${[["Active people", p.active], ["Sufi questions", act("ai.sufi")], ["Bills and papers read", act("ai.ocr")], ["Voice entries", act("ai.voice")], ["Maps opened", act("google.map_loads")]].map(([k, v]) => html`<div key=${k}><dt>${k}</dt><dd>${count(v)}</dd></div>`)}</dl><//>
        <${Panel} title="The app" more=${html`<a class="more" href="/studio/app">All versions</a>`}>${last ? html`<p class="huge">${last.version}</p><p class="muted">${`Since ${date(last.at)}`}</p><dl><div><dt>Downloads</dt><dd>${count(last.downloads)}</dd></div></dl>` : html`<p class="muted">The versions could not be read right now.</p>`}<//></aside></div></div>`;
  }}<//>`;
}
const Fig = ({ name, v, tone }) => html`<div class=${`fig ${tone || ""}`}><b>${v}</b><span>${name}</span></div>`;
export const Face = ({ u }) => html`<span class="face">${u.photo_key ? html`<img src=${media(u.photo_key)} alt="" />` : own((u.name || u.email || "?")[0].toUpperCase())}</span>`;
export const PersonRow = ({ u }) => html`<a class="row" href=${`/studio/people/${u.id}`}><${Face} u=${{ ...u, photo_key: null }} /><span class="grow"><b>${own(u.name || u.email)}</b><small>${own(u.name ? u.email : "")}</small></span>
  <span class="tags">${u.admin && html`<${Mark} tone="ink">Admin<//>`}${u.closed_at ? html`<${Mark} tone="bad">Being deleted<//>` : u.suspended_at && html`<${Mark} tone="bad">Paused<//>`}${u.plan?.on && html`<${Mark} tone="good">${PLAN[u.plan.plan_id]}<//>`}</span><span class="end"><small>${u.last_seen_day ? shortDate(u.last_seen_day) : "Not known"}</small></span><${Icon} n="chevron" s=${16} c="go" /></a>`;

/** What came in above the line and what it cost below it, day by day, like the scale of an instrument. */
function Scale({ month, days }) {
  const [over, setOver] = useState(null), n = new Date(Date.UTC(+month.slice(0, 4), +month.slice(5, 7), 0)).getUTCDate(), all = Array.from({ length: n }, (_, i) => `${month}-${String(i + 1).padStart(2, "0")}`), now = today();
  const of = all.map((day) => { const d = days[day]; return { day, d, in: d ? d.revenue - d.refunds : 0, out: d ? Object.values(d.services).reduce((s, x) => s + x.confirmed + (x.billed ? 0 : x.estimate), 0) + d.fees : 0 }; }), up = Math.max(1, ...of.map((x) => x.in)), low = Math.max(1, ...of.map((x) => x.out)), s = over !== null && of[over];
  return html`<div class="ruler" onMouseLeave=${() => setOver(null)}><div class="scale two">${of.map((x, i) => html`<button type="button" key=${x.day} disabled=${x.day > now} class=${x.day === now ? "now" : ""} aria-label=${own(`${tr(shortDate(x.day))}: ${tr("Earned")} ${rs0(x.in)}, ${tr("Costs")} ${rs0(x.out)}`)} onMouseEnter=${() => setOver(i)} onFocus=${() => setOver(i)} onBlur=${() => setOver(null)}>
      <span class="up">${x.in > 0 && html`<i style=${{ height: `${18 + 82 * (x.in / up)}%` }} />`}</span><span class="low"><i class=${x.out ? "" : "none"} style=${{ height: `${x.out ? 14 + 86 * (x.out / low) : 8}%` }} /></span><em>${i === 0 || (i + 1) % 5 === 0 ? i + 1 : ""}</em></button>`)}</div>
    <p class="read">${s ? html`<b>${date(s.day)}</b><span>${`Earned ${rs(s.in)}`}</span><span>${`Costs ${rs(s.out)}`}</span>${s.d?.joined > 0 && html`<span>${`${s.d.joined} new people`}</span>`}` : html`<span class="key"><u class="fuel" />Earned</span><span class="key"><i />Costs</span>`}</p></div>`;
}
