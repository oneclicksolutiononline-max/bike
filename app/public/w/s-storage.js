// How much room everything takes, whose it is, and files that nothing uses.
import { call, date, html, Icon, news, own, rs, today, useGet, useState } from "./core.js";
import { ask, Button, Loaded, Panel, say } from "./ui.js";
import { Bars } from "./charts.js";
import { bytes, change, Facts, Head, Sums } from "./s-common.js";
const KIND = { bike: "Bike photos", bill: "Bills", maintenance: "Bills", fuel: "Bills", expense: "Bills", document: "Documents", profile: "Profile photos", meter: "Meter photos", routes: "Routes", gps_points: "Routes" }, WHY = { no_account: "Its account is gone", never_saved: "Sent, but never saved", unused: "No entry uses it" };
export default function Storage() {
  const of = useGet("/api/admin/storage"), [chosen, setChosen] = useState([]), [busy, setBusy] = useState("");
  const scan = async () => {
    setBusy("Looking");
    try { let cursor, seen = 0; do { const r = await call("POST", "/api/admin/strays/scan", { cursor }); cursor = r.cursor; seen += r.looked_at; setBusy(seen ? `${seen} files looked at` : "Looking"); } while (cursor); news(); say("Up to date."); } catch (e) { say(e.message, { bad: true }); }
    setBusy("");
  };
  const remove = async () => { if (!(await ask(`Remove ${chosen.length} files?`, "They cannot be brought back.", "Remove", { danger: true }))) return; if (await change("POST", "strays/delete", { keys: chosen.slice(0, 200) }, { done: "Removed." })) setChosen([]); };
  return html`<div class="page"><${Head} title="Storage" /><${Loaded} of=${of}>${(d) => {
    const t = d.total, all = t.db_bytes + t.media_bytes + t.d1_bytes, m = `${today().slice(0, 7)}-01`, first = d.days.find((x) => x.day >= m), grown = first ? t.db_bytes + t.media_bytes - first.db_bytes - first.media_bytes : 0, months = [...Map.groupBy(d.days, (x) => x.day.slice(0, 7))].map(([k, v]) => v.at(-1)), few = d.days.length <= 62;
    const kinds = Object.entries(Object.entries(d.kinds).reduce((o, [k, n]) => { const x = KIND[k] || "Other files"; o[x] = (o[x] || 0) + n; return o; }, {})).sort((a, b) => b[1] - a[1]);
    const room = (name, used, mb) => html`<div class="share" key=${name}><span>${name}</span><b>${`${bytes(used)} / ${bytes(mb * 1e6)}`}</b><i class=${used > mb * 1e6 ? "over" : "s2"} style=${{ width: `${Math.max(1, Math.min(100, (used / (mb * 1e6)) * 100))}%` }} /></div>`;
    return html`<${Sums} of=${[["Everything together", bytes(all)], ["This month", `${grown < 0 ? "−" : "+"}${bytes(Math.abs(grown))}`], ["Files", t.files.toLocaleString("en-IN")], ["Cost this month, estimated", rs(d.month_estimate_paise)]]} />
      <div class="cols"><div><${Panel} title="Growth"><${Bars} rows=${(few ? d.days : months).map((x) => ({ at: few ? x.day : x.day.slice(0, 7), month: !few, v: [x.db_bytes, x.media_bytes] }))} of=${["Records", "Photos and papers"]} tones=${["s2", "s1"]} scale=${1e6} unit=" MB" say=${bytes} /><//>
          <${Panel} title="Files that nothing uses" more=${html`<${Button} busy=${!!busy} icon="search" onClick=${scan}>${busy || "Look for them"}<//>`}><p class="muted gap">Nothing is removed by itself. Before a file is removed the server looks once more whether an entry uses it.</p>${d.strays.map((s) => html`<label class="alert" key=${s.key}><input type="checkbox" class="tick" checked=${chosen.includes(s.key)} onChange=${(e) => setChosen(e.target.checked ? [...chosen, s.key] : chosen.filter((k) => k !== s.key))} /><span class="grow"><b>${WHY[s.why] || WHY.unused}</b><small>${`${bytes(s.size_bytes)} · ${date(s.uploaded_at)}`}</small></span></label>`)}
            ${d.strays.length > 0 && html`<div class="acts"><${Button} onClick=${() => setChosen(chosen.length === d.strays.length ? [] : d.strays.map((s) => s.key))}>${chosen.length === d.strays.length ? "Choose none" : "Choose all"}<//><${Button} kind="danger" icon="trash" disabled=${!chosen.length} onClick=${remove}>${`Remove ${chosen.length} files`}<//></div>`}<//></div>
        <aside><${Panel} title="Where it is"><p class="muted gap">The free room is for everything on the same Cloudflare account.</p>${room("Records of everyone", t.db_bytes, d.included_mb["cf.do.storage"])}${room("Photos, papers and GPS", t.media_bytes, d.included_mb["cf.r2.storage"])}${room("Accounts and payments", t.d1_bytes, d.included_mb["cf.d1.storage"])}<//>
          <${Panel} title="What it is"><${Facts} of=${kinds.map(([k, n]) => [k, bytes(n)])} /><//>
          <${Panel} title="By person">${d.people.slice(0, 12).map((p) => html`<a class="row" key=${p.id} href=${`/studio/people/${p.id}`}><span class="grow"><b>${own(p.name || "—")}</b></span><span class="end"><b>${bytes(p.db_bytes + p.media_bytes)}</b></span><${Icon} n="chevron" s=${16} c="go" /></a>`)}<//></aside></div>`;
  }}<//></div>`;
}
