// The opening of the Studio: a wheel becomes the pin of My Bike, the pin opens on a town, and a bike
// rides to it. Whoever has to sign in gets the whole ride, the name and then the form, and the town
// goes on living behind it. Whoever is in gets the short one, and the pin opens on the page.
import { html, tr, useEffect, useState } from "./core.js";
import { FULL, make, OPENS, paint, reveal, SHORT } from "./city.js";

const wide = matchMedia("(min-width: 901px), (min-width: 640px) and (min-aspect-ratio: 3/2)"), calm = matchMedia("(prefers-reduced-motion: reduce)");
/** canvas, what is being shown, seconds into it, how long the wheel has waited, the opening of the pin. */
let c = null, g, plan = null, now = 0, held = 0, open = -1, next = 0, last = 0, w = 0, h = 0, dpr = 1;
const heard = new Set();

function show() {
  g.setTransform(dpr, 0, 0, dpr, 0, 0);
  const pin = paint(g, now, w, h, !wide.matches, plan || FULL, held);
  if (open >= 0) reveal(g, pin, open / OPENS, w, h);
}
function size() {
  w = innerWidth; h = innerHeight; dpr = Math.min(2, devicePixelRatio || 1);
  c.width = Math.round(w * dpr); c.height = Math.round(h * dpr); last = 0;
  if (calm.matches) show();
}
function turn(ms) {
  next = requestAnimationFrame(turn);
  // Behind the form half as many pictures are enough.
  if (last && open < 0 && now > FULL.end && ms - last < 30) return;
  // A page that stood still for a while goes on where it was.
  const step = last ? Math.min(0.1, (ms - last) / 1000) : 0;
  last = ms;
  // Until it is known who is there, the wheel goes on turning.
  if (!plan && now + step > SHORT.ride - 0.2) held += step; else now += step;
  if (open >= 0 || (plan && now >= plan.out)) open = Math.max(0, open) + step;
  if (open >= OPENS) return end();
  show();
  heard.forEach((f) => f());
}
function end() {
  cancelAnimationFrame(next);
  removeEventListener("resize", size); removeEventListener("keydown", key);
  c?.remove(); c = null; open = -1;
}
const key = (e) => { if (plan === SHORT && !e.metaKey && !e.ctrlKey && !e.altKey) end(); };
function begin() {
  if (c) return;
  c = Object.assign(document.createElement("canvas"), { className: "town" }); g = c.getContext("2d");
  c.setAttribute("aria-hidden", "true");
  c.onclick = () => (plan === SHORT ? end() : skip());
  document.body.append(c); make(); size();
  addEventListener("resize", size); addEventListener("keydown", key);
  if (calm.matches) document.fonts?.ready.then(() => c && show()); else next = requestAnimationFrame(turn);
}
const lit = () => calm.matches || (plan === FULL && now >= FULL.lit), skip = () => { if (plan === FULL && now < FULL.lit) now = FULL.end; heard.forEach((f) => f()); };

/** Starts the opening, before it is known who is there. Not again when a page of this tab is loaded anew. */
export function opening() { if (!calm.matches && !sessionStorage.getItem("mb_opened")) begin(); }
/** Now it is known: someone who is in, or, with false, nobody. */
export function known(someone) {
  if (!someone) return;
  sessionStorage.setItem("mb_opened", "1");
  if (c) plan = SHORT;
}
/** Signed in: the pin on the map opens on the Studio. */
export function enter() { sessionStorage.setItem("mb_opened", "1"); if (!c) return; if (calm.matches) end(); else open = 0; }
/** Nothing to show, such as without a connection. */
export const close = end;

/** For the sign-in page: whether the form may be seen, and the button that skips to it. */
export function useFilm() {
  const [seen, setSeen] = useState(lit);
  useEffect(() => {
    if (!c) now = sessionStorage.getItem("mb_opened") ? FULL.end : now;
    plan = FULL;
    if (calm.matches) now = FULL.end;
    begin();
    const look = () => lit() && setSeen(true), press = (e) => { if (!lit() && !e.metaKey && !e.ctrlKey && !e.altKey) skip(); };
    look(); heard.add(look); addEventListener("keydown", press);
    return () => { heard.delete(look); removeEventListener("keydown", press); };
  }, []);
  return [seen, html`${!seen && html`<button class="nofilm" type="button" onClick=${skip}>${tr("Skip")}</button>`}`];
}
