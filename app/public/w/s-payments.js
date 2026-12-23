// Payments, money given back, and the messages of the payment company.
import { clock, date, html, own, rs, tr, useGet, useState } from "./core.js";
import { Empty, Loaded, Panel, Tabs } from "./ui.js";
import { Head, Mark, Pager } from "./s-common.js";
import { Pay } from "./s-people.js";
export default function Payments() {
  const [state, setState] = useState("all"), [page, setPage] = useState(0), of = useGet(`/api/admin/payments?page=${page}${state === "all" ? "" : `&status=${state}`}`);
  return html`<div class="page"><${Head} title="Payments" /><div class="filter"><${Tabs} label="State" at=${state} pick=${(s) => { setState(s); setPage(0); }} of=${[["all", "All"], ["paid", "Paid"], ["failed", "Failed"], ["waiting", "Waiting"]]} /></div>
    <${Loaded} of=${of}>${(d) => html`<div class="cols"><div><${Panel}>${d.payments.length ? d.payments.map((x) => html`<${Pay} key=${x.id} x=${x} who />`) : html`<${Empty} icon="card" title="No payments yet" text="They appear here as soon as someone pays." />`}<//><${Pager} page=${page} more=${d.more} set=${setPage} /></div>
      <aside><${Panel} title="Given back">${d.refunds.length ? d.refunds.map((r) => html`<div class="alert" key=${r.id}><span class="grow"><b>${rs(r.amount_paise)}</b><small>${[date(r.created_at), own(r.note || "")].filter(Boolean).join(" · ")}</small></span><${Mark} tone=${r.status === "done" ? "good" : r.status === "failed" ? "bad" : ""}>${{ done: "Done", failed: "Refused" }[r.status] || "Waiting"}<//></div>`) : html`<p class="muted">Nothing yet</p>`}<//>
        <${Panel} title="Messages from Cashfree"><p class="muted gap">Each one only says that it is time to look; what counts is what Cashfree answers when asked.</p>${d.events.slice(0, 12).map((e, i) => html`<div class="alert" key=${i}><span class="grow"><b class="code">${own(e.type)}</b><small>${own(`${tr(date(e.received_at))}, ${clock(e.received_at)}`)}</small></span></div>`)}<//></aside></div>`}<//></div>`;
}
