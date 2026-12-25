// Mobile numbers checked over WhatsApp: which number people write to, and what Meta has to know.
import { clock, date, html, Icon, own, useGet } from "./core.js";
import { Button, Loaded, Panel, say, Switch } from "./ui.js";
import { askFor, change, Edit, SERVER } from "./s-common.js";

const copy = async (t) => { try { await navigator.clipboard.writeText(t); say("Copied"); } catch { say("Copying did not work.", { bad: true }); } };
const Copyable = ({ title, text }) => html`<p class="gap"><b>${title}</b></p><pre>${own(text)}</pre><${Button} icon="copy" onClick=${() => copy(text)}>Copy<//>`;

export function Numbers() {
  const of = useGet("/api/admin/number");
  return html`<${Panel} title="Check mobile numbers"><p class="muted gap">A new user sends one WhatsApp message with a code to your number, and WhatsApp says who sent it. Then there is one free trial for each number. Receiving costs nothing.</p>
    <${Loaded} of=${of}>${(d) => html`<${Edit} title="Your WhatsApp Business number" text="Everyone who checks a number sees it" value=${d.to ? own(`+91 ${d.to}`) : "Not set"} onClick=${() => askFor("Your WhatsApp Business number", { label: "10 digits", start: d.to || "", send: (to) => change("PUT", "number", { to }, { loud: true }) })} />
      <${Switch} label="Switched on" on=${d.on} set=${(on) => change("PUT", "number", { on })} />
      <p class="svcs"><${Icon} n=${d.has_key ? "check" : "x"} s=${16} />${d.has_key ? "The WhatsApp key is there" : "Add the WhatsApp key above first"}</p>
      <p class="svcs"><${Icon} n=${d.heard_at ? "check" : "x"} s=${16} />${d.heard_at ? `Last message ${date(d.heard_at)}, ${clock(d.heard_at)}` : "No message has arrived yet"}</p>
      <p class="muted tiny0">${`${d.proven} numbers checked`}</p>
      <p class="muted gap">At developers.facebook.com, open your app: WhatsApp, Configuration, Webhook. Enter both there and subscribe to "messages".</p>
      <${Copyable} title="Callback URL" text=${`${SERVER}/api/whatsapp`} /><${Copyable} title="Verify token" text=${d.verify} />`}<//><//>`;
}
