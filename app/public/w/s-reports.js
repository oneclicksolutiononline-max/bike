// What people wrote, in the app or on the website, and where the app broke.
import { call, clock, date, html, Icon, news, own, tr, useGet, useState } from "./core.js";
import { Area, Button, Chips, Empty, Form, Loaded, Panel, say, sheet } from "./ui.js";
import { Head, Mark, Pager } from "./s-common.js";

const KIND = { problem: ["bad", "Problem"], idea: ["good", "Idea"], other: ["", "Other"], web: ["ink", "From the website"] };
const FAULT = { dart: "Something did not work", android: "The app closed", native: "The app closed", stuck: "The app hung" };
/** Nothing here changes money or someone's records, so it does not ask for the Google account again. */
const send = async (path, body, done) => {
  try { await call("POST", `/api/admin/${path}`, body); news(); if (done) say(done); return true; } catch (e) { say(e.message, { bad: true }); return false; }
};

export default function Reports() {
  const [at, setAt] = useState("open"), [page, setPage] = useState(0), waiting = useGet("/api/admin/health").data?.waiting;
  const of = useGet(at === "faults" ? "/api/admin/faults" : `/api/admin/reports?state=${at}&page=${page}`);
  const count = (n) => (n > 0 ? ` (${n})` : "");
  return html`<div class="page narrow"><${Head} title="What people write" text="Problems, wishes and faults of the app." />
    <${Chips} of=${[["open", own(tr("Open") + count(waiting?.reports))], ["closed", "Done"], ["faults", own(tr("Faults") + count(waiting?.faults))]]} at=${at} pick=${(x) => { setAt(x); setPage(0); }} />
    <${Loaded} of=${of}>${(d) => (at === "faults"
      ? d.faults.length ? d.faults.map((f) => html`<${Fault} key=${f.id} f=${f} />`) : html`<${Panel}><${Empty} icon="check" title="No faults" text="When the app breaks on someone's phone, it says here what broke." /><//>`
      : d.reports.length ? html`${d.reports.map((r) => html`<${One} key=${r.id} r=${r} />`)}<${Pager} page=${page} more=${d.more} set=${setPage} />`
        : html`<${Panel}><${Empty} icon="mail" title="Nobody has written" text="What people write in the app or on the website shows up here." /><//>`)}<//></div>`;
}

function One({ r }) {
  const [tone, name] = KIND[r.kind] || KIND.other;
  return html`<${Panel} class="wrote"><div class="wrote-top"><${Mark} tone=${tone}>${name}<//><span class="muted">${own([`${tr(date(r.created_at))}, ${clock(r.created_at)}`, r.app_version && `My Bike ${r.app_version}`, r.device].filter(Boolean).join(" · "))}</span></div>
    <p class="said">${own(r.text)}</p>
    ${r.photos > 0 && html`<div class="shots">${Array.from({ length: r.photos }, (_, i) => html`<a key=${i} href=${`/api/admin/reports/${r.id}/photo/${i}`} target="_blank" rel="noopener"><img src=${`/api/admin/reports/${r.id}/photo/${i}`} alt="" loading="lazy" /></a>`)}</div>`}
    ${r.answer && html`<div class="answer"><b>Your answer</b><p>${own(r.answer)}</p></div>`}
    <p>${r.user_id ? html`<a class="more" href=${`/studio/people/${r.user_id}`}>${own(r.name || r.user_id)}</a>` : html`<span class="muted">${own(r.email)}</span>`}</p>
    <div class="acts start">${r.user_id ? html`<${Button} kind=${r.answer ? "" : "main"} icon="send" onClick=${() => answer(r)}>${r.answer ? "Change the answer" : "Answer"}<//>` : html`<a class="btn main" href=${`mailto:${r.email}?subject=My%20Bike`}><${Icon} n="mail" s=${18} />Answer by email</a>`}
      ${r.closed_at ? html`<${Button} icon="undo" onClick=${() => send(`reports/${r.id}/close`, { open: true })}>Open it again<//>` : html`<${Button} icon="check" onClick=${() => send(`reports/${r.id}/close`, {}, "Done")}>This is done<//>`}</div><//>`;
}
const answer = (r) => sheet("Answer", (close) => html`<${Reply} r=${r} close=${close} />`);
function Reply({ r, close }) {
  const [text, set] = useState(r.answer || "");
  return html`<p class="said gap">${own(r.text)}</p><${Form} act="Send" send=${async () => { if (!text.trim()) throw new Error("Write an answer."); await call("POST", `/api/admin/reports/${r.id}/answer`, { text }); news(); say("Sent"); close(); }}><${Area} label="Your answer" hint="They see it in the app, with a message on their phone." value=${text} set=${set} rows="5" maxlength="2000" /><//>`;
}

function Fault({ f }) {
  return html`<${Panel} class="wrote"><div class="wrote-top"><${Mark} tone="bad">${FAULT[f.kind] || f.kind}<//><span class="muted">${own([tr(`${f.n} times`), `My Bike ${f.version}`, f.device, f.android && `Android ${f.android}`].filter(Boolean).join(" · "))}</span></div>
    <p class="said">${own(f.error)}</p><p class="muted">${`First on ${date(f.first_at)}, last on ${date(f.last_at)}`}</p>
    ${f.stack && html`<details class="did"><summary><span class="grow">For whoever repairs it</span><${Icon} n="down" s=${16} /></summary><pre>${own(f.stack)}</pre></details>`}
    <div class="acts start"><${Button} icon="check" onClick=${() => send(`faults/${encodeURIComponent(f.id)}/close`, {}, "Done")}>This is done<//></div><//>`;
}
