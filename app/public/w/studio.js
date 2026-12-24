// My Bike Studio: where the one who runs My Bike sees and steers all of it. The server lets only
// the Super Admin at these addresses; this file only decides what is drawn.
import { app, ApiError, call, forget, go, h, html, hush, Icon, LANGUAGES, lang, listen, media, news, own, paint, render, setLang, useApp, useEffect, useGet, useState } from "./core.js";
import { Button, Empty, IconButton, Wait } from "./ui.js";
import { close, enter, known, opening } from "./film.js";
import Login from "./p-login.js";

const PAGES = [
  [/^\/studio\/?$/, "home"], [/^\/studio\/people$/, "people"], [/^\/studio\/people\/([^/]+)$/, "people", "Person"], [/^\/studio\/reports$/, "reports"], [/^\/studio\/plans$/, "plans"], [/^\/studio\/opens$/, "plans", "Opens"], [/^\/studio\/payments$/, "payments"],
  [/^\/studio\/money$/, "money"], [/^\/studio\/bills$/, "bills"], [/^\/studio\/limits$/, "limits"], [/^\/studio\/storage$/, "storage"], [/^\/studio\/keys$/, "keys"], [/^\/studio\/app$/, "system"], [/^\/studio\/health$/, "system", "Health"], [/^\/studio\/record$/, "system", "Record"], [/^\/studio\/you$/, "system", "You"],
];
const WAYS = [
  ["", [["/studio", "home", "Dashboard"], ["/studio/people", "users", "People"], ["/studio/reports", "mail", "What people write"]]],
  ["Sale", [["/studio/plans", "crown", "Plans and prices"], ["/studio/opens", "flag", "What each plan opens"], ["/studio/payments", "card", "Payments"]]],
  ["Money", [["/studio/money", "reports", "Income and costs"], ["/studio/bills", "receipt", "Costs and bills"], ["/studio/limits", "shield", "Limits and warnings"]]],
  ["Behind the scenes", [["/studio/keys", "key", "API keys"], ["/studio/storage", "database", "Storage"], ["/studio/app", "phone", "App and downloads"], ["/studio/health", "heart", "Health"], ["/studio/record", "history", "What was done here"]]],
];
const isAt = (to) => (to === "/studio" ? /^\/studio\/?$/.test(location.pathname) : location.pathname.startsWith(to));
const loaded = {};
function Page() {
  const [, draw] = useState(0), at = location.pathname, hit = PAGES.map(([re, file, name]) => ({ m: re.exec(at), file, name })).find((x) => x.m), mod = hit && loaded[hit.file];
  useEffect(() => {
    if (!hit || mod) return;
    import(`./s-${hit.file}.js`).then((m) => { loaded[hit.file] = m; }, () => { loaded[hit.file] = { default: Away }; }).then(() => draw((n) => n + 1));
  }, [hit?.file]);
  if (!hit) return html`<${Empty} icon="flag" title="This page is not here"><${Button} kind="main" onClick=${() => go("/studio")}>Dashboard<//><//>`;
  if (!mod) return html`<${Wait} />`;
  return h(hit.name && mod[hit.name] ? mod[hit.name] : mod.default, { key: at, id: hit.m[1] && decodeURIComponent(hit.m[1]) });
}
const Away = () => html`<${Empty} icon="warn" title="No internet connection."><${Button} onClick=${() => location.reload()}>Try again<//><//>`;

