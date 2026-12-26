// The parts pages are made of.
import { h, html, Icon, render, tr, useEffect, useRef, useState } from "./core.js";

export const Button = ({ kind = "", icon, busy, children, ...p }) => html`<button type="button" ...${p} class=${`btn ${kind} ${p.class || ""}`} disabled=${busy || p.disabled}>
  ${busy ? html`<span class="spin" />` : icon && html`<${Icon} n=${icon} s=${18} />`}${children && html`<span>${children}</span>`}</button>`;
export const IconButton = ({ icon, label, s = 20, ...p }) => html`<button type="button" ...${p} class=${`ib ${p.class || ""}`} aria-label=${label} title=${label}><${Icon} n=${icon} s=${s} /></button>`;
export const Wait = () => html`<div class="wait" role="status" aria-label="Loading"><span class="spin" /></div>`;
export const Empty = ({ icon = "file", title, text, children }) => html`<div class="empty"><${Icon} n=${icon} s=${30} /><h3>${title}</h3>${text && html`<p>${text}</p>`}${children}</div>`;
export const Failed = ({ error, again }) => html`<div class="empty"><${Icon} n="warn" s=${28} /><p>${error?.message || "Something went wrong. Try again."}</p><${Button} onClick=${again}>Try again<//></div>`;
/** Waits, says what went wrong, or draws. */
export const Loaded = ({ of, children }) => (of.wait ? html`<${Wait} />` : of.error ? html`<${Failed} error=${of.error} again=${of.again} />` : of.data ? children(of.data) : null);

export const Panel = ({ title, sub, more, children, class: c = "", ...p }) => html`<section class=${`panel ${c}`} ...${p}>
  ${title && html`<header><h2>${title}${sub && html`<small>${sub}</small>`}</h2>${more}</header>`}<div class="in0">${children}</div></section>`;
export const Row = ({ icon, tone = "", title, text, end, sub, href, onClick, on }) => {
  const inside = html`${icon && html`<span class=${`dot ${tone}`}><${Icon} n=${icon} s=${19} /></span>`}
    <span class="grow"><b>${title}</b>${text && html`<small>${text}</small>`}</span>
    ${(end || sub) && html`<span class="end"><b class=${tone === "ok" ? "good" : ""}>${end}</b>${sub && html`<small>${sub}</small>`}</span>`}
    ${(href || onClick) && html`<${Icon} n="chevron" s=${16} c="go" />`}`;
  return href ? html`<a class=${`row ${on ? "on" : ""}`} href=${href}>${inside}</a>` : onClick ? html`<button type="button" class=${`row ${on ? "on" : ""}`} onClick=${onClick}>${inside}</button>` : html`<div class="row">${inside}</div>`;
};
export const Tabs = ({ of, at, pick, label }) => html`<div class="tabs" role="tablist" aria-label=${label}>${of.map(([id, name]) => html`<button type="button" role="tab" key=${id} aria-selected=${id === at} class=${id === at ? "on" : ""} onClick=${() => pick(id)}>${name}</button>`)}</div>`;

// ---------- Fields ----------
export const Field = ({ label, hint, wide, children }) => html`<label class=${`field ${wide ? "wide" : ""}`}><span>${label}</span>${children}${hint && html`<em>${hint}</em>`}</label>`;
export const Input = ({ label, hint, wide, value, set, unit, ...p }) => html`<${Field} label=${label} hint=${hint} wide=${wide}>
  <span class=${`in ${unit ? "unit" : ""}`}><input ...${p} value=${value ?? ""} onInput=${(e) => set(e.target.value)} />${unit && html`<i>${unit}</i>`}</span><//>`;
export const Area = ({ label, hint, value, set, ...p }) => html`<${Field} label=${label} hint=${hint} wide><textarea rows="2" ...${p} value=${value ?? ""} onInput=${(e) => set(e.target.value)} /><//>`;
export const Select = ({ label, hint, wide, value, set, of, ...p }) => html`<${Field} label=${label} hint=${hint} wide=${wide}><select ...${p} value=${value} onChange=${(e) => set(e.target.value)}>
  ${of.map(([v, name]) => html`<option key=${v} value=${v} selected=${v === value}>${name}</option>`)}</select><//>`;
export const Switch = ({ label, text, on, set, disabled }) => html`<label class="switch"><span class="grow"><b>${label}</b>${text && html`<small>${text}</small>`}</span>
  <input type="checkbox" role="switch" checked=${on} disabled=${disabled} onChange=${(e) => set(e.target.checked)} /></label>`;
export const Chips = ({ of, at, pick }) => html`<div class="chips">${of.map((c) => { const [v, name] = Array.isArray(c) ? c : [c, c]; return html`<button type="button" key=${v} class=${v === at ? "on" : ""} aria-pressed=${v === at} onClick=${() => pick(v)}>${name}</button>`; })}</div>`;

