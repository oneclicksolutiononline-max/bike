// The town behind the sign-in page, and the ride through it: drawn live, so it is sharp on every
// screen and needs no film. paint(ctx, seconds, width, height, tall, plan) draws one moment. The app
// draws the same town: flutter_app/lib/widgets/town.dart. What is changed here is changed there.
const INK = "#1d2227", GO = "#f26b2e", SOFT = "#ef7a47", LAND = "#e8e5de", ROOF = ["#dcd8cf", "#d7d2c8", "#e0ddd5"], WALL = "#cbc6bb", ROAD = "#fdfcfa", EDGE = "#d9d5cc", WATER = "#c3d8de", PARK = "#cfdcc4", TREE = "#b7caa9";
const { PI, sin, cos, min, max, hypot, atan2, floor, exp } = Math, TAU = PI * 2;
const clamp = (x, a = 0, b = 1) => min(b, max(a, x)), part = (t, a, b) => clamp((t - a) / (b - a)), mix = (a, b, k) => a + (b - a) * k;
const soft = (x) => x * x * x * (x * (6 * x - 15) + 10), out = (x) => 1 - (1 - x) ** 4;
const spring = (x, w = 13, d = 6.5) => (x <= 0 ? 0 : 1 - exp(-d * x) * (cos(w * x) + (d / w) * sin(w * x)));
let seed = 11;
const rnd = () => { seed = (seed * 16807) % 2147483647; return seed / 2147483647; };

// ---------- The town: a grid that has grown crooked ----------
const bend = (x, y) => [x + 46 * sin(y / 330 + 0.6) + 17 * sin(y / 131 + x / 420), y + 38 * sin(x / 360 - 0.4) + 14 * sin(x / 149 + y / 390)];
const lines = (gap, room, n) => { const a = [0]; for (let i = 1; i <= n; i++) { a.push(a[a.length - 1] + gap + rnd() * room); a.unshift(a[0] - gap - rnd() * room); } return a; };
const X = lines(128, 74, 9), Y = lines(104, 62, 11), wide = (i) => (i % 3 === 0 ? 27 : 17);
const river = (x) => -540 + 105 * sin(x / 410 + 1.1) + 34 * sin(x / 170);
const cells = [];
let names = [];
function build() {
  for (let i = 0; i < X.length - 1; i++) for (let j = 0; j < Y.length - 1; j++) {
    const x0 = X[i] + wide(i) / 2 + 5, x1 = X[i + 1] - wide(i + 1) / 2 - 5, y0 = Y[j] + wide(j) / 2 + 5, y1 = Y[j + 1] - wide(j + 1) / 2 - 5, mid = bend((x0 + x1) / 2, (y0 + y1) / 2);
    const c = { x: mid[0], y: mid[1], roofs: ROOF.map(() => new Path2D()), all: new Path2D(), park: null, trees: null, lanes: new Path2D() };
    const four = (p, a, b, e, f) => { [[a, b], [e, b], [e, f], [a, f]].forEach(([x, y], k) => { const q = bend(x, y); k ? p.lineTo(...q) : p.moveTo(...q); }); p.closePath(); };
    if (rnd() < 0.09) {
      c.park = new Path2D(); four(c.park, x0, y0, x1, y1); c.trees = new Path2D();
      for (let n = 0; n < 26; n++) { const q = bend(mix(x0 + 9, x1 - 9, rnd()), mix(y0 + 9, y1 - 9, rnd())), r = 4 + rnd() * 5; c.trees.moveTo(q[0] + r, q[1]); c.trees.arc(q[0], q[1], r, 0, TAU); }
    } else {
      const cut = (a, b, e, f, deep) => {
        const w = e - a, h = f - b;
        if (deep && (w > 52 || h > 52)) {
          const k = 0.38 + rnd() * 0.24, lane = deep > 3 ? 8 : 3.5;
          if (w > h) { const m = a + w * k; cut(a, b, m - lane / 2, f, deep - 1); cut(m + lane / 2, b, e, f, deep - 1); if (deep > 3) { const p = bend(m, b - 6), q = bend(m, f + 6); c.lanes.moveTo(...p); c.lanes.lineTo(...q); } }
          else { const m = b + h * k; cut(a, b, e, m - lane / 2, deep - 1); cut(a, m + lane / 2, e, f, deep - 1); }
          return;
        }
        if (rnd() < 0.13 || w < 9 || h < 9) return;
        const m = bend((a + e) / 2, (b + f) / 2);
        if (Math.abs(m[1] - river(m[0])) < 86) return;
        const s = rnd() * 4, path = c.roofs[floor(rnd() * 3)];
        four(path, a + s, b + rnd() * 3, e - rnd() * 3, f - s); four(c.all, a + s, b, e, f - s);
      };
      cut(x0, y0, x1, y1, 4);
    }
    cells.push(c);
  }
  const road = (p, at) => { for (let k = 0; k <= 120; k++) { const q = at(k / 120); k ? p.lineTo(...q) : p.moveTo(...q); } };
  streets = [17, 27].map((w) => { const p = new Path2D(); X.forEach((x, i) => wide(i) === w && road(p, (k) => bend(x, mix(Y[0], Y[Y.length - 1], k)))); Y.forEach((y, j) => wide(j) === w && road(p, (k) => bend(mix(X[0], X[X.length - 1], k), y))); return [w, p]; });
  water = new Path2D(); road(water, (k) => { const x = mix(-1900, 1900, k); return [x, river(x)]; });
  names = [["MG Road", 6, 0], ["Station Road", 9, 1], ["College Road", 12, 0], ["Market Road", 15, 1], ["Ring Road", 3, 1], ["Lake Road", 18, 0]];
}
let streets, water;