function Frame() {
  const a = useApp(), [open, setOpen] = useState(false), u = a.user, name = [u.first_name, u.surname].filter(Boolean).join(" ") || u.email, at = location.pathname;
  const waiting = useGet("/api/admin/health").data?.waiting;
  useEffect(() => { setOpen(false); }, [at]);
  useEffect(() => {
    const key = (e) => { if (e.key === "/" && !e.target.closest?.("input, textarea, select, [role=dialog]")) { e.preventDefault(); go("/studio/people"); setTimeout(() => document.querySelector("#find")?.focus(), 250); } };
    addEventListener("keydown", key);
    return () => removeEventListener("keydown", key);
  }, []);
  const badge = { "/studio/reports": (waiting?.reports || 0) + (waiting?.faults || 0), "/studio/payments": (waiting?.payments || 0) + (waiting?.refunds || 0) };
  const link = ([to, icon, text]) => html`<a key=${to} href=${to} class=${isAt(to) ? "on" : ""} aria-current=${isAt(to) ? "page" : undefined}><${Icon} n=${icon} /><span>${text}</span>${badge[to] > 0 && html`<em>${badge[to]}</em>`}</a>`;
  return html`<div class="frame"><a class="skip" href="#page">Go to the page</a>
    <nav class=${`side ${open ? "open" : ""}`} aria-label="Pages"><a class="brand" href="/studio"><img src="/w/icon.webp" alt="" width="38" height="38" /><b>${own("My Bike")}<i>Studio</i></b></a>
      ${WAYS.map(([title, list]) => html`<div class="ways" key=${title}>${title && html`<h3>${title}</h3>`}${list.map(link)}</div>`)}
      <div class="ways low"><a href="/studio/you" class=${`me ${isAt("/studio/you") ? "on" : ""}`}>${u.photo_key ? html`<img src=${media(u.photo_key)} alt="" width="34" height="34" />` : html`<i>${own(name[0]?.toUpperCase())}</i>`}<span><b>${own(name)}</b><small>You and this browser</small></span></a></div></nav>
    ${open && html`<div class="shade" onClick=${() => setOpen(false)} />`}
    <div class="stage"><header class="bar"><${IconButton} icon="menu" label="Menu" onClick=${() => setOpen(true)} /><a class="brand" href="/studio"><b>${own("My Bike")}<i>Studio</i></b></a></header><main id="page" tabIndex="-1"><${Page} /></main></div></div>`;
}

export async function signOut() {
  await call("POST", "/api/auth/logout", {}).catch(() => {});
  hush();
  forget();
  app.set({ user: null, proof: null });
  go("/studio");
}
const signedIn = (user) => { enter(); forget(); app.set({ user }); listen(); };
const Not = () => html`<div class="login lit"><div class="box"><img src="/w/icon.webp" alt="" width="64" height="64" /><h1>Studio is only for the owner of My Bike</h1><p class="muted">${`You are signed in as ${own(app.user.email)}. This account has no access here.`}</p><div class="acts"><${Button} kind="main" onClick=${signOut}>Use another account<//></div></div></div>`;
export const LanguagePick = () => html`<label class="lang"><${Icon} n="globe" s=${18} /><select aria-label="Language" value=${lang} onChange=${async (e) => { await setLang(e.target.value); app.set({}); }}>
  ${LANGUAGES.map(([c, n]) => html`<option key=${c} value=${c} lang=${c} selected=${c === lang}>${own(n)}</option>`)}</select><${Icon} n="down" s=${16} /></label>`;

function Root() {
  const a = useApp();
  if (a.user === undefined) return html`<div class="boot" />`;
  if (a.away) return html`<${Away} />`;
  return !a.user ? html`<${Login} key=${lang} done=${signedIn} languages=${LanguagePick} />` : !a.user.super_admin ? html`<${Not} />` : html`<${Frame} key=${lang} />`;
}
matchMedia("(prefers-color-scheme: dark)").addEventListener("change", paint);
addEventListener("online", news);
document.addEventListener("visibilitychange", () => { if (!document.hidden && app.user) news(); });
(async () => {
  paint();
  opening();
  await setLang(localStorage.getItem("mb_language") || "en").catch(() => {});
  render(html`<${Root} />`, Object.assign(document.getElementById("app"), { innerHTML: "" }));
  try {
    const s = await call("GET", "/api/auth/status");
    known(s.user);
    app.set({ google: s.google_client_id, user: s.user || null });
    if (s.user) {
      listen();
      if (Date.now() - Number(localStorage.getItem("mb_fresh") || 0) > 6 * 3600e3) call("POST", "/api/auth/refresh", {}).then(() => localStorage.setItem("mb_fresh", Date.now()), () => {});
    }
  } catch (e) { if (e instanceof ApiError && e.status === 0) close(); app.set({ user: null, away: e instanceof ApiError && e.status === 0 }); }
})();
