// My Bike Studio: where the one who runs My Bike sees and steers all of it. The server lets only
// the Super Admin at these addresses; this file only decides what is drawn.
import { app, ApiError, call, forget, go, h, html, hush, Icon, LANGUAGES, lang, listen, media, news, own, paint, render, setLang, tr, useApp, useEffect, useGet, useState } from "./core.js";
import { Button, Empty, IconButton, Menu, Wait } from "./ui.js";
import { close, enter, known, opening } from "./film.js";
import Login from "./p-login.js";

const PAGES = [
  [/^\/studio\/?$/, "home"], [/^\/studio\/people$/, "people"], [/^\/studio\/people\/([^/]+)$/, "people", "Person"], [/^\/studio\/reports$/, "reports"], [/^\/studio\/plans$/, "plans"], [/^\/studio\/opens$/, "plans", "Opens"], [/^\/studio\/payments$/, "payments"],
  [/^\/studio\/money$/, "money"], [/^\/studio\/bills$/, "bills"], [/^\/studio\/limits$/, "limits"], [/^\/studio\/storage$/, "storage"], [/^\/studio\/keys$/, "keys"], [/^\/studio\/app$/, "system"], [/^\/studio\/health$/, "system", "Health"], [/^\/studio\/record$/, "system", "Record"], [/^\/studio\/you$/, "system", "You"],
];
const WAYS = [
  ["Overview", [["/studio", "home", "Dashboard"], ["/studio/people", "users", "People"], ["/studio/reports", "mail", "What people write"]]],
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

const findSomeone = () => { go("/studio/people"); setTimeout(() => document.querySelector("#find")?.focus(), 250); };
function Frame() {
  const a = useApp(), [open, setOpen] = useState(false), [small, setSmall] = useState(localStorage.getItem("mb_side") === "small"), u = a.user, name = [u.first_name, u.surname].filter(Boolean).join(" ") || u.email, at = location.pathname;
  const waiting = useGet("/api/admin/health").data?.waiting;
  useEffect(() => { setOpen(false); }, [at]);
  useEffect(() => {
    const key = (e) => { if (e.key === "/" && !e.target.closest?.("input, textarea, select, [role=dialog]")) { e.preventDefault(); findSomeone(); } };
    addEventListener("keydown", key);
    return () => removeEventListener("keydown", key);
  }, []);
  const badge = { "/studio/reports": (waiting?.reports || 0) + (waiting?.faults || 0), "/studio/payments": (waiting?.payments || 0) + (waiting?.refunds || 0) };
  const link = ([to, icon, text]) => html`<a key=${to} href=${to} title=${small ? text : undefined} class=${isAt(to) ? "on" : ""} aria-current=${isAt(to) ? "page" : undefined}><${Icon} n=${icon} /><span>${text}</span>${badge[to] > 0 && html`<em>${badge[to]}</em>`}</a>`;
  const face = u.photo_key ? html`<img class="pic" src=${media(u.photo_key)} alt="" />` : html`<i class="pic">${own(name[0]?.toUpperCase())}</i>`, dark = document.documentElement.dataset.theme === "dark";
  const [group, here] = WAYS.flatMap(([g, list]) => list.map((w) => [g, w])).find(([, w]) => isAt(w[0])) || [null, ["/studio/you", "", "You and this browser"]], person = /^\/studio\/people\/./.test(at);
  const waits = Object.entries(badge).filter(([, n]) => n > 0).map(([to, n]) => { const [, icon, text] = WAYS.flatMap(([, list]) => list).find(([x]) => x === to); return [own(`${tr(text)}: ${n}`), () => go(to), icon]; }), all = Object.values(badge).reduce((x, n) => x + n, 0);
  const fold = () => { localStorage.setItem("mb_side", small ? "" : "small"); setSmall(!small); };
  return html`<div class=${`frame ${small ? "folded" : ""}`}><a class="skip" href="#page">Go to the page</a>
    <nav class=${`side ${open ? "open" : ""}`} aria-label="Pages"><div class="top"><a class="brand" href="/studio" aria-label=${own("My Bike Studio")}><img src="/w/icon.webp" alt="" width="28" height="28" /><b>${own("My Bike")}<i>Studio</i></b></a><button type="button" class="fold" aria-label=${small ? "Wide menu" : "Narrow menu"} title=${small ? "Wide menu" : "Narrow menu"} onClick=${fold}><${Icon} n="left" s=${16} /></button></div>
      ${WAYS.map(([title, list]) => html`<div class="ways" key=${title}><h3>${title}</h3>${list.map(link)}</div>`)}
      <div class="ways low"><a href="/studio/you" class=${`me ${isAt("/studio/you") ? "on" : ""}`}>${face}<span><b>${own(name)}</b><small>You and this browser</small></span></a></div></nav>
    ${open && html`<div class="shade" onClick=${() => setOpen(false)} />`}
    <div class="stage"><div class="paper"><header class="bar"><${IconButton} icon="menu" label="Menu" class="menub" onClick=${() => setOpen(true)} />
      <nav class="crumbs" aria-label="Where you are"><a href="/studio">${own("My Bike Studio")}</a>${group && html`<${Icon} n="chevron" s=${13} /><span>${group}</span>`}<${Icon} n="chevron" s=${13} />${person ? html`<a href="/studio/people">${here[2]}</a><${Icon} n="chevron" s=${13} /><b>One person</b>` : html`<b>${here[2]}</b>`}</nav>
      <button type="button" class="find" aria-label="Search" onClick=${findSomeone}><${Icon} n="search" s=${17} /><span>Search</span><kbd>${own("/")}</kbd></button>
      <${IconButton} icon=${dark ? "sun" : "moon"} s=${18} label=${dark ? "Light" : "Dark"} onClick=${() => app.set({ theme: dark ? "light" : "dark" })} />
      <div class="bell"><${Menu} label="What waits for you" of=${waits.length ? waits : [["Nothing waits for you", () => {}, "check"]]}><${Icon} n="bell" s=${18} /><//>${all > 0 && html`<em>${own(String(all))}</em>`}</div>
      <a href="/studio/you" aria-label="You and this browser">${face}</a></header><main id="page" tabIndex="-1"><${Page} /></main></div></div></div>`;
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