// ---------- The way: up, to the right, up again, to the pin ----------
let way = [], length = 0;
function plan() {
  const a = X[7], b = X[10], y1 = Y[14], corner = 40, pts = [], add = (x, y) => pts.push(bend(x + 0, y));
  for (let y = Y[20]; y > y1 + corner; y -= 6) add(a, y);
  for (let k = 0; k <= 12; k++) { const g = (k / 12) * (PI / 2); add(a + corner - corner * cos(g), y1 + corner - corner * sin(g)); }
  for (let x = a + corner; x < b - corner; x += 6) add(x, y1);
  for (let k = 0; k <= 12; k++) { const g = (k / 12) * (PI / 2); add(b - corner + corner * sin(g), y1 - corner + corner * cos(g)); }
  for (let y = y1 - corner; y > Y[7] + 40; y -= 6) add(b, y);
  way = pts.map((p) => [...p, 0]);
  for (let i = 1; i < way.length; i++) way[i][2] = length += hypot(way[i][0] - way[i - 1][0], way[i][1] - way[i - 1][1]);
}
function on(d) { // place and direction after d
  d = clamp(d, 0, length - 0.01);
  let a = 0, b = way.length - 1;
  while (b - a > 1) { const m = (a + b) >> 1; way[m][2] <= d ? (a = m) : (b = m); }
  const p = way[a], q = way[b], k = (d - p[2]) / (q[2] - p[2]);
  return [mix(p[0], q[0], k), mix(p[1], q[1], k), atan2(q[0] - p[0], p[1] - q[1])];
}
const heading = (d) => { let s = 0, c = 0; for (let i = -7; i <= 7; i++) { const g = on(d + i * 13)[2]; s += sin(g); c += cos(g); } return atan2(s, c); };

