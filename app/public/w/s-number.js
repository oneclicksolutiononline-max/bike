// Mobile numbers checked by a message from the person's own SIM: which number they write to, and
// the key for the phone that has it.
import { clock, date, html, Icon, own, useGet } from "./core.js";
import { ask, Button, Loaded, Panel, say, sheet, Switch } from "./ui.js";
import { askFor, change, Edit, SERVER } from "./s-common.js";

const copy = async (t) => { try { await navigator.clipboard.writeText(t); say("Copied"); } catch { say("Copying did not work.", { bad: true }); } };
const Copyable = ({ title, text }) => html`<p class="gap"><b>${title}</b></p><pre>${own(text)}</pre><${Button} icon="copy" onClick=${() => copy(text)}>Copy<//>`;

export function Numbers() {
  const of = useGet("/api/admin/number");
  const key = async (had) => {
    if (had && !(await ask("Make a new key?", "The old one stops working at once.", "Make a new key", { danger: true }))) return;
    const r = await change("POST", "number/key", {}, { done: null });
    if (r) sheet("Key for the phone", () => html`<p class="muted">Shown only now. In MacroDroid make a macro. Trigger: SMS Received, any number, content contains MYBIKE. Action: HTTP Request, POST, to this address, content type application/json, with this text.</p>
      <${Copyable} title="Address" text=${`${SERVER}/api/number/heard`} /><${Copyable} title="Text to send" text=${`{"key":"${r.key}","from":"{sms_number}","text":"{sms_message}"}`} />
      <p class="muted gap">Do not leave out "contains MYBIKE": without it every message of that phone would be sent, also codes of your bank.</p>`);
  };
  return html`<${Panel} title="Check mobile numbers"><p class="muted gap">A new user sends one message from their own SIM to your number, as in UPI apps. Then there is one free trial for each number. It costs you nothing.</p>
    <${Loaded} of=${of}>${(d) => html`<${Edit} title="Your number that gets the messages" text="Everyone who checks a number sees it" value=${d.to ? own(`+91 ${d.to}`) : "Not set"} onClick=${() => askFor("Your number that gets the messages", { label: "10 digits", start: d.to || "", read: (v) => (/^\d{10}$/.test(v.replace(/\D/g, "").slice(-10)) ? v : null), send: (to) => change("PUT", "number", { to }, { loud: true }) })} />
      <${Switch} label="Switched on" on=${d.on} set=${(on) => change("PUT", "number", { on })} />
      <p class="svcs"><${Icon} n=${d.heard_at ? "check" : "x"} s=${16} />${d.heard_at ? `Last heard ${date(d.heard_at)}, ${clock(d.heard_at)}` : "The phone has not been heard yet"}</p>
      <p class="muted tiny0">${`${d.proven} numbers checked`}</p>
      <div class="acts start"><${Button} kind=${d.has_key ? "" : "main"} icon="key" onClick=${() => key(d.has_key)}>${d.has_key ? "New key" : "Make a key"}<//></div>`}<//><//>`;
}
