// The way of a trip without holes. Many phones hold the satellites back while the screen is off:
// then there is a position every minute instead of every second, and the line cuts across fields
// or breaks off. People ride the same roads again and again, so a missing piece is taken from an
// earlier trip that went past both of its ends. Google's roads may not be kept, these may.
// What no earlier trip knows stays a straight line, the least it can have been, and is marked.

/** Longer steps than this are looked up; two fixes a few seconds apart are closer together. */
const LONG_M = 250;
/** How far beside the earlier line an end may be: about the width of a road and a weak fix. */
const BESIDE_M = 60;
/** A detour someone made that day is not the road. */
const mostFor = (straight) => straight * 1.6 + 200;

export function decodeLine(s) {
  const out = [];
  let i = 0, lat = 0, lng = 0;
  const next = () => {
    let r = 0, shift = 0, c;
    do { c = s.charCodeAt(i++) - 63; r |= (c & 31) << shift; shift += 5; } while (c >= 32);
    return r & 1 ? ~(r >> 1) : r >> 1;
  };
  while (i < s.length) {
    lat += next();
    lng += next();
    if (!Number.isFinite(lat) || !Number.isFinite(lng) || Math.abs(lat) > 9e6 || Math.abs(lng) > 18e6) return [];
    out.push([lat / 1e5, lng / 1e5]);
  }
  return out;
}
export function encode(points) {
  let out = "", la = 0, ln = 0;
  const put = (v) => { let n = v < 0 ? ~(v << 1) : v << 1; while (n >= 32) { out += String.fromCharCode((32 | (n & 31)) + 63); n >>= 5; } out += String.fromCharCode(n + 63); };
  for (const [lat, lng] of points) {
    const a = Math.round(lat * 1e5), b = Math.round(lng * 1e5);
    put(a - la); put(b - ln);
    [la, ln] = [a, b];
  }
  return out;
}
export const linesOf = (text) => String(text || "").split(" ").filter(Boolean).map(decodeLine).filter((l) => l.length);

const flat = (at) => { const x = 111320 * Math.cos((at[0] * Math.PI) / 180); return (p) => [(p[1] - at[1]) * x, (p[0] - at[0]) * 110540]; };
const metres = (a, b) => Math.hypot(...flat(a)(b));
const lengthOf = (l) => l.reduce((s, p, i) => (i ? s + metres(l[i - 1], p) : 0), 0);

/** The nearest place on [line] to [p]: how far, on which piece, and where. */
function nearest(p, line) {
  const xy = flat(p);
  let best = { m: Infinity };
  for (let i = 0; i + 1 < line.length; i++) {
    const [ax, ay] = xy(line[i]), [bx, by] = xy(line[i + 1]), dx = bx - ax, dy = by - ay, len = dx * dx + dy * dy;
    const t = len ? Math.min(1, Math.max(0, -(ax * dx + ay * dy) / len)) : 0, m = Math.hypot(ax + t * dx, ay + t * dy);
    if (m < best.m) best = { m, at: i + t };
  }
  return best;
}

/** The piece between [a] and [b] as an earlier trip went, or null. */
function pieceFrom(earlier, a, b) {
  const straight = metres(a, b);
  let best = null;
  for (const line of earlier) {
    const p = nearest(a, line);
    if (p.m > BESIDE_M) continue;
    const q = nearest(b, line);
    if (q.m > BESIDE_M) continue;
    const back = p.at > q.at, [from, to] = back ? [q.at, p.at] : [p.at, q.at], mid = line.slice(Math.floor(from) + 1, Math.floor(to) + 1);
    const way = [a, ...(back ? mid.reverse() : mid), b], m = lengthOf(way);
    if (m > mostFor(straight)) continue;
    // The one that was recorded best: no long steps of its own, and close to both ends.
    const step = way.reduce((s, x, i) => (i ? Math.max(s, metres(way[i - 1], x)) : 0), 0), worth = step + 2 * (p.m + q.m);
    if (!best || worth < best.worth) best = { way, m, worth, away: Math.max(0, ...way.map((x) => nearest(x, [a, b]).m)) };
  }
  return best;
}

/**
 * [text] is the recorded line, broken where there was no position; [breaks] says that these are
 * holes and not pauses. Gives the lines to draw, the straight guesses across holes and their
 * length, how far the holes are in a straight line, and how much longer the known roads are.
 */
export function mend(text, earlierTexts, breaks) {
  const lines = linesOf(text), out = [], guesses = [];
  if (!lines.length) return { lines: [], guesses: [], longer_m: 0, holes_m: 0, guess_m: 0 };
  const near = lines.flat(), box = [Math.min(...near.map((p) => p[0])), Math.max(...near.map((p) => p[0])), Math.min(...near.map((p) => p[1])), Math.max(...near.map((p) => p[1]))];
  const earlier = earlierTexts.flatMap(linesOf).filter((l) => l.length > 1 && l.some((p) => p[0] > box[0] - 0.01 && p[0] < box[1] + 0.01 && p[1] > box[2] - 0.01 && p[1] < box[3] + 0.01));
  let now = [lines[0][0]], longer = 0, holes = 0, guess = 0;
  const step = (a, b, broken) => {
    const m = metres(a, b), found = m >= LONG_M ? pieceFrom(earlier, a, b) : null;
    if (broken) holes += m;
    // Inside a line a long step is mostly a straight road, from which the points between were left
    // out. Only where the earlier trip bends away from it there was no position.
    if (found && (broken || found.away > 25)) {
      now.push(...found.way.slice(1));
      longer += found.m - m;
    } else if (broken && m >= 30) {
      if (now.length > 1) out.push(now);
      guesses.push([a, b]);
      guess += m;
      now = [b];
    } else now.push(b);
  };
  for (const [n, line] of lines.entries()) {
    if (n) {
      const a = now.at(-1);
      if (breaks) step(a, line[0], true);
      else {
        if (now.length > 1) out.push(now);
        now = [line[0]];
      }
    }
    for (let i = 1; i < line.length; i++) step(line[i - 1], line[i], false);
  }
  if (now.length > 1) out.push(now);
  return { lines: out.map(encode), guesses: guesses.map(encode), longer_m: Math.round(longer), holes_m: Math.round(holes), guess_m: Math.round(guess) };
}

/** Lines of the other trips, the newest first. */
export async function otherLines(DB, but) {
  const { results } = await DB.prepare(`SELECT track_polyline FROM rides WHERE status = 'closed' AND track_polyline IS NOT NULL AND id <> ? ORDER BY start_at DESC LIMIT 150`).bind(but).all();
  return (results || []).map((r) => r.track_polyline);
}

/** Each part of the line was broken by a hole, unless the trip was paused or went past midnight. */
export const onlyHoles = (text, gaps) => { const n = String(text || "").split(" ").filter(Boolean).length; return n > 1 && Number(gaps) >= n - 1; };

/** Time standing still cannot be more than what is left. Versions before 3.19.2 added it up wrongly. */
export const stoodOf = (r) => (r.idle_sec === null || r.idle_sec === undefined ? null : r.elapsed_sec === null || r.elapsed_sec === undefined ? r.idle_sec : Math.max(0, Math.min(r.idle_sec, r.elapsed_sec - (r.moving_sec || 0) - (r.paused_sec || 0))));