// ---------- Above the page ----------
const room = () => document.getElementById("above") || document.body.appendChild(Object.assign(document.createElement("div"), { id: "above" }));
let told = null;
export function say(text, { bad = false, act, on } = {}) {
  let el = document.getElementById("say");
  if (!el) el = document.body.appendChild(Object.assign(document.createElement("div"), { id: "say" }));
  render(html`<div class=${`say ${bad ? "bad" : ""}`} role=${bad ? "alert" : "status"}><span>${text}</span>${act && html`<button type="button" onClick=${() => { render(null, el); on(); }}>${act}</button>`}</div>`, el);
  clearTimeout(told);
  told = setTimeout(() => render(null, el), bad ? 6000 : 3800);
}
/** Shows [draw](close) in front of the page. Gives back what it was closed with. */
export function sheet(title, draw, { wide = false } = {}) {
  const at = room().appendChild(document.createElement("div")), before = document.activeElement;
  return new Promise((done) => {
    const close = (v) => { removeEventListener("popstate", away); render(null, at); at.remove(); if (!room().childElementCount) document.body.classList.remove("held"); before?.focus?.(); done(v); };
    const away = () => close();
    addEventListener("popstate", away);
    document.body.classList.add("held");
    const Box = () => {
      const box = useRef();
      useEffect(() => {
        const first = box.current.querySelector("[autofocus], .body input:not([type=file]), .body select, .body textarea");
        (matchMedia("(pointer: fine)").matches && first ? first : box.current).focus();
      }, []);
      const key = (e) => {
        if (e.key === "Escape") { e.stopPropagation(); close(); }
        if (e.key !== "Tab") return;
        const all = [...box.current.querySelectorAll("a[href], button:not(:disabled), input:not(:disabled), select, textarea")].filter((x) => x.offsetParent);
        const [a, z] = [all[0], all.at(-1)];
        if (e.shiftKey && (document.activeElement === a || document.activeElement === box.current)) { e.preventDefault(); z?.focus(); } else if (!e.shiftKey && document.activeElement === z) { e.preventDefault(); a?.focus(); }
      };
      return html`<div class="veil" onMouseDown=${(e) => e.target === e.currentTarget && close()}><div class=${`sheet ${wide ? "wide" : ""}`} role="dialog" aria-modal="true" aria-label=${tr(title)} tabIndex="-1" ref=${box} onKeyDown=${key}>
        <header><h2>${title}</h2><${IconButton} icon="x" label="Close" onClick=${() => close()} /></header><div class="body">${draw(close)}</div></div></div>`;
    };
    render(h(Box), at);
  });
}
export const ask = (title, text, act = "OK", { danger = false } = {}) => sheet(title, (close) => html`<p class="muted">${text}</p>
  <div class="acts"><${Button} onClick=${() => close(false)}>Cancel<//><${Button} kind=${danger ? "danger" : "main"} onClick=${() => close(true)}>${act}<//></div>`).then((v) => v === true);
/** A form that keeps its button busy, and says what the server did not like. */
export function Form({ act = "Save", send, children, danger, extra }) {
  const [busy, setBusy] = useState(false), [wrong, setWrong] = useState("");
  const submit = async (e) => {
    e.preventDefault();
    if (busy) return;
    setBusy(true);
    setWrong("");
    try { await send(); } catch (x) { setWrong(x.message || "Something went wrong. Try again."); }
    setBusy(false);
  };
  return html`<form onSubmit=${submit} novalidate><div class="fields">${children}</div>${wrong && html`<p class="wrong" role="alert">${wrong}</p>`}
    <div class="acts">${extra}<button class=${`btn ${danger ? "danger" : "main"}`} disabled=${busy}>${busy ? html`<span class="spin" />` : null}<span>${act}</span></button></div></form>`;
}
export function Menu({ label, icon, of, children, kind = "", up }) {
  const [open, setOpen] = useState(false), box = useRef();
  useEffect(() => {
    if (!open) return;
    const off = (e) => { if (e.type === "keydown" ? e.key === "Escape" : !box.current?.contains(e.target)) setOpen(false); };
    addEventListener("mousedown", off);
    addEventListener("keydown", off);
    return () => { removeEventListener("mousedown", off); removeEventListener("keydown", off); };
  }, [open]);
  return html`<div class="menu" ref=${box}><button type="button" class=${children ? `mb ${kind}` : `btn ${kind}`} aria-haspopup="menu" aria-expanded=${open} aria-label=${label} onClick=${() => setOpen(!open)}>
    ${children || html`${icon && html`<${Icon} n=${icon} s=${18} />`}<span>${label}</span>`}</button>
    ${open && html`<div class=${`pop ${up ? "up" : ""}`} role="menu">${of.filter(Boolean).map(([name, go, ico, on]) => html`<button type="button" role="menuitem" class=${on ? "on" : ""} onClick=${() => { setOpen(false); go(); }}>${ico && html`<${Icon} n=${ico} s=${18} />`}<span>${name}</span>${on && html`<${Icon} n="check" s=${16} />`}</button>`)}</div>`}</div>`;
}