// ---------- What drives there, seen from above, drawn once ----------
const pics = {};
function pic(name, w, h, draw) { const k = 5, c = document.createElement("canvas"); c.width = w * k; c.height = h * k; const g = c.getContext("2d"); g.scale(k, k); g.translate(w / 2, h / 2); g.lineCap = g.lineJoin = "round"; draw(g); pics[name] = [c, w, h]; }
const box = (g, x, y, w, h, r, fill) => { g.beginPath(); g.roundRect(x, y, w, h, r); g.fillStyle = fill; g.fill(); };
const dot = (g, x, y, r, fill) => { g.beginPath(); g.arc(x, y, r, 0, TAU); g.fillStyle = fill; g.fill(); };
const fade = (g, x0, y0, x1, y1, ...c) => { const f = g.createLinearGradient(x0, y0, x1, y1); c.forEach((v, i) => f.addColorStop(i / (c.length - 1), v)); return f; };
function vehicles() {
  pic("bike", 60, 84, (g) => {
    g.save(); g.shadowColor = "rgb(30 34 38 / .42)"; g.shadowBlur = 22; g.shadowOffsetX = 12; g.shadowOffsetY = 16; box(g, -7, -30, 14, 60, 7, "#24282d"); g.restore();
    box(g, -4.4, 14, 8.8, 20, 4.2, "#17191c"); box(g, -3.9, -35, 7.8, 18, 3.9, "#17191c");
    for (let i = 0; i < 4; i++) { box(g, -3, -33 + i * 3.4, 6, 1, 0.5, "#33373c"); box(g, -3.3, 21 + i * 3.2, 6.6, 1, 0.5, "#33373c"); }
    box(g, 6, 6, 4.2, 21, 2.1, fade(g, 6, 0, 10.2, 0, "#6b7177", "#c3c8cc", "#777d83")); // exhaust
    box(g, -9, -8, 18, 15, 4, "#2b3035"); box(g, -10.5, -5, 21, 4, 2, "#565c62"); // engine
    g.strokeStyle = "#4b5157"; g.lineWidth = 2.2; g.beginPath(); g.moveTo(-5, -14); g.lineTo(-4.6, -27); g.moveTo(5, -14); g.lineTo(4.6, -27); g.stroke(); // fork
    box(g, -4.7, 20, 9.4, 11, 4, "#3a3f45"); box(g, -3.2, 28.5, 6.4, 2.6, 1.3, "#d5372a"); // tail and its light
    g.beginPath(); g.moveTo(-4.5, 24); g.quadraticCurveTo(-7, 12, -4.5, 3); g.lineTo(4.5, 3); g.quadraticCurveTo(7, 12, 4.5, 24); g.closePath(); g.fillStyle = "#23262a"; g.fill(); // seat
    g.beginPath(); g.moveTo(-4, 5); g.bezierCurveTo(-10, -2, -9.5, -15, 0, -16.5); g.bezierCurveTo(9.5, -15, 10, -2, 4, 5); g.closePath(); g.fillStyle = fade(g, -9, 0, 9, 0, "#d7dbde", "#ffffff", "#c9ced2"); g.fill(); // tank
    box(g, -1.6, -16, 3.2, 20, 1.6, GO); dot(g, 0, -8, 1.9, "#9aa0a6");
    g.strokeStyle = "#2a2e33"; g.lineWidth = 2.6; g.beginPath(); g.moveTo(-17, -12); g.quadraticCurveTo(-8, -19, 0, -18.5); g.quadraticCurveTo(8, -19, 17, -12); g.stroke(); // bars
    g.lineWidth = 1.2; g.beginPath(); g.moveTo(-13, -15.5); g.lineTo(-16, -21); g.moveTo(13, -15.5); g.lineTo(16, -21); g.stroke();
    for (const s of [-1, 1]) { g.beginPath(); g.ellipse(s * 16.8, -22, 3.6, 2.1, s * 0.250, 0, TAU); g.fillStyle = "#3d4349"; g.fill(); dot(g, s * 7.6, -21, 1.7, "#f0a02e"); }
    dot(g, 0, -22, 5.6, "#2a2e33"); g.beginPath(); g.arc(0, -23, 4.2, PI, TAU); g.fillStyle = "#fff6dc"; g.fill(); // lamp
    // the rider
    g.strokeStyle = "#39434e"; g.lineWidth = 7.4; for (const s of [-1, 1]) { g.beginPath(); g.moveTo(s * 4.5, 13); g.lineTo(s * 10, 1); g.stroke(); dot(g, s * 10.8, -3.5, 2.9, "#1c1f22"); }
    g.lineWidth = 6.4; g.strokeStyle = "#41505c"; for (const s of [-1, 1]) { g.beginPath(); g.moveTo(s * 10.5, 7); g.quadraticCurveTo(s * 17, 0, s * 15.5, -10); g.stroke(); dot(g, s * 15.6, -12, 3.1, "#1c1f22"); }
    g.beginPath(); g.ellipse(0, 9, 14, 8.8, 0, 0, TAU); g.fillStyle = fade(g, -14, 0, 14, 0, "#3b4954", "#536471", "#364049"); g.fill();
    box(g, -6.5, 9, 13, 7.2, 3.2, "#2f3a43"); box(g, -5, 13.2, 10, 1.3, 0.6, GO);
    dot(g, 0.8, 2.6, 9, "rgb(20 24 28 / .28)"); const h = g.createRadialGradient(-3, -2, 1, 0, 1, 9); h.addColorStop(0, "#ff9a62"); h.addColorStop(0.550, GO); h.addColorStop(1, "#c94b14"); dot(g, 0, 1, 8.5, h);
    box(g, -1.3, -7.3, 2.6, 16.4, 1.3, "rgb(255 255 255 / .9)"); g.beginPath(); g.ellipse(0, -5.3, 6.3, 2.5, 0, PI, TAU); g.fillStyle = "#15181b"; g.fill();
  });
  const car = (body, dark, roof) => (g) => {
    g.save(); g.shadowColor = "rgb(30 34 38 / .3)"; g.shadowBlur = 16; g.shadowOffsetX = 8; g.shadowOffsetY = 11; box(g, -11, -23, 22, 46, 7.5, body); g.restore();
    box(g, -11, -23, 22, 46, 7.5, fade(g, -11, 0, 11, 0, dark, body, dark)); box(g, -13, -9, 2.6, 4, 1.2, dark); box(g, 10.4, -9, 2.6, 4, 1.2, dark);
    g.beginPath(); g.moveTo(-8.8, -6); g.quadraticCurveTo(0, -13.5, 8.8, -6); g.lineTo(7.2, 0); g.lineTo(-7.2, 0); g.closePath(); g.fillStyle = "#3a444c"; g.fill();
    g.beginPath(); g.moveTo(-7.2, 13); g.lineTo(7.2, 13); g.lineTo(8.4, 17.5); g.quadraticCurveTo(0, 20, -8.4, 17.5); g.closePath(); g.fill();
    box(g, -8, -1, 16, 15, 3.5, roof); box(g, -9.5, -22.5, 5, 2.2, 1, "#fff8e2"); box(g, 4.5, -22.5, 5, 2.2, 1, "#fff8e2"); box(g, -9.5, 20.6, 5, 2, 1, "#c9463b"); box(g, 4.5, 20.6, 5, 2, 1, "#c9463b");
  };
  pic("white", 44, 66, car("#f6f6f4", "#d3d5d6", "#ffffff")); pic("grey", 44, 66, car("#8e979e", "#747d84", "#9da6ad")); pic("dark", 44, 66, car("#3b4248", "#2c3237", "#4a5259")); pic("blue", 44, 66, car("#6f8fa6", "#5a788e", "#7f9fb5"));
  pic("auto", 40, 54, (g) => {
    g.save(); g.shadowColor = "rgb(30 34 38 / .3)"; g.shadowBlur = 14; g.shadowOffsetX = 7; g.shadowOffsetY = 9; box(g, -9, -14, 18, 30, 6, "#2b3034"); g.restore();
    box(g, -1.9, -20, 3.8, 8, 1.9, "#17191c"); g.beginPath(); g.moveTo(-9.5, 15); g.lineTo(-9.5, -6); g.quadraticCurveTo(-7, -17.5, 0, -17.5); g.quadraticCurveTo(7, -17.5, 9.5, -6); g.lineTo(9.5, 15); g.quadraticCurveTo(0, 19, -9.5, 15); g.closePath(); g.fillStyle = "#33383c"; g.fill();
    g.beginPath(); g.moveTo(-6.8, -8); g.quadraticCurveTo(0, -15.5, 6.8, -8); g.lineTo(6.5, -5.5); g.lineTo(-6.5, -5.5); g.closePath(); g.fillStyle = "#8fa3ad"; g.fill(); box(g, -8.2, -5, 16.4, 19.5, 4.5, fade(g, -8, 0, 8, 0, "#e2ab22", "#f7ca46", "#dba31b")); box(g, -8.2, 4, 16.4, 1.2, 0.5, "#cf9a17");
  });
  pic("bus", 50, 110, (g) => {
    g.save(); g.shadowColor = "rgb(30 34 38 / .3)"; g.shadowBlur = 18; g.shadowOffsetX = 9; g.shadowOffsetY = 12; box(g, -13, -44, 26, 88, 5, "#c9543f"); g.restore();
    box(g, -13, -44, 26, 88, 5, fade(g, -13, 0, 13, 0, "#b84a37", "#d2614b", "#b84a37")); box(g, -11, -42.5, 22, 6, 2.5, "#3a444c"); box(g, -9.5, -26, 19, 13, 3, "#dcdedd"); box(g, -9.5, 12, 19, 13, 3, "#dcdedd"); box(g, -10, -4, 20, 8, 2, "#c05340");
  });
}
// axis, line, start, speed, what: they keep to the left, as in India
const TRAFFIC = [[1, 14, -1100, 86, "white"], [1, 14, 500, -74, "auto"], [0, 9, 700, -92, "grey"], [0, 9, -900, 70, "white"], [1, 12, -300, 98, "auto"], [1, 12, 800, -80, "dark"], [0, 6, 900, -88, "blue"], [0, 6, -500, 76, "auto"], [1, 9, -700, 84, "bus"], [1, 9, 300, -90, "white"], [0, 12, 300, -84, "auto"], [0, 12, -800, 92, "dark"],
  [1, 6, -200, 78, "grey"], [1, 6, 900, -86, "auto"], [1, 8, 120, 66, "auto"], [1, 5, -400, 72, "blue"], [0, 11, -650, 74, "white"], [1, 3, 200, -82, "bus"], [0, 8, -300, 70, "grey"], [1, 15, -200, 80, "dark"], [1, 17, 300, -76, "white"], [0, 3, 0, 85, "auto"], [1, 7, -560, -70, "white"]];
