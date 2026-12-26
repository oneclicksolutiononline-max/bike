// What every page of My Bike Studio stands on: drawing, languages, the server, addresses and figures.
import { h, render, useEffect, useReducer, useRef, useState } from "./preact.js";
import htm from "./htm.js";
import { ICONS } from "./icons.js";
export { h, render, useEffect, useRef, useState };

// ---------- Languages ----------
// Every text is written in English, as in the phone app, and changes where it is shown. The
// files in lang/ are the app's own; web.tsv has what only the web says.
export const LANGUAGES = [["en", "English"], ["mr", "मराठी"], ["hi", "हिन्दी"], ["ur", "اردو"]];
const OWN = "\u2060", HOLE = /\{#?\d?\}/g;
let exact = new Map(), patterns = [], done = new Map();
export let lang = "en";
export const missing = new Set();
/** Someone's own words, such as a name or a note, are shown as written. */
export const own = (t) => (t === null || t === undefined || t === "" ? "" : OWN + t);

export async function setLang(code) {
  const to = LANGUAGES.some(([c]) => c === code) ? code : "en";
  if (to !== "en") {
    const get = async (f) => (await (await fetch(`/w/lang/${f}`)).text()).trimEnd().split("\n");
    const [en, other, web] = await Promise.all([get("en.txt"), get(`${to}.txt`), get("web.tsv")]);
    const at = { mr: 1, hi: 2, ur: 3 }[to];
    const pairs = [...en.map((e, i) => [e, other[i]]), ...web.map((l) => l.split("\t")).map((c) => [c[0], c[at]])];
    exact = new Map();
    patterns = [];
    for (const [e, o] of pairs) {
      if (!o) continue;
      if (!e.includes("{")) exact.set(e, o);
      else {
        const holes = e.match(HOLE), parts = e.split(HOLE).map((x) => x.replace(/[.*+?^${}()|[\]\\]/g, "\\$&"));
        patterns.push({ match: new RegExp(`^${parts.reduce((a, x, i) => a + (holes[i - 1] === "{#}" ? "([\\d,.]+)" : "(.+?)") + x)}$`, "s"), to: o, weight: e.replaceAll("{}", "").length });
      }
    }
    patterns.sort((a, b) => b.weight - a.weight);
  }
  lang = to;
  done = new Map();
  localStorage.setItem("mb_language", to);
  document.documentElement.lang = to;
  document.documentElement.dir = to === "ur" ? "rtl" : "ltr";
}

function find(text) {
  const t = text.trim(), hit = exact.get(t);
  if (hit !== undefined) return text === t ? hit : text.replace(t, () => hit);
  for (const by of [" · ", "\n"]) if (t.includes(by)) return text.split(by).map(tr).join(by);
  const colon = t.indexOf(": "), name = colon < 0 ? undefined : exact.get(t.slice(0, colon));
  if (name !== undefined) return `${name}: ${tr(t.slice(colon + 2))}`;
  for (const p of patterns) {
    const m = p.match.exec(t);
    if (!m) continue;
    let next = 0;
    // "9:05 AM" keeps its order inside a line that reads from the right.
    const parts = m.slice(1).map(tr).map((x) => (lang === "ur" && /[A-Za-z]/.test(x) ? `\u2066${x}\u2069` : x));
    const said = p.to.replace(HOLE, (hole) => parts[/\d/.test(hole) ? Number(hole.replace(/\D/g, "")) - 1 : next++] ?? "");
    return text === t ? said : text.replace(t, () => said);
  }
  return null;
}

export function tr(text) {
  if (typeof text !== "string") return text;
  if (text.startsWith(OWN)) return text.slice(1);
  // Inside a sentence such words only lose their mark.
  if (lang === "en" || !/[A-Za-z]{2}/.test(text)) return text.replaceAll(OWN, "");
  let said = done.get(text);
  if (said !== undefined) return said;
  said = find(text);
  if (said === null && text.includes(", ")) {
    const all = text.split(", ").map(find);
    if (!all.includes(null)) said = all.join(", ");
  }
  if (said === null) missing.add(text);
  if (done.size > 4000) done.clear();
  said ??= text.replaceAll(OWN, "");
  done.set(text, said);
  return said;
}

const SPOKEN = ["placeholder", "title", "aria-label", "alt", "label"];
/** Tagged templates that draw, with every text in the chosen language. */
export const html = htm.bind((type, props, ...children) => {
  if (typeof type !== "string") return h(type, props, ...children);
  const say = (c) => (typeof c === "string" ? tr(c) : Array.isArray(c) ? c.map(say) : c);
  if (props) for (const k of SPOKEN) if (typeof props[k] === "string") props[k] = tr(props[k]);
  return h(type, props, ...children.map(say));
});
export const Icon = ({ n, s = 20, c }) => h("svg", {
  class: `i ${c || ""}`, width: s, height: s, viewBox: "0 0 24 24", fill: "none", stroke: "currentColor", "stroke-width": 2,
  "stroke-linecap": "round", "stroke-linejoin": "round", "aria-hidden": "true", dangerouslySetInnerHTML: { __html: ICONS[n] || "" },
});

// ---------- Figures ----------
const n0 = new Intl.NumberFormat("en-IN", { maximumFractionDigits: 0 });
const n2 = new Intl.NumberFormat("en-IN", { minimumFractionDigits: 2, maximumFractionDigits: 2 });
const locale = () => (lang === "en" ? "en-GB" : `${lang}-IN-u-nu-latn`);
const minus = (v) => (v < 0 ? "−" : "");
export const count = (v) => n0.format(v ?? 0);
/** Whole rupees for headlines, the exact amount in lists. */
export const rs0 = (p) => (p === null || p === undefined ? "—" : `${minus(Math.round(p / 100))}₹${n0.format(Math.abs(Math.round(p / 100)))}`);
export const rs = (p) => (p === null || p === undefined ? "—" : `${minus(p)}₹${(Math.abs(p) % 100 ? n2 : n0).format(Math.abs(p) / 100)}`);
export const IST = 5.5 * 3600e3;
export const today = () => new Date(Date.now() + IST).toISOString().slice(0, 10);
export const addDays = (d, n) => new Date(Date.parse(d) + n * 864e5).toISOString().slice(0, 10);
export const addMonths = (m, n) => { const d = new Date(`${m}-01T00:00:00Z`); d.setUTCMonth(d.getUTCMonth() + n); return d.toISOString().slice(0, 7); };
export const lastDay = (m) => addDays(`${addMonths(m, 1)}-01`, -1);
const fmt = (d, o) => new Intl.DateTimeFormat(locale(), { timeZone: "UTC", ...o }).format(new Date(d.length === 10 ? `${d}T00:00:00Z` : d));
export const date = (d) => (d ? own(fmt(d.slice(0, 10), { day: "numeric", month: "short", year: "numeric" })) : "—");
export const shortDate = (d) => (d ? own(fmt(d.slice(0, 10), { day: "numeric", month: "short" })) : "—");
export const monthName = (m) => own(fmt(`${m}-01`, { month: "long", year: "numeric" }));
export const shortMonth = (m) => own(fmt(`${m}-01`, { month: "short" }));
export const clock = (iso) => (iso ? new Intl.DateTimeFormat("en-US", { timeZone: "Asia/Kolkata", hour: "numeric", minute: "2-digit" }).format(new Date(iso)) : "—");

// ---------- The server ----------
const device = () => {
  const u = navigator.userAgent;
  const b = /Edg\//.test(u) ? "Edge" : /OPR\//.test(u) ? "Opera" : /Firefox\//.test(u) ? "Firefox" : /Chrome\//.test(u) ? "Chrome" : /Safari\//.test(u) ? "Safari" : "Browser";
  const o = /Windows/.test(u) ? "Windows" : /Android/.test(u) ? "Android" : /iPhone|iPad/.test(u) ? "iPhone" : /Mac OS/.test(u) ? "Mac" : /CrOS/.test(u) ? "Chromebook" : /Linux/.test(u) ? "Linux" : "computer";
  return `${b} on ${o}`;
};
export class ApiError extends Error {
  constructor(status, data) {
    super(data?.error || (status ? "Something went wrong. Try again." : "No internet connection."));
    this.status = status;
    this.data = data || {};
  }
}
export async function call(method, path, body, { headers = {}, once } = {}) {
  let res;
  try {
    res = await fetch(path, {
      method, credentials: "same-origin",
      headers: { "X-Device": device(), ...(body !== undefined && !(body instanceof FormData) ? { "Content-Type": "application/json" } : {}), ...(once ? { "X-Idempotency-Key": once } : {}), ...headers },
      body: body === undefined ? undefined : body instanceof FormData ? body : JSON.stringify(body),
    });
  } catch {
    throw new ApiError(0);
  }
  const data = await res.json().catch(() => null);
  if (res.status === 401 && data?.needs_auth && app.user) { app.set({ user: null }); }
  if (!res.ok || data?.ok === false) throw new ApiError(res.status, data);
  return data;
}

// Answers are kept while the page is open and shown at once; behind that they are asked for again.
const kept = new Map(), watchers = new Set();
let bell = null;
export function news() {
  for (const k of kept.values()) k.old = true;
  clearTimeout(bell);
  bell = setTimeout(() => { for (const w of watchers) w(); }, 30);
}
export function forget() { kept.clear(); }
async function load(path) {
  const k = kept.get(path) || {};
  if (k.busy) return k.busy;
  k.busy = call("GET", path).then((data) => { k.data = data; k.error = null; k.old = false; k.at = Date.now(); }, (e) => { k.error = e; }).finally(() => { k.busy = null; });
  kept.set(path, k);
  if (kept.size > 80) kept.delete(kept.keys().next().value);
  return k.busy;
}
/** The answer of [path], or nothing when it is null. */
export function useGet(path) {
  const [, draw] = useReducer2();
  useEffect(() => {
    if (!path) return;
    let on = true;
    const ask = () => { load(path).then(() => on && draw()); draw(); };
    const k = kept.get(path);
    if (!k?.data || k.old || Date.now() - k.at > 20000) ask();
    const w = () => ask();
    watchers.add(w);
    if (k?.busy) k.busy.then(() => on && draw());
    return () => { on = false; watchers.delete(w); };
  }, [path]);
  const k = (path && kept.get(path)) || {};
  return { data: k.data, error: k.data ? null : k.error, wait: !!path && !k.data && !k.error, again: () => load(path).then(draw) };
}
const useReducer2 = () => useReducer((n) => n + 1, 0);

/** Hears of changes made on the phone or in another window. */
let live = null, tries = 0;
export function listen() {
  if (live || !app.user) return;
  const ws = (live = new WebSocket(`${location.protocol === "https:" ? "wss" : "ws"}://${location.host}/api/live?v=2&since=&version=`));
  let first = true;
  ws.onmessage = () => { tries = 0; first ? (first = false) : news(); };
  ws.onclose = (e) => {
    live = null;
    if (!app.user || e.code === 4001) return app.user && news();
    setTimeout(listen, 1000 * 2 ** Math.min(++tries, 6) + Math.random() * 1500);
  };
}
export const hush = () => { const ws = live; live = null; if (ws) { ws.onclose = null; ws.close(); } };

// ---------- What all pages know ----------
const heard = new Set();
let turn = 0;
const tell = () => { turn++; for (const f of [...heard]) f(); };
export const app = {
  user: undefined, theme: localStorage.getItem("mb_theme") || "auto", proof: null,
  set(change) {
    Object.assign(app, change);
    if ("theme" in change) { localStorage.setItem("mb_theme", change.theme); paint(); }
    tell();
  },
};
export function useApp() {
  const [, draw] = useReducer2(), seen = turn;
  // Something may have changed between drawing and listening; then it is drawn once more.
  useEffect(() => { heard.add(draw); if (seen !== turn) draw(); return () => heard.delete(draw); }, []);
  return app;
}
export function paint() {
  const dark = app.theme === "dark" || (app.theme === "auto" && matchMedia("(prefers-color-scheme: dark)").matches);
  document.documentElement.dataset.theme = dark ? "dark" : "light";
}

// ---------- Addresses ----------
export function go(to, { replace = false } = {}) {
  if (to !== location.pathname + location.search) history[replace ? "replaceState" : "pushState"](null, "", to);
  tell();
  scrollTo(0, 0);
  // On a wide screen only the sheet scrolls.
  document.querySelector(".paper")?.scrollTo(0, 0);
}
addEventListener("popstate", tell);
addEventListener("click", (e) => {
  const a = e.target.closest?.("a[href^='/studio']");
  if (!a || a.target || e.defaultPrevented || e.button || e.ctrlKey || e.metaKey || e.shiftKey) return;
  e.preventDefault();
  go(a.getAttribute("href"));
});

// ---------- Files ----------
export function save(name, data, type = "application/octet-stream") {
  const url = URL.createObjectURL(data instanceof Blob ? data : new Blob([data], { type }));
  const a = Object.assign(document.createElement("a"), { href: url, download: name });
  a.click();
  setTimeout(() => URL.revokeObjectURL(url), 5000);
}
export const media = (key) => `/api/media/${key.split("/").map(encodeURIComponent).join("/")}`;
