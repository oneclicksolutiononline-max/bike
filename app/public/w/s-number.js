// Mobile numbers, shown by the phone's own SIM and taken with one tap in the app.
import { html, useGet } from "./core.js";
import { Loaded, Panel, Switch } from "./ui.js";
import { change } from "./s-common.js";

export function Numbers() {
  const of = useGet("/api/admin/number");
  return html`<${Panel} title="Check mobile numbers"><p class="muted gap">The phone shows the number of its own SIM, and a new user takes it with one tap. Then there is one free trial for each number. No SMS, no code, no cost.</p>
    <${Loaded} of=${of}>${(d) => html`<${Switch} label="Switched on" on=${d.on} set=${(on) => change("PUT", "number", { on })} /><p class="muted tiny0">${`${d.proven} numbers checked`}</p>`}<//><//>`;
}