function driver([axis, line, from, speed, kind], t) {
  const a = axis ? X : Y, lo = a[0] + 60, span = a[a.length - 1] - 60 - lo, s = lo + (((from + speed * t - lo) % span) + span) % span, w = wide(line), left = (speed > 0 ? 1 : -1) * w * 0.23;
  const at = (v) => (axis ? bend(v, Y[line] - left) : bend(X[line] + left, v)), p = at(s), q = at(s + (speed > 0 ? 4 : -4));
  return [p[0], p[1], atan2(q[0] - p[0], p[1] - q[1]), kind];
}
const put = (g, name, x, y, a, k = 1) => { const [c, w, h] = pics[name]; g.save(); g.translate(x, y); g.rotate(a); g.drawImage(c, (-w / 2) * k, (-h / 2) * k, w * k, h * k); g.restore(); };

// ---------- The sign of My Bike: a pin with a wheel in it ----------
function drop(g, r, tail = 1) { // round at 0,0; its point at 1.63 r
  const y = max(r * 1.63 * tail, r), a = y > r * 1.02 ? Math.acos(r / y) : 0; g.beginPath();
  if (!a) { g.arc(0, 0, r, 0, TAU); return; }
  g.arc(0, 0, r, PI / 2 + a, PI / 2 - a + TAU); const e = r * 0.05; g.lineTo(e, y - e * 1.4); g.quadraticCurveTo(0, y, -e, y - e * 1.4); g.closePath();
}
function wheel(g, r, turn, open, dark, light) { // inside the pin
  if (open <= 0) return; const q = r * open;
  dot(g, 0, 0, q * 0.75, light); g.strokeStyle = dark; g.lineWidth = q * 0.165; g.beginPath(); g.arc(0, 0, q * 0.575, 0, TAU); g.stroke();
  g.save(); g.rotate(turn); g.lineCap = "round"; g.lineWidth = q * 0.075; for (let i = 0; i < 6; i++) { g.rotate(TAU / 6); g.beginPath(); g.moveTo(0, q * 0.1); g.lineTo(0, q * 0.47); g.stroke(); } g.restore(); dot(g, 0, 0, q * 0.125, dark); dot(g, 0, 0, q * 0.05, light);
}
const sign = (g, r, turn) => { drop(g, r); g.fillStyle = fade(g, 0, -r, 0, r * 1.6, "#ff7b3b", "#ea5a1c"); g.fill(); wheel(g, r, turn, 1, INK, "#fff"); };

