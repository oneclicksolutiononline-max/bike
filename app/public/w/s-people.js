// Everyone who uses My Bike, and one person with what can be done for them.
import { addDays, clock, count, date, go, html, Icon, own, rs, rs0, shortDate, today, tr, useEffect, useGet, useState } from "./core.js";
import { Button, Empty, Form, Input, Loaded, Panel, Select, sheet, Switch } from "./ui.js";
import { askFor, bytes, change, DID, Facts, Head, Mark, Pager, PLAN, reason, rupees, STATUS, TERM, whole } from "./s-common.js";
import { Face } from "./s-home.js";

export default function People() {
  const [text, setText] = useState(""), [q, setQ] = useState(""), [page, setPage] = useState(0), of = useGet(`/api/admin/users?page=${page}&q=${encodeURIComponent(q)}`);
  useEffect(() => { const t = setTimeout(() => { setQ(text.trim()); setPage(0); }, 220); return () => clearTimeout(t); }, [text]);
  return html`<div class="page"><${Head} title="People" /><input id="find" class="bigfind" type="search" placeholder="Name or email" aria-label="Find someone" value=${text} onInput=${(e) => setText(e.target.value)} />
    <${Loaded} of=${of}>${(d) => (d.users.length ? html`<${Panel} class="tablep"><div class="scroll"><table class="list"><thead><tr><th>Person</th><th>Plan</th><th>Joined</th><th>Last here</th><th>Paid</th><th>Costs this month</th><th>Left over, about</th><th>Room</th></tr></thead><tbody>${d.users.map((u) => html`<tr key=${u.id}><td><a href=${`/studio/people/${u.id}`}><${Face} u=${u} /><span><b>${own(u.name || u.email)}</b><small>${own(u.name ? u.email : "")}</small></span></a></td>
      <td>${u.closed_at ? html`<${Mark} tone="bad">Being deleted<//>` : u.suspended_at ? html`<${Mark} tone="bad">Paused<//>` : u.admin ? html`<${Mark} tone="ink">Admin<//>` : u.plan?.on ? html`<${Mark} tone=${u.plan.status === "past_due" ? "soon" : "good"}>${own(`${tr(PLAN[u.plan.plan_id])}, ${tr(STATUS[u.plan.status])}`)}<//>` : u.plan?.status === "pending" ? html`<${Mark}>Waiting for the bank<//>` : html`<span class="muted">No plan</span>`}</td>
      <td>${shortDate(u.joined_at)}</td><td>${u.last_seen_day ? shortDate(u.last_seen_day) : "—"}</td><td>${rs0(u.paid_paise - u.refunded_paise)}</td><td>${rs(u.month.cost_paise)}</td><td class=${u.month.profit_paise > 0 ? "good" : u.month.profit_paise < 0 ? "low" : ""}>${rs0(u.month.profit_paise)}</td><td>${bytes(u.db_bytes + u.media_bytes)}</td></tr>`)}</tbody></table></div><//><${Pager} page=${page} more=${d.more} set=${setPage} />` : html`<${Panel}><${Empty} icon="users" title="Nobody found" text="Try fewer letters of the name or the email." /><//>`)}<//></div>`;
}

