// Signing in: with Google, or with a code by email.
import { app, call, html, own, useEffect, useRef, useState } from "./core.js";
import { Button, Form, Input } from "./ui.js";
import { useFilm } from "./film.js";
import { askGoogle } from "./google.js";
export default function Login({ done, languages: Languages }) {
  const [email, setEmail] = useState(""), [sent, setSent] = useState(false), [code, setCode] = useState(""), [wrong, setWrong] = useState(""), at = useRef(), [film, lit, skip] = useFilm();
  const take = (r) => (r.new_user ? setWrong("There is no My Bike account with this address.") : done(r.user));
  useEffect(() => { if (app.google && !sent) askGoogle(at.current, async (id_token) => { try { take(await call("POST", "/api/auth/google", { id_token })); } catch (e) { setWrong(e.message); } }, "outline"); }, [app.google, sent]);
  return html`<div class=${`login ${lit ? "lit" : ""}`} data-theme="light">${film}${skip}<main class="box" inert=${!lit}><header><img src="/w/icon.webp" alt="" width="60" height="60" /><${Languages} /></header>
    <h1>${sent ? "Enter the code" : "My Bike Studio"}</h1><p class="muted">${sent ? `We sent 6 digits to ${own(email)}. They work for 10 minutes.` : "People, plans, payments, costs and keys of My Bike. Sign in with the Google account that owns it."}</p>
    ${!sent && html`<div class="gbtn" ref=${at} />${app.google && html`<div class="or"><span>or</span></div>`}`}${wrong && html`<p class="wrong" role="alert">${wrong}</p>`}
    ${sent ? html`<${Form} key="code" act="Sign in" send=${async () => take(await call("POST", "/api/auth/code/verify", { email, code }))} extra=${html`<${Button} onClick=${() => { setSent(false); setCode(""); }}>Other address<//>`}><${Input} label="Code" value=${code} set=${(v) => setCode(v.replace(/\D/g, "").slice(0, 6))} inputmode="numeric" autocomplete="one-time-code" autofocus class="code" wide /><//>`
      : html`<${Form} key="mail" act="Email me a code" send=${async () => { setWrong(""); await call("POST", "/api/auth/code", { email }); setSent(true); }}><${Input} label="Email" type="email" value=${email} set=${setEmail} autocomplete="email" placeholder="name@example.com" wide /><//>`}
    </main></div>`;
}
