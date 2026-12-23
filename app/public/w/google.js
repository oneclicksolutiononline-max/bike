// Google's own button. It gives a proof of who someone is; the server checks it.
import { app, lang } from "./core.js";
let ready = null;
const script = () => (ready ??= new Promise((ok, no) => {
  const s = Object.assign(document.createElement("script"), { src: "https://accounts.google.com/gsi/client", async: true, onload: ok, onerror: () => { ready = null; no(new Error("Google could not be reached.")); } });
  document.head.append(s);
}));
export async function askGoogle(at, done, look) {
  try {
    await script();
    google.accounts.id.initialize({ client_id: app.google, callback: (r) => done(r.credential), ux_mode: "popup", itp_support: true });
    at.replaceChildren();
    // The empty place is not drawn yet, so the room is that of the column it stands in.
    const col = getComputedStyle(at.parentElement), room = at.clientWidth || at.parentElement.clientWidth - parseFloat(col.paddingLeft) - parseFloat(col.paddingRight);
    google.accounts.id.renderButton(at, { theme: look || (document.documentElement.dataset.theme === "dark" ? "filled_black" : "outline"), size: "large", shape: "pill", width: Math.min(400, Math.floor(room)), text: "continue_with", locale: lang });
    return true;
  } catch { return false; }
}