// ---------- The moments ----------
/** The whole ride with the name, for whoever has to sign in; and the short one, for whoever is in. */
export const FULL = { ride: 1.42, stop: 4.3, lit: 5.5, end: 6.95, from: 0 }, SHORT = { ride: 1.05, stop: 2.2, lit: 99, end: 99, from: 0.62, out: 2.36 };
/** So long the pin takes to open. */
export const OPENS = 0.62;
let made = false;
export function make() { if (made) return; made = true; build(); plan(); vehicles(); }
function gone(t, m) { // how far along: at speed at once, and gently to a stand
  const x = clamp((t - m.ride + 0.3) / (m.stop - m.ride + 0.3)), k = m.from ? 0.25 : 0.52, s = x < k ? x : k + ((1 - k) * (1 - (1 - (x - k) / (1 - k)) ** 2.6)) / 2.6;
  return mix(m.from, 1, s / (k + (1 - k) / 2.6)) * length;
}

function town(g, t, W, H, unit, cam, pale, m) {
  g.fillStyle = LAND; g.fillRect(0, 0, W, H); g.save(); g.translate(cam.x, cam.y); g.scale(cam.z, cam.z); g.rotate(-cam.a); g.translate(-cam.at[0], -cam.at[1]);
  const far = hypot(W, H) / cam.z / 2 + hypot(cam.x - W / 2, cam.y - H / 2) / cam.z + 150, near = cells.filter((c) => hypot(c.x - cam.at[0], c.y - cam.at[1]) < far);
  g.lineCap = "butt"; g.lineJoin = "round"; g.strokeStyle = "#b5ced6"; g.lineWidth = 148; g.stroke(water); g.strokeStyle = WATER; g.lineWidth = 140; g.stroke(water);
  for (const c of near) if (c.park) { g.fillStyle = PARK; g.fill(c.park); g.fillStyle = TREE; g.fill(c.trees); }
  g.save(); g.translate(2.2, 3); g.fillStyle = WALL; for (const c of near) g.fill(c.all); g.restore();
  ROOF.forEach((f, i) => { g.fillStyle = f; for (const c of near) g.fill(c.roofs[i]); });
  g.strokeStyle = ROAD; g.lineWidth = 6; for (const c of near) g.stroke(c.lanes);
  for (const [w, p] of streets) { g.strokeStyle = EDGE; g.lineWidth = w + 2.4; g.stroke(p); } for (const [w, p] of streets) { g.strokeStyle = ROAD; g.lineWidth = w; g.stroke(p); }
  g.strokeStyle = "#e6e2da"; g.lineWidth = 1.3; g.setLineDash([11, 13]); g.stroke(streets[1][1]); g.setLineDash([]);
  g.font = "600 10px Inter, sans-serif"; g.textAlign = "center"; g.textBaseline = "middle"; g.fillStyle = "#98928a";
  for (const [text, line, axis] of names) for (let k = -2; k <= 2; k++) { const v = k * 430 + line * 21 - 200, p = axis ? bend(v, Y[line]) : bend(X[line % X.length], v), q = axis ? bend(v + 4, Y[line]) : bend(X[line % X.length], v - 4); g.save(); const way1 = atan2(q[1] - p[1], q[0] - p[0]); g.translate(p[0], p[1]); g.rotate(cos(way1 - cam.a) < -0.05 ? way1 + PI : way1); g.strokeStyle = ROAD; g.lineWidth = 4; g.strokeText(text, 0, 0); g.fillText(text, 0, 0); g.restore(); }
  if (pale) { g.restore(); g.fillStyle = `rgb(250 248 245 / ${pale})`; g.fillRect(0, 0, W, H); g.save(); g.translate(cam.x, cam.y); g.scale(cam.z, cam.z); g.rotate(-cam.a); g.translate(-cam.at[0], -cam.at[1]); }
  g.globalAlpha = 1 - pale; for (const d of TRAFFIC) { const [x, y, a, kind] = driver(d, t); if (hypot(x - cam.at[0], y - cam.at[1]) < far) put(g, kind, x, y, a, 0.62); } g.globalAlpha = 1;
  // the way still to go
  const d = gone(t, m), stop = length;
  if (stop - d > 6) { g.beginPath(); let first = true; for (const p of way) if (p[2] > d + 8) { first ? g.moveTo(p[0], p[1]) : g.lineTo(p[0], p[1]); first = false; } g.lineCap = "round"; g.strokeStyle = "rgb(29 34 39 / .16)"; g.lineWidth = 9; g.stroke(); g.strokeStyle = INK; g.lineWidth = 4.6; g.stroke(); const e = way[way.length - 1]; dot(g, e[0], e[1], 5.5, INK); }
  const [x, y, a] = on(d); g.restore();
  const eye = (px, py) => { const c = cos(-cam.a), s = sin(-cam.a), u = px - cam.at[0], v = py - cam.at[1]; return [cam.x + (u * c - v * s) * cam.z, cam.y + (u * s + v * c) * cam.z]; };
  const e = way[way.length - 1], up = on(length - 1)[2], goal = eye(e[0] + sin(up) * 74, e[1] - cos(up) * 74), pop = spring(t - m.stop + (m.from ? 0.75 : 0.9), 11, 7), r = 25 * cam.z;
  if (pop > 0) {
    const calm = part(t, m.lit, m.lit + 0.8), beat = (max(0, t - m.lit) / 2.6) % 1;
    if (calm) { g.save(); g.translate(goal[0], goal[1] + r * 1.63); g.scale(1, 0.42); g.beginPath(); g.arc(0, 0, r * (0.3 + 1.7 * out(beat)), 0, TAU); g.strokeStyle = `rgb(242 107 46 / ${0.55 * (1 - beat) * calm})`; g.lineWidth = 2.6 * unit; g.stroke(); g.restore(); }
    g.save(); g.translate(goal[0], goal[1] + r * 1.63); g.save(); g.scale(1, 0.32); dot(g, 0, 0, r * 0.62 * pop, "rgb(29 34 39 / .2)"); g.restore(); g.scale(pop, pop); g.translate(0, -r * 1.63); sign(g, r, t * 1.1); g.restore();
  }
  const b = eye(x, y); put(g, "bike", b[0], b[1], a - cam.a, cam.z * mix(0.92, 0.8, part(t, m.stop - 0.5, m.stop)));
  return [...goal, r];
}

