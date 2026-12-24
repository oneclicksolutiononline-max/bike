// Makes the booklet as A4 PDF files, in its three languages, upright and across:
//   node scripts/book/make_pdf.mjs <folder> [en,hi,mr] [portrait,landscape]
// Text and pictures are those of the app (flutter_app/assets/book), the words on its buttons come
// from flutter_app/assets/lang, and "What is new" from the app itself. Needs Playwright with Chromium.
// It fails when something is missing or does not fit on its page.
import fs from "node:fs";
import path from "node:path";
import { createRequire } from "node:module";
import { fileURLToPath } from "node:url";

const here = path.dirname(fileURLToPath(import.meta.url)), app = path.resolve(here, "../../flutter_app");
const [out = ".", langs = "en,hi,mr", ways = "portrait,landscape"] = process.argv.slice(2);
const read = (f) => fs.readFileSync(path.join(app, f), "utf8"), file = (f) => `file://${path.isAbsolute(f) ? f : path.join(app, f)}`;
const safe = (s) => s.replace(/[&<>"]/g, (c) => `&#${c.charCodeAt(0)};`);
const version = /^version: ([\d.]+)\+/m.exec(read("pubspec.yaml"))[1];

export function book(lang) {
  const names = {}, chapters = [], topics = {};
  let topic = null;
  for (const line of read(`assets/book/${lang}.txt`).trim().split("\n")) {
    const [mark, rest] = [line[0], line.slice(2)], [id, ...words] = rest.split(" "), said = words.join(" ");
    if (mark === "@" && line[1] === " ") names[id] = said;
    else if (mark === "=" && line[1] === " ") chapters.push({ id, title: said, topics: [] });
    else if (mark === "#" && line[1] === " ") chapters.at(-1).topics.push((topic = topics[id] = { id, title: said, chapter: chapters.at(-1).title, steps: [] }));
    else if (mark === "-" && line[1] === " ") topic.steps.push(rest);
    else if (mark === "!" && line[1] === " ") topic.tip = rest;
    else topic.about = line;
  }
  for (const line of read("assets/book/topics.txt").trim().split("\n")) {
    if (/^[#=]/.test(line)) continue;
    const [id, pictures] = line.split("|").map((x) => x.trim());
    if (!topics[id]) throw new Error(`${lang}: nothing about ${id}`);
    topics[id].pictures = pictures === "-" ? [] : pictures.split(",").map((x) => `assets/book/${lang}/${x.trim()}.webp`);
    for (const p of topics[id].pictures) if (!fs.existsSync(path.join(app, p))) throw new Error(`${p} is missing`);
  }
  const en = read("assets/lang/en.txt").trimEnd().split("\n"), own = read(`assets/lang/${lang}.txt`).trimEnd().split("\n");
  const word = (w) => own[en.indexOf(w)] ?? w;
  const block = /static const lines = \[([\s\S]*?)\];/.exec(read("lib/guide/whats_new.dart"))[1];
  const news = [...block.matchAll(/'((?:[^'\\]|\\.)*)'/g)].map((m) => word(m[1].replaceAll("\\'", "'")));
  return { lang, names, chapters, word, news };
}

function html(b, way) {
  const { names: n, chapters, word } = b, text = (s) => safe(s).replace(/\{([^}]+)\}/g, (_, w) => `<b class="key">${safe(word(w))}</b>`);
  const foot = (no) => `<footer><span class="logo"><img src="${file("assets/bike/icon.webp")}">My Bike</span><span class="by">${n.by}</span><span class="no">${no}</span></footer>`;
  const phone = (p) => `<div class="phone"><img src="data:image/webp;base64,${fs.readFileSync(path.join(app, p)).toString("base64")}"></div>`;
  const all = chapters.flatMap((c) => c.topics);
  let no = 2;
  const pageOf = Object.fromEntries(all.map((t) => [t.id, ++no]));
  const newsAt = ++no;
  const topic = (t) => `<section class="page topic pics${t.pictures.length}" id="${t.id}"><header>${safe(t.chapter)}</header>
    <div class="fit"><div class="lead"><h1>${safe(t.title)}</h1><p class="about">${text(t.about)}</p></div>
    ${t.id === "about" ? `<img class="hero" src="${file("assets/bike/bike.webp")}">` : ""}
    ${t.pictures.length ? `<div class="phones">${t.pictures.map(phone).join("")}</div>` : ""}
    <div class="how"><h2>${t.id === "about" ? n.can : t.id.startsWith("fix_") ? n.check : n.steps}</h2><ol>${t.steps.map((s) => `<li><span>${text(s)}</span></li>`).join("")}</ol>
    ${t.tip ? `<aside><b>${n.tip}</b><p>${text(t.tip)}</p></aside>` : ""}</div></div>${foot(pageOf[t.id])}</section>`;
  return `<!doctype html><html lang="${b.lang}"><head><meta charset="utf-8"><title>My Bike: ${safe(n.sub)}</title><style>
  @font-face { font-family: Inter; src: url(${file("assets/fonts/Inter.ttf")}); font-weight: 100 900; }
  @font-face { font-family: Deva; src: url(${file(path.join(here, "fonts/NotoSansDevanagari-Regular.ttf"))}); font-weight: 100 599; }
  @font-face { font-family: Deva; src: url(${file(path.join(here, "fonts/NotoSansDevanagari-Bold.ttf"))}); font-weight: 600 900; }
  @page { size: A4 ${way}; margin: 0; }
  :root { --ink: #14181c; --soft: #59616a; --line: #dde1e5; --paper: #fff; --cool: #eceff2; --warm: #ff5a1f; --deep: #c43c08; }
  * { box-sizing: border-box; margin: 0; }
  body { font: 11.5pt/1.5 Inter, Deva, sans-serif; color: var(--ink); -webkit-print-color-adjust: exact; print-color-adjust: exact; }
  .page { position: relative; width: ${way === "portrait" ? "210mm; height: 297mm" : "297mm; height: 210mm"}; overflow: hidden; break-after: page; padding: 13mm 16mm 24mm; background: var(--paper); }
  .page:last-child { break-after: auto; }
  header { font-size: 9.5pt; color: var(--soft); height: 8mm; }
  footer { position: absolute; left: 16mm; right: 16mm; bottom: 9mm; height: 9mm; display: grid; grid-template-columns: 1fr 1fr 1fr; align-items: center; border-top: .3mm solid var(--line); padding-top: 3mm; font-size: 9pt; color: var(--soft); }
  .logo { display: flex; align-items: center; gap: 2mm; color: var(--ink); font-weight: 650; } .logo img { width: 6.4mm; height: 6.4mm; border-radius: 1.5mm; }
  .by { text-align: center; } .no { text-align: end; font-variant-numeric: tabular-nums; color: var(--ink); font-weight: 600; }
  h1 { font-size: 29pt; line-height: 1.12; letter-spacing: -.028em; font-weight: 720; text-wrap: balance; }
  :lang(hi) h1, :lang(mr) h1, h1:lang(hi), h1:lang(mr) { line-height: 1.3; letter-spacing: -.01em; }
  .about { font-size: 12.5pt; line-height: 1.5; color: #333a41; margin-top: 3.5mm; max-width: 165mm; }
  h2 { font-size: 13pt; letter-spacing: -.01em; margin-bottom: 2.5mm; }
  ol { list-style: none; padding: 0; counter-reset: s; }
  li { counter-increment: s; display: grid; grid-template-columns: 8.6mm 1fr; gap: 3.2mm; padding: 2.5mm 0; border-top: .25mm solid var(--line); break-inside: avoid; }
  li::before { content: counter(s); width: 7.6mm; height: 7.6mm; border-radius: 50%; background: var(--warm); color: #1a0a03; font-weight: 700; font-size: 10.5pt; display: grid; place-items: center; }
  li span { padding-top: .5mm; }
  .key { font-weight: 680; color: var(--deep); }
  aside { margin-top: 4mm; background: #15212b; color: #fff; border-radius: 4mm; padding: 4.2mm 5mm; font-size: 11pt; } aside b { color: #ff9c70; display: block; margin-bottom: .6mm; } aside .key { color: #fff; display: inline; }
  .phone { background: #0f1316; border-radius: 7mm; padding: 1.7mm; } .phone img { display: block; width: 100%; border-radius: 5.4mm; }
  .phones { display: flex; gap: 7mm; background: var(--cool); border-radius: 7mm; padding: 7mm; justify-content: center; align-items: center; }
  .hero { display: block; width: 100%; height: 58mm; object-fit: contain; background: linear-gradient(#e7ebee, #f7f8f9); border-radius: 7mm; }
  ${way === "portrait" ? `
  .fit { height: 252mm; display: grid; align-content: start; gap: 7mm; }
  .pics1 .fit { grid-template-columns: 91mm 1fr; column-gap: 8mm; } .pics1 .lead { grid-column: 1 / -1; } .phone { width: 78mm; } .pics1 .phones { padding: 6.5mm; } .pics1 li { padding: 3.2mm 0; } .pics1 .phones { align-self: start; }
  .pics2 .phone { width: 59mm; } .pics2 .phones { gap: 12mm; padding: 6mm; } .pics2 li { padding: 1.7mm 0; } .pics2 .fit { gap: 5mm; } .pics2 .about { font-size: 11.5pt; }
  .pics2 ol { display: grid; grid-template-columns: 1fr 1fr; column-gap: 8mm; } .pics2 .how { font-size: 10.5pt; line-height: 1.42; }
  .pics0 li { padding: 4.6mm 0; font-size: 13pt; } .pics0 .about { font-size: 13.5pt; } .pics0 aside { font-size: 12.5pt; }` : `
  .fit { height: 165mm; display: grid; grid-template-columns: 1fr auto; column-gap: 11mm; grid-template-rows: auto 1fr; row-gap: 4mm; }
  .lead { grid-column: 1; } .how { grid-column: 1; } .phones { grid-column: 2; grid-row: 1 / span 2; align-self: start; padding: 5mm; } .phone { width: 69mm; }
  .pics2 .phone { width: 62mm; } .pics2 .phones { gap: 5mm; } .pics2 .how { font-size: 10.4pt; line-height: 1.4; } .pics2 .about { font-size: 11pt; } .pics2 h1 { font-size: 24pt; }
  li { padding: 1.7mm 0; } aside { margin-top: 2.5mm; padding: 3mm 4.5mm; } h1 { font-size: 26pt; } .about { font-size: 11.8pt; margin-top: 2.4mm; }
  .pics0 .fit { grid-template-columns: 1fr; } .pics0 ol { display: grid; grid-template-columns: 1fr 1fr; column-gap: 11mm; } .pics0 li { padding: 3mm 0; }
  .hero { grid-row: auto; height: 48mm; }`}
  .cover { background: #15212b; color: #fff; padding: 0; }
  .cover .top { position: absolute; left: 16mm; right: 16mm; top: 14mm; display: flex; justify-content: space-between; align-items: center; font-size: 12pt; font-weight: 600; }
  .cover .top .logo { color: #fff; font-size: 13pt; } .cover .top .logo img { width: 12mm; height: 12mm; border-radius: 2.8mm; }
  .cover .word { position: absolute; left: 0; right: 0; text-align: center; font-weight: 800; letter-spacing: -.07em; line-height: .8; color: var(--warm); white-space: nowrap; }
  .cover .bike { position: absolute; left: 50%; transform: translateX(-50%); }
  .cover .floor { position: absolute; left: 0; right: 0; bottom: 0; background: #fff; color: var(--ink); padding: 12mm 16mm 12mm; }
  .cover h1 { font-size: ${way === "portrait" ? 40 : 34}pt; } .cover .floor p { font-size: 13.5pt; color: #333a41; margin-top: 3mm; max-width: 150mm; } .cover small { display: flex; justify-content: space-between; margin-top: 8mm; font-size: 10.5pt; color: var(--soft); } .cover small b { color: var(--ink); }
  ${way === "portrait" ? ".cover .word { top: 62mm; font-size: 168pt; } .cover .bike { top: 74mm; width: 190mm; }" : ".cover .word { top: 33mm; font-size: 172pt; } .cover .bike { top: 32mm; width: 160mm; }"}
  .contents h1 { margin-bottom: 6mm; } .contents .cols { columns: ${way === "portrait" ? 2 : 3}; column-gap: 11mm; }
  .contents .ch { break-inside: avoid; margin-bottom: ${way === "portrait" ? 4 : 3.6}mm; } .contents h2 { color: var(--deep); font-size: 12pt; margin-bottom: 1mm; }
  .contents a { display: flex; justify-content: space-between; gap: 4mm; color: inherit; text-decoration: none; font-size: 10.3pt; line-height: 1.35; padding: ${way === "portrait" ? .92 : .7}mm 0; border-bottom: .2mm solid var(--line); } .contents a span:last-child { font-variant-numeric: tabular-nums; color: var(--soft); }
  .news { background: var(--cool); } .news ol { margin-top: 8mm; } .news li { font-size: 13.5pt; padding: 4.4mm 0; border-color: #cfd5da; } .news p.end { margin-top: 9mm; color: var(--soft); }
  </style></head><body>
  <section class="page cover"><div class="top"><span class="logo"><img src="${file("assets/bike/icon.webp")}">My Bike</span><span>${n.by}</span></div>
    <div class="word">My Bike</div><img class="bike" src="${file("assets/bike/bike.webp")}">
    <div class="floor"><h1>${safe(n.sub)}</h1><p>${safe(n.promise)}</p><small><span>${safe(n.made.replace("{}", version))}</span><b>${n.by}</b></small></div></section>
  <section class="page contents"><h1>${safe(n.contents)}</h1><div class="cols">${chapters.map((c) => `<div class="ch"><h2>${safe(c.title)}</h2>${c.topics.map((t) => `<a href="#${t.id}"><span>${safe(t.title)}</span><span>${pageOf[t.id]}</span></a>`).join("")}</div>`).join("")}<div class="ch"><a href="#news"><span>${safe(n.new)}</span><span>${newsAt}</span></a></div></div>${foot(2)}</section>
  ${all.map(topic).join("\n")}
  <section class="page news" id="news"><header>${safe(n.made.replace("{}", version))}</header><h1>${safe(n.new)}</h1><ol>${b.news.map((x) => `<li><span>${safe(x)}</span></li>`).join("")}</ol><p class="end">${text(n.print)}</p>${foot(newsAt)}</section>
  </body></html>`;
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const { chromium } = createRequire(import.meta.url)("playwright"), browser = await chromium.launch();
  fs.mkdirSync(out, { recursive: true });
  await Promise.all(langs.split(",").flatMap((l) => ways.split(",").map(async (way) => {
    const page = await browser.newPage(), src = path.join(out, `.book-${l}-${way}.html`);
    fs.writeFileSync(src, html(book(l), way));
    await page.goto(`file://${path.resolve(src)}`);
    await page.evaluate(() => document.fonts.ready);
    // A PDF keeps a JPEG as it is; anything else would make it four times as large.
    await page.evaluate(() => Promise.all([...document.querySelectorAll(".phone img")].map(async (i) => {
      await i.decode();
      const c = Object.assign(document.createElement("canvas"), { width: i.naturalWidth, height: i.naturalHeight });
      c.getContext("2d").drawImage(i, 0, 0);
      i.src = c.toDataURL("image/jpeg", 0.86);
      await i.decode();
    })));
    // Longer words need a little less size. Whatever still sticks out is an error.
    const wrong = await page.evaluate(() => {
      const bad = [];
      for (const s of document.querySelectorAll(".page")) {
        const box = s.querySelector(".fit"), end = () => (box ? box.scrollHeight - box.clientHeight : Math.max(...[...s.children].filter((e) => e.tagName !== "FOOTER").map((e) => e.getBoundingClientRect().bottom)) - (s.querySelector("footer")?.getBoundingClientRect().top ?? 1e9));
        for (let k = 1; end() > 1 && k > 0.8; k -= 0.02) for (const e of s.querySelectorAll(".about, .how, .how li, aside, .cols, .cols a, .news li")) { e.dataset.size ??= parseFloat(getComputedStyle(e).fontSize); e.style.fontSize = `${e.dataset.size * k}px`; }
        if (end() > 1) bad.push(`${s.id || s.className}: ${Math.round(end())} px too long`);
        for (const i of s.querySelectorAll("img")) if (!i.naturalWidth) bad.push(`${s.id}: no picture ${i.src}`);
      }
      return bad;
    });
    if (wrong.length) throw new Error(`${l} ${way}: ${wrong.join("; ")}`);
    const to = path.join(out, `MyBike-guide-${l}-${way}.pdf`);
    await page.pdf({ path: to, preferCSSPageSize: true, printBackground: true, tagged: true, outline: false });
    if (process.env.PICTURES) for (const [i, s] of (await page.$$(".page")).entries()) if (!process.env.ONLY || process.env.ONLY.split(",").includes(String(i + 1))) await s.screenshot({ path: path.join(process.env.PICTURES, `${l}-${way}-${String(i + 1).padStart(2, "0")}.png`) });
    fs.rmSync(src);
    console.log(`${path.basename(to)}  ${(fs.statSync(to).size / 1e6).toFixed(1)} MB`);
    await page.close();
  })));
  await browser.close();
}
