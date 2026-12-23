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
    google.accounts.id.renderButton(at, { theme: look || (document.documentElement.dataset.theme === "dark" ? "filled_black" : "outline"), size: "large", shape: "pill", width: Math.min(360, at.clientWidth || 320), text: "continue_with", locale: lang });
    return true;
  } catch { return false; }
}
