// The opening of the sign-in page: the machine in a bright hall, its lamp comes on, and the form follows.
import { html, tr, useEffect, useRef, useState } from "./core.js";

/** Seconds into the film at which the light has reached the place of the form. */
const LIT = 5.45;
/** Whoever waits longer than this for the film has a slow line, and gets the last picture. */
const PATIENCE = 3000;
const wide = matchMedia("(min-width: 901px), (min-width: 640px) and (min-aspect-ratio: 3/2)");
/** Once for each time the page is opened: not again after signing out or choosing a language. */
let seen = false;
const calm = () => seen || matchMedia("(prefers-reduced-motion: reduce)").matches || navigator.connection?.saveData || /2g/.test(navigator.connection?.effectiveType || "");

/** Draws the film and says when the form may be seen: [film, lit, skipping]. */
export function useFilm() {
  const at = useRef(), [lit, setLit] = useState(calm), [still, setStill] = useState(calm), [tall, setTall] = useState(!wide.matches);
  const show = () => { seen = true; setLit(true); }, skip = () => { show(); setStill(true); };
  useEffect(() => { const turn = () => setTall(!wide.matches); wide.addEventListener("change", turn); return () => wide.removeEventListener("change", turn); }, []);
  useEffect(() => {
    if (still) return;
    const v = at.current, late = setTimeout(() => { if (!(v.currentTime > 0)) skip(); }, PATIENCE);
    // Set here as well: only a silent film may start by itself.
    v.muted = true;
    v.play().catch(skip);
    const key = (e) => { if (!lit && !e.metaKey && !e.ctrlKey && !e.altKey) skip(); };
    addEventListener("keydown", key);
    return () => { clearTimeout(late); removeEventListener("keydown", key); };
  }, [still, tall]);
  const name = tall ? "tall" : "wide";
  const film = html`<div class="film" aria-hidden="true" onClick=${lit ? null : skip}>
    <img src=${`/w/film-${name}.webp`} alt="" class=${still ? "" : "under"} />
    ${!still && html`<video key=${name} ref=${at} muted playsinline autoplay preload="auto" disablepictureinpicture tabindex="-1"
      onTimeUpdate=${(e) => e.target.currentTime >= LIT && show()} onEnded=${show}><source src=${`/w/film-${name}.webm`} type="video/webm" /><source src=${`/w/film-${name}.mp4`} type="video/mp4" onError=${skip} /></video>`}<i /></div>`;
  return [film, lit, html`${!lit && html`<button class="nofilm" type="button" onClick=${skip}>${tr("Skip")}</button>`}`];
}
