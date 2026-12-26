// Bars, two lines, and a ring. Every one says its figures.
import { html, own, shortDate, shortMonth, tr, useEffect, useRef, useState } from "./core.js";
/** Drawn as wide as it is shown, so that the words in it keep their size. */
function useWide(start) {
  const at = useRef(), [w, set] = useState(start);
  useEffect(() => {
    const see = new ResizeObserver(([e]) => { const n = Math.round(e.contentRect.width); if (n > 0) set(n); });
    see.observe(at.current);
    return () => see.disconnect();
  }, []);
  return [w, at];
}
const nice = (v, whole) => { if (whole && v <= 10) return Math.max(2, Math.ceil(v / 2) * 2); if (v <= 0) return 1; const p = 10 ** Math.floor(Math.log10(v)); return [1, 2, 2.5, 5, 10].map((x) => x * p).find((x) => x >= v); };
const short = (v) => (v >= 1e7 ? `${+(v / 1e7).toFixed(1)}cr` : v >= 1e5 ? `${+(v / 1e5).toFixed(1)}L` : v >= 1000 ? `${+(v / 1000).toFixed(1)}k` : `${+v.toFixed(1)}`);
const name = (r) => (r.month ? shortMonth(r.at) : r.label ?? shortDate(r.at));

/** [rows] are { at, v: [..] }, stacked; [of] names the parts. [grouped] puts them side by side. */
export function Bars({ rows, of, say, grouped, scale = 100, unit = "", tones = ["s1", "s2", "s3"] }) {
  const [on, setOn] = useState(null), [W, room] = useWide(720), H = 230, L = 50, B = 26, top = nice(Math.max(...rows.map((r) => (grouped ? Math.max(...r.v) : r.v.reduce((a, b) => a + b, 0))), 0) / scale, scale === 1) * scale;
  const y = (v) => H - B - (v / top) * (H - B - 12), w = (W - L) / rows.length, bw = Math.min(grouped ? 20 : 34, w * (grouped ? 0.34 : 0.6)), every = Math.ceil(rows.length / Math.max(3, Math.min(12, Math.floor((W - L) / 58))));
  return html`<div class="chart" ref=${room} onMouseLeave=${() => setOn(null)}>${of.length > 1 && html`<p class="legend">${of.map((n, i) => html`<span key=${n}><i class=${tones[i]} />${n}</span>`)}</p>`}
    <svg viewBox=${`0 0 ${W} ${H}`} role="img" aria-label=${own(of.map(tr).join(", "))}>${[0, 0.5, 1].map((f) => html`<g key=${f}><line x1=${L} x2=${W} y1=${y(top * f)} y2=${y(top * f)} class="grid" /><text x=${L - 8} y=${y(top * f) + 4} text-anchor="end">${`${unit === "₹" ? "₹" : ""}${short((top * f) / scale)}${unit === "₹" ? "" : unit}`}</text></g>`)}
      ${rows.map((r, i) => { const x = L + i * w + w / 2; let from = 0; return html`<g key=${r.at} class=${on === null || on === i ? "" : "dim"} tabIndex="0" role="img" aria-label=${own(`${tr(name(r))}: ${r.v.map((v, n) => `${tr(of[n])} ${say(v)}`).join(", ")}`)} onMouseEnter=${() => setOn(i)} onFocus=${() => setOn(i)} onBlur=${() => setOn(null)}>
        <rect x=${L + i * w} y="0" width=${w} height=${H} fill="transparent" />${r.v.map((v, n) => { if (!(v > 0)) return null; const a = grouped ? 0 : from; from += v; const h = Math.max(1.5, y(a) - y(a + v) - (grouped || a === 0 ? 0 : 2)), bx = grouped ? x + (n - r.v.length / 2) * (bw + 2) + 1 : x - bw / 2; return html`<rect key=${n} class=${tones[n]} x=${bx} y=${y(a + v)} width=${bw} height=${h} rx=${Math.min(4, h / 2)} />`; })}
        ${i % every === 0 && html`<text x=${x} y=${H - 6} text-anchor="middle">${name(r)}</text>`}</g>`; })}</svg>
    ${on !== null && html`<div class="tip" style=${{ insetInlineStart: `${Math.min(78, Math.max(4, ((L + on * w) / W) * 100))}%` }}><b>${name(rows[on])}</b>${rows[on].v.map((v, n) => html`<span key=${n}><i class=${tones[n]} />${of[n]}<b>${say(v)}</b></span>`)}</div>`}</div>`;
}

