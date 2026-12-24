// Writes public/privacy.html from the texts that the app shows (flutter_app/assets/legal), so that
// both always say the same: node app/scripts/build-legal.mjs
import fs from "node:fs";
import { fileURLToPath } from "node:url";

const at = (p) => new URL(p, import.meta.url), LANGS = { en: "English", hi: "हिन्दी", mr: "मराठी", ur: "اردو" };
const safe = (s) => s.replace(/[&<>"]/g, (c) => `&#${c.charCodeAt(0)};`);
export function render(read = (l) => fs.readFileSync(at(`../../flutter_app/assets/legal/${l}.txt`), "utf8")) {
  const part = (l) => {
    const names = {}, out = [];
    let list = false;
    const end = () => { if (list) out.push("</ul>"); list = false; };
    for (const line of read(l).trim().split("\n")) {
      const rest = safe(line.slice(2));
      if (line.startsWith("@ ")) { const [k, ...w] = rest.split(" "); names[k] = w.join(" "); continue; }
      if (line.startsWith("- ")) { if (!list) out.push("<ul>"); list = true; out.push(`<li>${rest}</li>`); continue; }
      end();
      if (line.startsWith("# ")) out.push(`<h2${out.some((x) => x.startsWith("<h2")) ? ` id="terms-${l}"` : ""}>${rest}</h2>`);
      else if (line.startsWith("= ")) out.push(`<h3>${rest}</h3>`);
      else out.push(`<p>${safe(line)}</p>`);
    }
    end();
    return `<article lang="${l}" dir="${l === "ur" ? "rtl" : "ltr"}"><h1>${names.title}</h1><p class="since">${names.since}</p>${out.join("\n")}
<form><h2>${names.write}</h2><label>${names.email}<input name="email" type="email" required maxlength="120" autocomplete="email"></label><label>${names.text}<textarea name="text" rows="5" required minlength="3" maxlength="4000"></textarea></label><div class="check"></div><button>${names.send}</button><p class="say" role="status" data-sent="${names.sent}" data-failed="${names.failed}"></p></form></article>`;
  };
  return `<!doctype html>
<!-- Written by app/scripts/build-legal.mjs. Change flutter_app/assets/legal instead. -->
<html lang="en" data-l="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'self' https://challenges.cloudflare.com; frame-src https://challenges.cloudflare.com; style-src 'unsafe-inline'; img-src 'self'; connect-src 'self'; base-uri 'none'; form-action 'none'">
<meta name="description" content="What My Bike keeps, who gets it, how to delete it, and the terms of use.">
<title>My Bike: Privacy and terms</title>
<link rel="icon" href="/mybike.webp">
<style>
  :root { color-scheme: light dark; --bg: #e8ebee; --card: #fff; --text: #111315; --muted: #555b62; --accent: #ff5a1f; --line: #d9dde2; --field: #eef0f3; }
  @media (prefers-color-scheme: dark) { :root { --bg: #08090a; --card: #17191c; --text: #f3f4f5; --muted: #a9afb7; --line: #2a2e33; --field: #23272c; } }
  * { box-sizing: border-box; }
  body { margin: 0; background: var(--bg); color: var(--text); font: 17px/1.6 system-ui, -apple-system, "Segoe UI", Roboto, "Noto Sans Devanagari", "Noto Nastaliq Urdu", sans-serif; }
  main { max-width: 740px; margin: 0 auto; padding: 18px 16px 56px; }
  .top { display: flex; justify-content: space-between; align-items: center; gap: 12px; margin-bottom: 14px; }
  .top b { display: flex; align-items: center; gap: 11px; font-size: 18px; } .top img { border-radius: 11px; }
  select, input, textarea { font: inherit; color: var(--text); background: var(--field); border: 1px solid var(--line); border-radius: 13px; padding: 11px 13px; min-height: 46px; }
  select { background: var(--card); }
  article { display: none; background: var(--card); border-radius: 26px; padding: 26px clamp(18px, 5vw, 40px) 34px; }
  [data-l=en] [lang=en], [data-l=hi] [lang=hi], [data-l=mr] [lang=mr], [data-l=ur] [lang=ur] { display: block; }
  h1 { font-size: clamp(29px, 6vw, 40px); line-height: 1.2; letter-spacing: -.02em; margin: 0; }
  .since { color: var(--muted); margin: 6px 0 0; }
  h2 { font-size: 26px; line-height: 1.3; margin: 38px 0 6px; padding-top: 26px; border-top: 1px solid var(--line); }
  h3 { font-size: 18px; margin: 24px 0 2px; } p { margin: 4px 0; } ul { margin: 6px 0; padding-inline-start: 22px; } li { margin: 6px 0; }
  form { display: grid; gap: 14px; } label { display: grid; gap: 6px; font-weight: 600; }
  button { font: inherit; font-weight: 700; justify-self: start; border: 0; border-radius: 28px; min-height: 50px; padding: 0 30px; background: var(--accent); color: #1a0a03; cursor: pointer; }
  button:disabled { opacity: .5; } :focus-visible { outline: 3px solid var(--text); outline-offset: 2px; }
</style>
</head>
<body>
<main>
<div class="top"><b><img src="/mybike.webp" alt="" width="42" height="42">My Bike</b><select id="lang" aria-label="Language">${Object.entries(LANGS).map(([c, n]) => `<option value="${c}">${n}</option>`).join("")}</select></div>
${Object.keys(LANGS).map(part).join("\n")}
</main>
<script src="/privacy.js"></script>
</body>
</html>
`;
}
if (process.argv[1] === fileURLToPath(import.meta.url)) fs.writeFileSync(at("../public/privacy.html"), render());