/** Draws a moment and says where the pin stands: [x, y, size]. [held] is how long the wheel has waited. */
export function paint(g, t, W, H, tall, m = FULL, held = 0) {
  const unit = clamp(min(W, H * 0.9) / 420, 0.85, 2), cx = W / 2, cy = H / 2;
  const showing = t >= m.ride + 0.05;
  let at = [cx, cy, 25];
  if (showing) {
    // the eye follows the bike with its way upwards, waits at the pin, then moves aside for the form
    const d = gone(t, m), [x, y] = on(d), a = heading(d + 40), rest = soft(part(t, m.stop - 0.85, m.stop + (m.from ? 0.1 : 0.3))), side = soft(part(t, m.lit - 0.3, m.lit + 0.8));
    const e = way[way.length - 1], up = heading(length), pinAt = [e[0] + sin(up) * 74, e[1] - cos(up) * 74], z = unit * mix(mix(1.5, 1.32, part(t, m.ride, m.stop - 1)), mix(1.55, tall ? 1.05 : 1.22, side), rest);
    const word = m.from ? 0 : tall ? 62 * unit : 74 * unit, home = tall ? [W * 0.5, H * 0.165] : [W * 0.33, H * 0.46];
    const cam = { at: [mix(x, pinAt[0], rest), mix(y, pinAt[1], rest)], a, z, x: mix(mix(cx, cx - word, rest), home[0], side), y: mix(mix(cy + H * 0.1, cy - 8 * unit, rest), home[1], side) };
    const pale = m.from ? 0 : 0.93 * soft(part(t, m.stop - 0.5, m.stop + 0.18)) * (1 - soft(part(t, m.lit - 0.35, m.lit + 0.45)));
    const goal = (at = town(g, t, W, H, unit, cam, pale, m));
    if (t < m.lit) { const f = g.createLinearGradient(0, 0, 0, H * 0.3); f.addColorStop(0, `rgb(240 237 231 / ${0.85 * (1 - pale)})`); f.addColorStop(1, "rgb(240 237 231 / 0)"); g.fillStyle = f; g.fillRect(0, 0, W, H * 0.3); }
    // the name
    const leave = 1 - part(t, m.lit - 0.36, m.lit - 0.1);
    if (!m.from && t > m.stop - 0.2 && leave > 0) {
      const size = 45 * unit, x0 = goal[0] + 49 * unit, y0 = goal[1] - 1 * unit; g.save(); g.textBaseline = "alphabetic"; g.textAlign = "left"; g.font = `800 ${size}px Inter, sans-serif`; let u = x0;
      [..."My Bike"].forEach((c, i) => { const k = part(t, m.stop - 0.12 + i * 0.04, m.stop + 0.28 + i * 0.04); g.globalAlpha = k * leave; g.fillStyle = INK; g.fillText(c, u - (1 - out(k)) * 20 * unit, y0 + size * 0.24); u += g.measureText(c).width - size * 0.035; });
      const wide1 = u - x0, s2 = 13 * unit; g.font = `700 ${s2}px Inter, sans-serif`; const L = [..."STUDIO"], ws = L.map((c) => g.measureText(c).width), gap = (wide1 * 0.985 - ws.reduce((p, c) => p + c, 0)) / (L.length - 1); u = x0 + 2 * unit;
      L.forEach((c, i) => { const k = part(t, m.stop + 0.08 + i * 0.035, m.stop + 0.38 + i * 0.035); g.globalAlpha = k * leave; g.fillStyle = GO; g.fillText(c, u, y0 + size * 0.24 + 24 * unit + (1 - out(k)) * 8 * unit); u += ws[i] + min(gap, 24 * unit); }); g.restore();
    }
  }
  // ---------- the opening: a dot, a wheel, a pin, and through it the town
  if (t < m.ride + 0.9) {
    const R = 44 * unit, grow = spring(t - 0.08, 15, 9) * (1 - 0.13 * sin(PI * part(t, m.ride - 0.2, m.ride + 0.07))), open = out(part(t, 0.28, 0.76)), tail = t >= 0.6, long = 0.613 + 0.387 * spring(t - 0.6, 17, 10), turn = -5.6 * (1 - out(part(t, 0.28, 1.25))) + (max(0, t - 0.95) + held) * 1.1;
    const k = part(t, m.ride + 0.05, m.ride + 0.72), big = mix(1, (hypot(W, H) / R) * 1.25, k ** 3.2);
    g.save(); g.beginPath(); g.rect(0, 0, W, H);
    if (showing) { // the pin has become a window
      const r = R * big, y = r * 1.63, a = Math.acos(r / y), hole = new Path2D(), oy = cy - r * 0.18 * (1 - k); hole.rect(0, 0, W, H); hole.moveTo(cx + r * cos(PI / 2 + a), oy + r * sin(PI / 2 + a)); hole.arc(cx, oy, r, PI / 2 + a, PI / 2 - a + TAU); hole.lineTo(cx, oy + y); hole.closePath();
      g.fillStyle = SOFT; g.fill(hole, "evenodd"); g.restore(); return at;
    }
    g.fillStyle = SOFT; g.fill(); if (grow > 0.01) { g.translate(cx, cy - R * 0.18); g.scale(grow, grow); drop(g, R, tail ? long : 0); g.fillStyle = INK; g.fill(); wheel(g, R, turn, open, INK, SOFT); } g.restore();
  }
  return at;
}

/** The pin opens, and through it one sees what lies under the drawing. [k] goes from 0 to 1. */
export function reveal(g, [x, y, r], k, W, H) {
  const press = 1 - 0.14 * sin(PI * part(k, 0, 0.3)), q = part(k, 0.2, 1), big = r * press * mix(1, (hypot(max(x, W - x), max(y, H - y)) / r) * 1.75, q ** 2.6);
  g.save(); g.translate(x, y); g.globalAlpha = part(k, 0.1, 0.3); g.globalCompositeOperation = "destination-out"; drop(g, big); g.fillStyle = "#000"; g.fill(); g.restore();
}