/** A soft line through all points that never swings past them, so nothing dips below zero. */
function soft(p) {
  if (p.length < 2) return p.length ? `M${p[0]}h.01` : "";
  const s = p.slice(1).map((q, i) => (q[1] - p[i][1]) / (q[0] - p[i][0])), m = p.map((_, i) => (i === 0 ? s[0] : i === p.length - 1 ? s[i - 1] : s[i - 1] * s[i] <= 0 ? 0 : (2 * s[i - 1] * s[i]) / (s[i - 1] + s[i]))), r = (v) => Math.round(v * 10) / 10;
  return `M${r(p[0][0])} ${r(p[0][1])}${p.slice(1).map(([x, y], i) => { const d = (x - p[i][0]) / 3; return `C${r(p[i][0] + d)} ${r(p[i][1] + m[i] * d)} ${r(x - d)} ${r(y - m[i + 1] * d)} ${r(x)} ${r(y)}`; }).join("")}`;
}
/** This month as a filled line and the one before it dotted. [now] has null for days to come. */
export function Lines({ name: title, now, was, day, say, axis, scale }) {
  const [on, setOn] = useState(null), [W, room] = useWide(560), H = innerHeight < 720 && innerWidth > 900 ? 186 : 250, L = 46, R = 8, B = 26, n = now.length, have = now.filter((v) => v !== null).length, top = nice(Math.max(0, ...now.map((v) => v ?? 0), ...was) / scale, scale === 1) * scale;
  const x = (i) => L + (i * (W - L - R)) / (n - 1), y = (v) => H - B - (Math.max(0, v) / top) * (H - B - 10), is = now.slice(0, have).map((v, i) => [x(i), y(v)]), path = soft(is);
  const over = (e) => { const b = e.currentTarget.getBoundingClientRect(); setOn(Math.max(0, Math.min(n - 1, Math.round((((e.clientX - b.left) / b.width) * W - L) / ((W - L - R) / (n - 1)))))); };
  const key = (e) => { const by = { ArrowRight: 1, ArrowLeft: -1 }[e.key]; if (by) { e.preventDefault(); setOn(Math.max(0, Math.min(n - 1, (on ?? have - 1) + by))); } };
  return html`<div class="chart" dir="ltr" ref=${room}><p class="legend"><span><i class="l" />This month</span>${was.length > 0 && html`<span><i class="l was" />Last month</span>`}</p>
    <svg viewBox=${`0 0 ${W} ${H}`} role="img" tabIndex="0" aria-label=${own(`${tr(title)}. ${on === null ? "" : `${tr(day(on))}: ${now[on] === null ? "—" : say(now[on])}`}`)} onPointerMove=${over} onPointerDown=${over} onPointerLeave=${() => setOn(null)} onBlur=${() => setOn(null)} onKeyDown=${key}>
      ${[0, 0.25, 0.5, 0.75, 1].filter((f) => scale !== 1 || Number.isInteger(top * f)).map((f) => html`<g key=${f}><line x1=${L} x2=${W - R} y1=${y(top * f)} y2=${y(top * f)} class="grid" /><text x=${L - 9} y=${y(top * f) + 4} text-anchor="end">${own(`${scale === 1 ? "" : "₹"}${short((top * f) / scale)}`)}</text></g>`)}
      ${now.map((_, i) => (i === 0 || (i + 1) % 5 === 0) && html`<text key=${i} x=${x(i)} y=${H - 6} text-anchor="middle">${own(String(i + 1))}</text>`)}
      ${is.length > 1 && html`<path class="under" d=${`${path}L${x(have - 1)} ${y(0)}L${x(0)} ${y(0)}Z`} />`}${was.length > 1 && html`<path class="was" d=${soft(was.map((v, i) => [x(i), y(v)]))} />`}<path class="is" d=${path} />
      ${on !== null && html`<line class="cross" x1=${x(on)} x2=${x(on)} y1="10" y2=${H - B} />${now[on] !== null && html`<circle class="pt" cx=${x(on)} cy=${y(now[on])} r="5" />`}`}</svg>
    ${on !== null && html`<div class="tip" style=${{ left: `${Math.min(80, Math.max(12, (x(on) / W) * 100))}%` }}><b>${day(on)}</b>${now[on] !== null && html`<span>This month<b>${own(say(now[on]))}</b></span>`}${on < was.length && html`<span>Last month<b>${own(say(was[on]))}</b></span>`}</div>`}</div>`;
}
/** Parts of a whole: { id, name, v, tone }, the figures beside it, and the sum in the middle. */
export function Ring({ of, name: title, total, say }) {
  const [on, setOn] = useState(null), sum = of.reduce((a, x) => a + x.v, 0), r = 78, gap = of.length > 1 ? 0.045 : 0, at = (a) => `${100 + r * Math.sin(a)} ${100 - r * Math.cos(a)}`, hit = on !== null && of.find((x) => x.id === on);
  let a = 0;
  // A part too small to see still gets a sliver.
  const full = 2 * Math.PI - gap * of.length, least = 0.03, sizes = of.map((x) => Math.max(least, (x.v / sum) * full)), scale = full / sizes.reduce((p, q) => p + q, 0);
  return html`<div class="ring"><svg viewBox="0 0 200 200" role="img" aria-label=${own(`${tr(title)}: ${total}. ${of.map((x) => `${tr(x.name)} ${say(x.v)}`).join(", ")}`)} onMouseLeave=${() => setOn(null)}>
      ${of.map((x, i) => { const w = Math.min(2 * Math.PI - 0.0001, sizes[i] * scale), from = a + gap / 2; a += w + gap; return html`<path key=${x.id} class=${`${x.tone} ${on && on !== x.id ? "dim" : ""}`} d=${`M${at(from)}A${r} ${r} 0 ${w > Math.PI ? 1 : 0} 1 ${at(from + w)}`} onMouseEnter=${() => setOn(x.id)} />`; })}
      <text x="100" y="94" text-anchor="middle" class="hole">${hit ? hit.name : title}</text><text x="100" y="119" text-anchor="middle" class="sum">${own(hit ? say(hit.v) : total)}</text></svg>
    <ul>${of.map((x) => html`<li key=${x.id} onMouseEnter=${() => setOn(x.id)} onMouseLeave=${() => setOn(null)}><i class=${x.tone} /><span>${x.name}</span><b>${own(say(x.v))}</b><small>${own(`${Math.round((x.v / sum) * 100)}%`)}</small></li>`)}</ul></div>`;
}
