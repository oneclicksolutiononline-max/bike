// Bars in up to three parts, next to or on top of each other. Every one says its figure.
import { html, own, shortDate, shortMonth, tr, useState } from "./core.js";
const nice = (v, whole) => { if (whole && v <= 10) return Math.max(2, Math.ceil(v / 2) * 2); if (v <= 0) return 1; const p = 10 ** Math.floor(Math.log10(v)); return [1, 2, 2.5, 5, 10].map((x) => x * p).find((x) => x >= v); };
const short = (v) => (v >= 1e7 ? `${+(v / 1e7).toFixed(1)}cr` : v >= 1e5 ? `${+(v / 1e5).toFixed(1)}L` : v >= 1000 ? `${+(v / 1000).toFixed(1)}k` : `${+v.toFixed(1)}`);
const name = (r) => (r.month ? shortMonth(r.at) : r.label ?? shortDate(r.at));

/** [rows] are { at, v: [..] }, stacked; [of] names the parts. [grouped] puts them side by side. */
export function Bars({ rows, of, say, grouped, scale = 100, unit = "", tones = ["s1", "s2", "s3"] }) {
  const [on, setOn] = useState(null), W = 720, H = 230, L = 46, B = 26, top = nice(Math.max(...rows.map((r) => (grouped ? Math.max(...r.v) : r.v.reduce((a, b) => a + b, 0))), 0) / scale, scale === 1) * scale;
  const y = (v) => H - B - (v / top) * (H - B - 12), w = (W - L) / rows.length, bw = Math.min(grouped ? 20 : 34, w * (grouped ? 0.34 : 0.6)), every = Math.ceil(rows.length / 12);
  return html`<div class="chart" onMouseLeave=${() => setOn(null)}>${of.length > 1 && html`<p class="legend">${of.map((n, i) => html`<span key=${n}><i class=${tones[i]} />${n}</span>`)}</p>`}
    <svg viewBox=${`0 0 ${W} ${H}`} role="img" aria-label=${own(of.map(tr).join(", "))}>${[0, 0.5, 1].map((f) => html`<g key=${f}><line x1=${L} x2=${W} y1=${y(top * f)} y2=${y(top * f)} class="grid" /><text x=${L - 8} y=${y(top * f) + 4} text-anchor="end">${`${unit === "₹" ? "₹" : ""}${short((top * f) / scale)}${unit === "₹" ? "" : unit}`}</text></g>`)}
      ${rows.map((r, i) => { const x = L + i * w + w / 2; let from = 0; return html`<g key=${r.at} class=${on === null || on === i ? "" : "dim"} tabIndex="0" role="img" aria-label=${own(`${tr(name(r))}: ${r.v.map((v, n) => `${tr(of[n])} ${say(v)}`).join(", ")}`)} onMouseEnter=${() => setOn(i)} onFocus=${() => setOn(i)} onBlur=${() => setOn(null)}>
        <rect x=${L + i * w} y="0" width=${w} height=${H} fill="transparent" />${r.v.map((v, n) => { if (!(v > 0)) return null; const a = grouped ? 0 : from; from += v; const h = Math.max(1.5, y(a) - y(a + v) - (grouped || a === 0 ? 0 : 2)), bx = grouped ? x + (n - r.v.length / 2) * (bw + 2) + 1 : x - bw / 2; return html`<rect key=${n} class=${tones[n]} x=${bx} y=${y(a + v)} width=${bw} height=${h} rx=${Math.min(4, h / 2)} />`; })}
        ${i % every === 0 && html`<text x=${x} y=${H - 6} text-anchor="middle">${name(r)}</text>`}</g>`; })}</svg>
    ${on !== null && html`<div class="tip" style=${{ insetInlineStart: `${Math.min(78, Math.max(4, ((L + on * w) / W) * 100))}%` }}><b>${name(rows[on])}</b>${rows[on].v.map((v, n) => html`<span key=${n}><i class=${tones[n]} />${of[n]}<b>${say(v)}</b></span>`)}</div>`}</div>`;
}
