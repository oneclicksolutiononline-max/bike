// Income and costs of any days: the picture, each service, and what it was counted from.
import { addDays, addMonths, count, date, html, Icon, lastDay, own, rs, rs0, save, today, tr, useGet, useState } from "./core.js";
import { Input, Loaded, Menu, Panel, Tabs } from "./ui.js";
import { Bars } from "./charts.js";
import { csv, xlsx } from "./files.js";
import { Facts, Sums, usd } from "./s-common.js";

const SPANS = [["month", "This month"], ["last", "Last month"], ["3", "3 months"], ["12", "12 months"], ["own", "Other days"]];
export default function Money() {
  const now = today(), m = now.slice(0, 7), [span, setSpan] = useState("month"), [days, setDays] = useState([addDays(now, -30), now]);
  const [from, to] = { month: [`${m}-01`, now], last: [`${addMonths(m, -1)}-01`, lastDay(addMonths(m, -1))], 3: [`${addMonths(m, -2)}-01`, now], 12: [`${addMonths(m, -11)}-01`, now], own: days }[span];
  const of = useGet(from <= to && `/api/admin/money?from=${from}&to=${to}`), name = `my-bike-${from}-${to}`;
  return html`<div class="page"><header class="head"><div><h1>Income and costs</h1><p class="muted">${own(`${tr(date(from))} – ${tr(date(to))}`)}</p></div><div class="tools noprint">${of.data && html`<${Menu} label="Export" icon="download" of=${[["Excel", () => save(`${name}.xlsx`, xlsx(sheets(of.data))), "file"], ["CSV", () => save(`${name}.csv`, csv(byDay(of.data)), "text/csv"), "file"], ["PDF or print", () => print(), "print"]]} />`}</div></header>
    <div class="filter noprint"><${Tabs} label="Time" of=${SPANS} at=${span} pick=${setSpan} />${span === "own" && html`<div class="two"><${Input} label="From" type="date" max=${days[1]} value=${days[0]} set=${(x) => x && setDays([x, days[1]])} /><${Input} label="To" type="date" min=${days[0]} max=${now} value=${days[1]} set=${(x) => x && setDays([days[0], x])} /></div>`}</div>
    <${Loaded} of=${of}>${(d) => html`<${Report} d=${d} from=${from} to=${to} />`}<//></div>`;
}
const costOf = (x) => Object.values(x.services).reduce((s, v) => s + v.confirmed + (v.billed ? 0 : v.estimate), 0);
function steps(d, from, to) {
  const n = (Date.parse(to) - Date.parse(from)) / 864e5 + 1, at = n > 95 ? (x) => x.slice(0, 7) : n > 40 ? (x) => addDays(x, -((new Date(x).getUTCDay() + 6) % 7)) : (x) => x, out = new Map();
  for (let x = from; x <= to; x = addDays(x, 1)) { const k = at(x), o = out.get(k) || { v: [0, 0] }, y = d.days[x]; if (y) { o.v[0] += y.revenue - y.refunds; o.v[1] += costOf(y) + y.fees; } out.set(k, o); }
  return [...out].map(([k, o]) => ({ at: k, month: k.length === 7, ...o }));
}
function Report({ d, from, to }) {
  const c = d.cost, i = d.income, p = d.people, needs = c.needs_rate.length > 0, list = Object.entries(c.services).sort((x, y) => y[1].best - x[1].best), joined = Object.values(p.joined).reduce((a, b) => a + b, 0), first = Object.values(p.first_paid).reduce((a, b) => a + b, 0), [on, setOn] = useState(null);
  return html`${needs && html`<a class="tell" href="/studio/bills"><${Icon} n="warn" /><span class="grow"><b>Enter the dollar rate</b><small>Most providers bill in dollars. Without a rate their costs cannot be added up in rupees.</small></span><${Icon} n="chevron" s=${17} c="go" /></a>`}
    <${Sums} of=${[["Income", rs0(i.net)], ["Costs", rs0(c.best), "", c.pending > 0 ? `${rs0(c.pending)} of it estimated` : "Confirmed by bills"], ["Profit, estimated", rs0(d.profit.estimated), d.profit.estimated >= 0 ? "good" : "low"], ["Profit, confirmed", d.profit.confirmed === null ? "Not yet" : rs0(d.profit.confirmed)], d.profit.margin !== null && i.net > 0 && ["Margin", `${Math.round(d.profit.margin * 100)}%`]]} />
    <${Panel} title="Income and costs"><${Bars} grouped rows=${steps(d, from, to)} of=${["Income", "Costs"]} tones=${["s1", "s2"]} unit="₹" say=${rs0} /><//>
    <div class="cols"><div><${Panel} title="By service" class="tablep"><div class="scroll"><table class="list plain"><thead><tr><th>Service</th><th>Estimated</th><th>Billed</th><th>Counts</th></tr></thead><tbody>${list.map(([k, v]) => html`<tr key=${k} class=${`tap ${on === k ? "on" : ""}`} onClick=${() => setOn(on === k ? null : k)}><td><button type="button" aria-expanded=${on === k}><${Icon} n=${on === k ? "down" : "chevron"} s=${16} /><b>${d.services[k]}</b></button></td><td>${rs(c.difference[k]?.estimate ?? v.estimate)}</td><td>${v.confirmed ? rs(v.confirmed) : "—"}</td><td><b>${rs(v.best)}</b></td></tr>
            ${on === k && html`<tr class="more1"><td colSpan="4"><${Service} k=${k} d=${d} /></td></tr>`}`)}</tbody></table></div><//>
        ${c.unpriced.length > 0 && html`<${Panel} title="Used, but without a price"><p class="muted">These are not in the sums. Add a price for them.</p><${Facts} of=${c.unpriced.map((u) => [u.metric ?? u, u.units ? count(u.units) : ""])} /><//>`}</div>
      <aside><${Panel} title="Income"><${Facts} of=${[["Payments", count(i.payments)], ["Paid", rs(i.revenue)], ["Given back", i.refunds > 0 && rs(-i.refunds)], ["Payment fees", rs(-(i.fees + i.fees_estimate))], ["Left of it", rs(i.net)]]} />${i.fees_unknown_on > 0 && html`<p class="muted">The payment fee is not known yet. Enter it in Limits and warnings.</p>`}<//>
        <${Panel} title="People"><${Facts} of=${[["New people", joined], ["First payment", first], ["Active", p.active], ["On trial", p.trial], ["Paying", p.paid], ["Given for free", p.gifts], ["Cost per active person", p.cost_per_active !== null && rs(p.cost_per_active)], ["Cost per paying person", p.cost_per_paid !== null && rs(p.cost_per_paid)]]} /><//>
        <${Panel} title="Used"><${Facts} of=${Object.values(d.activity).map((x) => [x.name, count(x.units)])} /><//></aside></div>`;
}
function Service({ k, d }) {
  const list = d.metrics.filter((m) => m.service === k).sort((a, b) => (b.paise || 0) - (a.paise || 0)), diff = d.cost.difference[k];
  return html`<table class="list inner"><thead><tr><th>What</th><th>Used</th><th>Free left</th><th>Price</th><th>Cost</th></tr></thead><tbody>${list.map((m) => { const each = m.price?.tiers?.[0]?.[1], big = m.unit === "tokens" || m.service === "cloudflare"; return html`<tr key=${m.metric}><td>${m.name}</td><td>${`${count(m.units)}`}</td><td>${m.free ? count(m.free_left) : "—"}</td><td>${each ? big ? `${usd(each)} for 10,00,000` : `${usd(each / 1000)} for 1,000` : "—"}</td><td>${m.paise === null ? "—" : rs(m.paise)}</td></tr>`; })}</tbody></table>
    ${!list.length && html`<p class="muted">Regular costs only.</p>`}${diff && html`<p class="muted">${`Billed ${rs(diff.billed)}, estimated ${rs(diff.estimate)}`}</p>`}`;
}
const R = (p) => (p === null || p === undefined ? null : Math.round(p) / 100);
const byDay = (d) => { const s = Object.keys(d.cost.services); return [[tr("Date"), ...["Income", "Given back", "Payment fees", "Costs"].map(tr), ...s.map((k) => d.services[k]), tr("New people")], ...Object.entries(d.days).map(([k, x]) => [k, R(x.revenue), R(x.refunds), R(x.fees), R(costOf(x)), ...s.map((y) => { const v = x.services[y]; return v ? R(v.confirmed + (v.billed ? 0 : v.estimate)) : 0; }), x.joined])]; };
const sheets = (d) => [
  [tr("Summary"), [[tr("What"), "₹"], [tr("From"), d.from], [tr("To"), d.to], [tr("Income"), R(d.income.net)], [tr("Costs"), R(d.cost.best)], [tr("Only estimated"), R(d.cost.pending)], [tr("Profit, estimated"), R(d.profit.estimated)], [tr("Profit, confirmed"), R(d.profit.confirmed)]]],
  [tr("By service"), [[tr("Service"), tr("Estimated"), tr("Billed"), tr("Counts")], ...Object.entries(d.cost.services).map(([k, v]) => [d.services[k], R(v.estimate), R(v.confirmed), R(v.best)])]],
  [tr("Each day"), byDay(d)],
  [tr("Used"), [[tr("Service"), tr("What"), tr("Used"), tr("Unit"), tr("Free left"), tr("Cost")], ...d.metrics.map((m) => [d.services[m.service], m.name, m.units, m.unit, m.free_left, R(m.paise)])]],
];
