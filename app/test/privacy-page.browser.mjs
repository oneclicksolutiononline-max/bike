// The privacy page in a real browser: a message with Cloudflare's check, which is played here.
//   node app/test/privacy-page.browser.mjs      (needs Playwright with Chromium)
import assert from "node:assert/strict";
import { createRequire } from "node:module";
import { serve } from "./studio-server.mjs";

const { chromium } = createRequire(import.meta.url)("playwright");
const { url, close } = await serve();
console.log = () => {};
const browser = await chromium.launch(), say = (t) => process.stdout.write(`${t}\n`);
const PLAY = `let n = 0; window.turnstile = { render: (el, o) => { window.asked = { key: o.sitekey, action: o.action }; el.textContent = "check"; return "w1"; }, getResponse: () => (window.solved ? "tok" + n : undefined), reset: () => { n++; } };`;

async function open(check, o = {}) {
  const p = await (await browser.newContext({ viewport: { width: 390, height: 800 }, locale: "mr-IN" })).newPage(), sent = [], wrong = [];
  p.setDefaultTimeout(6000);
  p.on("pageerror", (e) => wrong.push(e.message));
  p.on("console", (m) => m.type() === "error" && !/status of 4/.test(m.text()) && wrong.push(m.text()));
  let loaded = 0;
  await p.route("https://challenges.cloudflare.com/**", (r) => { loaded++; return o.blocked ? r.abort() : r.fulfill({ contentType: "text/javascript", body: PLAY }); });
  await p.route("**/api/contact", (r) => {
    if (r.request().method() === "GET") return r.fulfill({ json: { ok: true, check } });
    sent.push(r.request().postDataJSON());
    return r.fulfill({ status: 201, json: { ok: true } });
  });
  await p.goto(`${url}/privacy.html`);
  const form = p.locator('article[lang="mr"] form');
  return { p, form, sent, wrong, loaded: () => loaded, write: async () => { await form.locator("input").fill("a@b.in"); await form.locator("textarea").fill("माझा डेटा काढा"); } };
}
try {
  const a = await open("0xKEY");
  assert.equal(a.loaded(), 0, "nothing of Cloudflare's before someone writes");
  await a.write();
  await a.form.locator("button").click();
  await a.p.waitForFunction(() => window.asked);
  assert.deepEqual(await a.p.evaluate(() => window.asked), { key: "0xKEY", action: "contact" });
  assert.equal(a.sent.length, 0, "it waits for the check");
  await a.p.evaluate(() => { window.solved = true; });
  await a.p.waitForFunction(() => !document.querySelector('article[lang="mr"] form button').disabled);
  assert.deepEqual(a.sent, [{ email: "a@b.in", text: "माझा डेटा काढा", check: "tok0" }]);
  assert.ok((await a.form.locator(".say").textContent()).length > 3);
  await a.write();
  await a.form.locator("button").click();
  await a.p.waitForFunction(() => !document.querySelector('article[lang="mr"] form button').disabled);
  assert.equal(a.sent[1].check, "tok1", "a new answer for a new message");
  assert.deepEqual(a.wrong, []);
  say("ok  a message with the check, twice");
  const b = await open(null);
  await b.write();
  await b.form.locator("button").click();
  await b.p.waitForFunction(() => !document.querySelector('article[lang="mr"] form button').disabled);
  assert.deepEqual([b.sent.length, b.loaded(), b.wrong], [1, 0, []]);
  say("ok  without a key nothing is asked");
  say("all passed");
} finally { await browser.close(); await close?.(); }
process.exit(0);
