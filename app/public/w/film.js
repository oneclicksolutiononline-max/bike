// The opening of the sign-in page: a wheel becomes the pin of My Bike, the pin opens on a town, a bike
// rides to it, and the form follows. The town goes on living behind the form.
import { html, tr, useEffect, useRef, useState } from "./core.js";
import { END, LIT, make, paint } from "./city.js";

const wide = matchMedia("(min-width: 901px), (min-width: 640px) and (min-aspect-ratio: 3/2)"), calm = matchMedia("(prefers-reduced-motion: reduce)");
/** Seconds since the page was opened. Kept here, so that nothing starts again for another language. */
let now = 0;

/** Draws the town and says when the form may be seen: [town, lit, skipping]. */
export function useFilm() {
  const at = useRef(), [lit, setLit] = useState(() => calm.matches || now >= LIT);
  const skip = () => { if (now < LIT) now = END; setLit(true); };
  useEffect(() => {
    if (lit) return;
    const key = (e) => { if (!e.metaKey && !e.ctrlKey && !e.altKey) skip(); };
    addEventListener("keydown", key);
    return () => removeEventListener("keydown", key);
  }, [lit]);
  useEffect(() => {
    const c = at.current, g = c.getContext("2d");
    let next = 0, last = 0, w = 0, h = 0, dpr = 1;
    const size = () => {
      w = innerWidth; h = innerHeight; dpr = Math.min(2, devicePixelRatio || 1);
      c.width = Math.round(w * dpr); c.height = Math.round(h * dpr); last = 0;
      if (calm.matches) show();
    };
    const show = () => { g.setTransform(dpr, 0, 0, dpr, 0, 0); paint(g, now, w, h, !wide.matches); };
    const turn = (ms) => {
      next = requestAnimationFrame(turn);
      // Behind the form half as many pictures are enough.
      if (last && now > END && ms - last < 30) return;
      // A page that stood still for a while goes on where it was.
      now += last ? Math.min(0.1, (ms - last) / 1000) : 0;
      last = ms;
      show();
      if (now >= LIT) setLit(true);
    };
    make();
    if (calm.matches) now = Math.max(now, END);
    size();
    addEventListener("resize", size);
    if (calm.matches) document.fonts?.ready.then(show); else next = requestAnimationFrame(turn);
    return () => { cancelAnimationFrame(next); removeEventListener("resize", size); };
  }, []);
  return [html`<canvas class="town" ref=${at} aria-hidden="true" onClick=${lit ? null : skip} />`, lit, html`${!lit && html`<button class="nofilm" type="button" onClick=${skip}>${tr("Skip")}</button>`}`];
}