export function Person({ id }) {
  const of = useGet(`/api/admin/users/${id}`);
  return html`<div class="page"><a class="back" href="/studio/people"><${Icon} n="left" s=${17} />People</a><${Loaded} of=${of}>${(d) => html`<${One} d=${d} />`}<//></div>`;
}
function One({ d }) {
  const u = d.user, p = u.plan, at = `users/${u.id}/`, m = u.month;
  const act = (what, title, text, body, label = "Why", danger) => askFor(title, { label, text, act: title, danger, read: reason, send: (r) => change("POST", at + what, { ...body, reason: r }, { loud: true }) });
  return html`<header class="head"><div class="who"><${Face} u=${u} /><div><h1>${own(u.name || u.email)}</h1><p class="muted">${own(u.email)}</p></div></div><div class="tags">${u.admin && html`<${Mark} tone="ink">Admin<//>`}${u.closed_at && html`<${Mark} tone="bad">Being deleted<//>`}${u.suspended_at && html`<${Mark} tone="bad">${`Paused since ${date(u.suspended_at)}`}<//>`}</div></header>
    <section class="sums"><div><b>${rs0(u.paid_paise - u.refunded_paise)}</b><span>Paid</span></div><div><b>${rs(m.cost_paise)}</b><span>Costs this month</span></div><div><b class=${m.profit_paise >= 0 ? "good" : "low"}>${rs(m.profit_paise)}</b><span>Left over, about</span></div><div><b>${bytes(u.db_bytes + u.media_bytes)}</b><span>Room</span></div></section>
    <div class="cols"><div>
      <${Panel} title="Plan">${p ? html`<${Facts} of=${[["Plan", own([PLAN[p.plan_id], p.months && (TERM[p.months] || `${p.months} months`)].filter(Boolean).map(tr).join(", "))], ["State", STATUS[p.status]], ["Price", p.amount_paise > 0 && rs(p.amount_paise)], ["Given by you", p.gift && (own(p.note) || "Yes")], ["Test", p.test && "Yes"], ["Trial ends", p.status === "trial" && p.trial_ends_at && date(p.trial_ends_at)], ["Runs until", p.period_end && date(p.period_end)], ["Next payment", p.next_charge_at && p.autopay === "active" && date(p.next_charge_at)], ["AutoPay", { active: "On", cancelled: "Off", paused: "On hold", pending: "Waiting for the bank" }[p.autopay]]]} />` : html`<p class="muted">No plan</p>`}
        <${Facts} of=${[["Free trial", u.trial_allowed_again ? "Allowed again" : u.trial_used_at ? "Used" : "Not used"]]} />
        <div class="acts start"><${Button} icon="crown" onClick=${() => gift(u)}>Give a plan for free<//>${p?.period_end && html`<${Button} icon="calendar" onClick=${() => days(u)}>Add days<//>`}${u.trial_used_at && !u.trial_allowed_again && html`<${Button} onClick=${() => act("trial", "Allow another free trial", "They can start one more free trial.", {})}>Allow another free trial<//>`}
          ${p && ["trial", "active", "past_due", "scheduled", "pending"].includes(p.status) && html`<${Button} icon="stop" onClick=${() => act("stop-plan", "Stop the plan", "AutoPay ends, so nothing more is charged. What is paid for can still be used.", { subscription_id: p.id }, "Why", true)}>Stop the plan<//>`}</div><//>
      <${Panel} title="Payments">${d.payments.length ? d.payments.map((x) => html`<${Pay} key=${x.id} x=${x} />`) : html`<p class="muted">No payments yet</p>`}<//>
      <${Panel} title="What was done">${d.actions.length ? d.actions.map((a, i) => html`<div class="alert" key=${i}><span class="dot"><${Icon} n="history" s=${18} /></span><span class="grow"><b>${DID[a.action] || own(a.action)}</b><small>${[date(a.at), a.reason && own(a.reason)].filter(Boolean).join(" · ")}</small></span></div>`) : html`<p class="muted">Nothing yet</p>`}<//></div>
    <aside><${Panel} title="Account"><${Facts} of=${[["Email", u.verified ? "Confirmed" : "Not confirmed"], ["Google", u.google ? "Yes" : "No"], ["Joined", date(u.joined_at)], ["Last here", u.last_seen_day ? date(u.last_seen_day) : "Not known"]]} />
        ${!u.admin && html`<div class="acts start">${u.suspended_at ? html`<${Button} icon="undo" onClick=${() => act("restore", "Open the account", "They can use My Bike again, with everything as it was.", {})}>Open the account<//>` : html`<${Button} icon="lock" onClick=${() => act("suspend", "Pause the account", "They cannot use My Bike until you open it again. Nothing is deleted. Payments go on until you stop the plan.", {}, "Why", true)}>Pause the account<//>`}</div>`}<//>
      ${!u.admin && html`<${Panel} title="Delete data">${u.deleting.map((x) => html`<p class="gap" key=${x.kind}><b>${x.kind === "account" ? "The account is being deleted" : "The records are deleted"}</b><br /><span class="muted">${`${x.by === "admin" ? tr("By you") : tr("By the person")}. ${tr(`For good on ${date(x.erase_at)}`)}`}</span></p>`)}
        ${u.paying ? html`<p class="muted">This person pays for a plan, so their data is kept safe. Only they can delete it.</p>` : html`<div class="acts start">${!u.closed_at && html`<${Button} icon="trash" onClick=${() => erase(u)}>Delete data<//>`}${u.deleting.length > 0 && html`<${Button} icon="undo" onClick=${() => act("bring-back", "Bring it back", "Everything is there again, as it was before.", {})}>Bring it back<//>`}</div>`}<//>`}
      <${Panel} title="Approvals"><${Agreed} c=${d.consents} /><//>
      <${Panel} title="Used this month"><${Facts} of=${[["Sufi questions", count(m.sufi)], ["Claude tokens", count(m.tokens)], ["Google Maps", count(m.maps)], ...Object.entries(m.services).filter(([, v]) => v > 0).map(([k, v]) => [{ claude: "Claude AI", google: "Google Maps Platform", cloudflare: "Cloudflare" }[k] || k, rs(v)])]} /><//>
      <${Panel} title="Storage"><${Facts} of=${[["Records", bytes(u.db_bytes)], ["Photos and papers", bytes(u.media_bytes)]]} /><//></aside></div>`;
}
const NAME = { account: "My records in My Bike", location: "Location", journeys: "Travel history", photos: "Camera and photos", voice: "Voice", ai: "Claude AI", crash: "Help after a crash", rider: "Lent vehicle" };
const SAID = { given: ["ok", "Agreed"], refused: ["", "Not agreed"], taken_back: ["bad", "Taken back"] };
/** The proof that the law asks for: each answer, newest first, and whether the seals fit. */
function Agreed({ c }) {
  if (!c?.rows.length) return html`<p class="muted">Not asked yet. The version of the app is from before 3.18.</p>`;
  return html`<p class=${c.whole ? "muted" : "low"}>${c.whole ? "Given and taken back by this person. Nothing was changed later." : "These rows do not fit together: something was changed."}</p>
    ${[...c.rows].reverse().map((r) => html`<div class="alert" key=${r.id}><span class=${`dot ${SAID[r.choice][0]}`}><${Icon} n=${r.choice === "given" ? "check" : "x"} s=${18} /></span><span class="grow"><b>${own(`${tr(NAME[r.purpose] || r.purpose)}: ${tr(SAID[r.choice][1])}`)}</b><small>${own([`${tr(date(r.at))}, ${clock(r.at)}`, r.device, r.lang.toUpperCase(), `v${r.version}`].filter(Boolean).join(" · "))}</small></span></div>`)}`;
}
const erase = (u) => sheet("Delete data", (close) => html`<${Erase} u=${u} close=${close} />`);
function Erase({ u, close }) {
  const [what, setWhat] = useState("records"), [keep, setKeep] = useState(true), [at, setAt] = useState("later"), [why, setWhy] = useState(""), [word, setWord] = useState("");
  const account = what === "account", now = at === "now";
  return html`<${Form} act="Delete" danger send=${async () => {
    const text = reason(why);
    if (word.trim().toUpperCase() !== "DELETE") throw new Error("Write DELETE to confirm.");
    const r = await change("POST", `users/${u.id}/delete`, { what, keep_vehicles: keep, now, reason: text }, { loud: true, done: "Deleted" });
    close();
    if (r?.gone) go("/studio/people");
  }}><p class="muted gap">${own(u.name || u.email)}</p>
    <${Select} label="What" wide value=${what} set=${setWhat} of=${[["records", "Only the records, the account stays"], ["account", "The whole account with everything in it"]]} />
    ${!account && html`<${Switch} label="Keep the vehicles" text="With their papers, people and meter" on=${keep} set=${setKeep} />`}
    <${Select} label="When" wide value=${at} set=${setAt} of=${[["later", "Gone after 7 days, until then it can come back"], ["now", "For good at once"]]} />
    <${Input} label="Why" wide value=${why} set=${setWhy} /><${Input} label="Write DELETE to confirm" wide value=${word} set=${setWord} /><//>`;
}
export const STATE = { paid: ["good", "Paid"], failed: ["bad", "Did not go through"], waiting: ["", "Waiting"] };
export function Pay({ x, who }) {
  const left = x.amount_paise - (x.refunded_paise || 0), [tone, name] = STATE[x.status] || ["", x.status], check = x.kind === "auth" && x.amount_paise <= 100;
  const back = () => askFor("Give money back", { label: "Rupees", unit: "₹", start: String(left / 100), text: `It goes back to the account it came from. At most ${rs(left)}.`, act: "Continue", read: (v) => { const n = rupees(v); if (n < 1 || n > left) throw new Error(`At most ${rs(left)}.`); return n; } }).then((n) => n && askFor(`Give back ${rs(n)}?`, { label: "Why", act: "Give back", danger: true, read: reason, send: (r) => change("POST", `payments/${x.id}/refund`, { amount_paise: n, reason: r, once: crypto.randomUUID() }, { loud: true, done: "On its way." }) }));
  return html`<div class="alert"><span class=${`dot ${tone === "good" ? "ok" : tone}`}><${Icon} n=${x.status === "paid" ? "check" : x.status === "failed" ? "x" : "clock"} s=${18} /></span><span class="grow"><b>${who ? own([x.first_name, x.surname].filter(Boolean).join(" ") || x.email || "—") : check ? "Check of the UPI account, given back" : name}</b>
      <small>${[who && name, x.plan_id && PLAN[x.plan_id], date(x.paid_at || x.due_at || x.created_at), x.receipt_no && `No. ${x.receipt_no}`, x.failure && own(x.failure), x.mode === "sandbox" && "Test", x.refunded_paise > 0 && !check && `${rs(x.refunded_paise)} given back`].filter(Boolean).join(" · ")}</small></span>
    <span class="end"><b>${rs(x.amount_paise)}</b></span>${x.status === "paid" && left > 0 && !check && html`<${Button} onClick=${back}>Give back<//>`}</div>`;
}
const gift = (u) => sheet("Give a plan for free", (close) => html`<${Gift} u=${u} close=${close} />`);
function Gift({ u, close }) {
  const [plan, setPlan] = useState("premium"), [days, setDays] = useState("30"), [why, setWhy] = useState("");
  const n = Number(days), until = Number.isInteger(n) && n > 0 && n < 3661 ? date(addDays(today(), n)) : null;
  return html`<${Form} act="Give" send=${async () => { await change("POST", `users/${u.id}/gift`, { plan_id: plan, days: whole(days, { least: 1, most: 3660 }), reason: reason(why) }, { loud: true }); close(); }}><${Select} label="Plan" value=${plan} set=${setPlan} of=${["basic", "plus", "premium"].map((x) => [x, PLAN[x]])} /><${Input} label="Days" value=${days} set=${setDays} inputmode="numeric" hint=${until ? `Until ${until}` : ""} /><${Input} label="Why" wide value=${why} set=${setWhy} /><//>`;
}
const days = (u) => sheet("Add days", (close) => html`<${Days} u=${u} close=${close} />`);
function Days({ u, close }) {
  const [n, setN] = useState("7"), [why, setWhy] = useState("");
  return html`<${Form} act="Add days" send=${async () => { await change("POST", `users/${u.id}/extend`, { subscription_id: u.plan.id, days: whole(n, { least: 1, most: 3660 }), reason: reason(why) }, { loud: true }); close(); }}><${Input} label="Days" value=${n} set=${setN} inputmode="numeric" /><${Input} label="Why" wide value=${why} set=${setWhy} /><//>`;
}
