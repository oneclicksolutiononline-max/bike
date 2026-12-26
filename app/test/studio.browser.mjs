// Goes through My Bike Studio in a real browser, against the real server with made-up people:
//   node app/test/studio.browser.mjs [looks|door|acts]      (needs Playwright with Chromium)
// Every page, wide and narrow, in all languages: nothing may fail, stick out or be left in
// English; and what an admin changes is really changed.
import assert from "node:assert/strict";
import fs from "node:fs";
import { createRequire } from "node:module";
import { serve } from "./studio-server.mjs";
import { made } from "./make-app-samples.mjs";

const { chromium } = createRequire(import.meta.url)("playwright");
const PAGES = ["", "people", "PERSON", "reports", "plans", "opens", "payments", "money", "bills", "limits", "storage", "keys", "app", "health", "record", "you"];
const { url, env, close } = await serve(), person = made.people[0], db = made.accounts;
env.GOOGLE_CLIENT_ID = "test.apps.googleusercontent.com";
console.log = () => {};
const say = (t) => process.stdout.write(`${t}\n`), browser = await chromium.launch();
const open = async ({ lang = "en", width = 1280, theme = "light", who = "" } = {}) => {
  const c = await browser.newContext({ viewport: { width, height: 900 }, colorScheme: theme, reducedMotion: "reduce", acceptDownloads: true }), p = await c.newPage(), wrong = [];
  p.setDefaultTimeout(8000);
  await c.route(/accounts\.google\.com/, (r) => r.abort());
  p.on("pageerror", (e) => wrong.push(e.message));
  // This server has no live connection, and Google's button is not asked for.
  p.on("console", (m) => { if (m.type() === "error" && !/WebSocket|ERR_FAILED|status of 40[34]/.test(m.text())) wrong.push(m.text()); });
  await p.addInitScript((l) => localStorage.setItem("mb_language", l), lang);
  await p.goto(`${url}/dev/login?${who}&to=/studio`);
  return { p, c, wrong };
};
const at = (x) => `/studio${x ? `/${x.replace("PERSON", `people/${person.id}`)}` : ""}`;
const ready = (p) => p.waitForFunction(() => document.querySelector("#page h1") && !document.querySelector("#page .wait"), null, { timeout: 15000 })
  .catch(async () => { throw new Error(`${p.url()} shows only: ${(await p.innerText("body")).slice(0, 300)}`); });

const looks = async (o) => {
  const { p, c, wrong } = await open(o), english = [];
  for (const x of PAGES) {
    await p.goto(url + at(x));
    await ready(p);
    await p.waitForTimeout(120);
    const wide = await p.evaluate(() => document.documentElement.scrollWidth - innerWidth);
    assert.ok(wide <= 0, `${x || "home"} sticks out by ${wide} at ${o.width}`);
    const left = (await p.evaluate(async () => [...(await import("/w/core.js")).missing])).filter((t) => !/^[^A-Za-z]*\d|example\.com|^[a-z_.]+$|^(Claude|Workers|Durable|D1|R2|Routes|Places|Emails|Geocoding|Navigation) |km|INV-|\u2060|Live |test-/.test(t));
    if (o.lang !== "en") english.push(...left.map((t) => `${x || "home"}: ${t}`));
  }
  assert.deepEqual(english, [], `not in ${o.lang}`);
  assert.deepEqual(wrong, [], JSON.stringify(o));
  await c.close();
  say(`ok  every page, ${o.lang}, ${o.width} px, ${o.theme || "light"}`);
};

const acts = async () => {
  const { p, c, wrong } = await open(), go = async (x) => { await p.goto(url + at(x)); await ready(p); await p.evaluate(async () => { const t = await (await fetch("/dev/proof")).text(); (await import("/w/core.js")).app.proof = { token: t, until: Date.now() + 6e5 }; }); };
  const button = (name) => p.getByRole("button", { name, exact: true }), one = (sql, ...a) => db.prepare(sql).get(...a), said = (t) => p.locator(".say", { hasText: t }).waitFor();
  // Without the proof nothing is sent.
  await p.goto(url + at("plans"));
  await ready(p);
  await p.getByRole("switch", { name: /Sell plans/ }).click();
  await p.getByRole("dialog", { name: "Is it you?" }).waitFor();
  await p.keyboard.press("Escape");
  assert.equal(JSON.parse(one("SELECT value FROM business_settings WHERE key = 'plans'").value).open, true);

  // The menu and the sheet fill the window to its edges, and only the sheet scrolls.
  const fills = async (how) => {
    for (const [width, height] of [[1280, 585], [1598, 731], [1920, 960]]) {
      await p.setViewportSize({ width, height });
      const got = await p.evaluate(() => { const r = (q) => document.querySelector(q).getBoundingClientRect(), s = r(".side"), g = r(".stage"), d = document.documentElement, o = document.querySelector(".paper"); return [s.left, s.top, s.bottom, g.left - s.right, g.top, g.right, g.bottom, d.scrollHeight, r(".bar").top, o.scrollHeight > o.clientHeight].map((v) => (typeof v === "number" ? Math.round(v) : v)); });
      assert.deepEqual(got, [0, 0, height, 0, 0, width, height, height, 0, true], `${how} ${width} x ${height}`);
    }
    await p.setViewportSize({ width: 1280, height: 900 });
  };
  // The frame: the menu folds and stays folded, the bell leads on, and the chart changes its figure.
  await go("");
  await button("Narrow menu").click();
  await p.reload();
  await ready(p);
  assert.ok((await p.locator(".side").boundingBox()).width < 80);
  await fills("folded");
  await button("Wide menu").click();
  await fills("wide");
  await p.getByRole("tab", { name: /^New people/ }).click();
  await p.locator(".chart svg").first().hover();
  await p.locator(".tip", { hasText: "This month" }).waitFor();
  await p.getByRole("button", { name: "What waits for you" }).click();
  await p.getByRole("menuitem", { name: /^What people write: \d/ }).click();
  await p.waitForURL(/\/studio\/reports$/);
  await button("Dark").click();
  assert.equal(await p.evaluate(() => document.documentElement.dataset.theme), "dark");
  await button("Light").click();

  await go("plans");
  await p.locator(".cell").first().click();
  await p.getByLabel("Price in rupees").fill("149");
  await button("Save").click();
  await said("Saved");
  assert.equal(one("SELECT amount_paise FROM plan_prices WHERE plan_id = 'basic' AND months = 1 ORDER BY version DESC").amount_paise, 14900);
  await p.locator(".cell", { hasText: "₹149" }).waitFor();

  await go("opens");
  await p.getByLabel("Sufi, Basic, Limit").fill("7");
  await p.getByLabel("Excel reports, Basic", { exact: true }).uncheck();
  await button("Save").click();
  await said("Saved");
  const f = JSON.parse(one("SELECT value FROM business_settings WHERE key = 'features'").value);
  assert.deepEqual([f.basic.sufi.limit, f.basic.excel.on, f.plus.sufi.limit, f.basic.bikes.limit], [7, false, 20, 1], "only what was changed");

  await go(`people/${made.people[3].id}`);
  await button("Give a plan for free").click();
  await p.getByLabel("Days").fill("45");
  await button("Give").click();
  await p.locator(".wrong", { hasText: "Write down why" }).waitFor();
  await p.getByLabel("Why").fill("Tester");
  await button("Give").click();
  await said("Saved");
  assert.equal(one("SELECT note FROM subscriptions WHERE user_id = ? AND status = 'active' AND provider = 'manual'", made.people[3].id).note, "Tester");
  await button("Pause the account").first().click();
  await p.getByLabel("Why").fill("Asked for it");
  await p.getByRole("dialog").getByRole("button", { name: "Pause the account" }).click();
  await button("Open the account").waitFor();
  assert.ok(one("SELECT suspended_at FROM users WHERE id = ?", made.people[3].id).suspended_at);
  await button("Delete data").click();
  await p.getByRole("dialog").locator("select").first().selectOption("account");
  await p.getByLabel("Why").fill("Asked by letter");
  const sheet = p.getByRole("dialog");
  await sheet.getByRole("button", { name: "Delete", exact: true }).click();
  await p.locator(".wrong", { hasText: "Write DELETE to confirm" }).waitFor();
  await p.getByLabel("Write DELETE to confirm").fill("DELETE");
  if (process.env.SHOTS) await p.screenshot({ path: `${process.env.SHOTS}/delete.png` });
  await sheet.getByRole("button", { name: "Delete", exact: true }).click();
  await p.locator(".mark", { hasText: "Being deleted" }).waitFor();
  assert.ok(one("SELECT closed_at FROM users WHERE id = ?", made.people[3].id).closed_at);
  if (process.env.SHOTS) await p.screenshot({ path: `${process.env.SHOTS}/deleting.png` });
  await button("Bring it back").click();
  await p.getByLabel("Why").fill("A mistake");
  await sheet.getByRole("button", { name: "Bring it back" }).click();
  await button("Delete data").waitFor();
  assert.equal(one("SELECT closed_at FROM users WHERE id = ?", made.people[3].id).closed_at, null);

  await go("reports");
  await p.locator(".wrote", { hasText: "map stays white" }).getByRole("button", { name: "Answer" }).click();
  await p.getByLabel("Your answer").fill("Fixed in the next version.");
  await button("Send").click();
  await p.locator(".answer", { hasText: "Fixed in the next version." }).waitFor();
  if (process.env.SHOTS) await p.screenshot({ path: `${process.env.SHOTS}/reports.png` });
  assert.equal(one("SELECT answer FROM reports WHERE id = 'rep_1'").answer, "Fixed in the next version.");
  await p.locator(".wrote", { hasText: "map stays white" }).getByRole("button", { name: "This is done" }).click();
  await p.locator(".wrote", { hasText: "map stays white" }).waitFor({ state: "detached" });
  await p.getByRole("button", { name: /^Faults/ }).click();
  await p.locator(".wrote", { hasText: "Null check" }).waitFor();
  if (process.env.SHOTS) await p.screenshot({ path: `${process.env.SHOTS}/faults.png` });
  await button("This is done").click();
  await p.getByText("No faults").waitFor();

  await go("limits");
  await p.locator(".row", { hasText: "Each day" }).click();
  await p.getByLabel("Rupees").fill("250");
  await button("Save").click();
  await said("Saved");
  assert.equal(JSON.parse(one("SELECT value FROM business_settings WHERE key = 'budgets'").value).day_paise, 25000);

  await go("bills");
  await button("New rate").click();
  await p.getByLabel("Rupees for 1 dollar").fill("91.25");
  await button("Save").click();
  await said("Saved");
  assert.equal(one("SELECT inr_e4 FROM exchange_rates ORDER BY effective_from DESC").inr_e4, 912500);
  await button("Add a bill").click();
  await p.getByLabel("Amount without tax").fill("12.50");
  await p.getByRole("combobox", { name: "From" }).selectOption("google");
  await p.getByLabel("Bill number").fill("G-7");
  await button("Save").click();
  await said("Saved");
  assert.equal(one("SELECT amount_minor FROM provider_bills WHERE reference = 'G-7'").amount_minor, 1250);
  await p.locator(".alert", { hasText: "G-7" }).getByRole("button", { name: "Remove" }).click();
  await p.getByRole("dialog").getByRole("button", { name: "Remove" }).click();
  await said("Removed.");
  assert.equal(one("SELECT COUNT(*) AS n FROM provider_bills WHERE reference = 'G-7'").n, 0);

  await go("money");
  await p.getByRole("tab", { name: "Last month" }).click();
  await ready(p);
  await button("Export").click();
  const [file] = await Promise.all([p.waitForEvent("download"), p.getByRole("menuitem", { name: "Excel" }).click()]), bytes = fs.readFileSync(await file.path());
  assert.equal(bytes.subarray(0, 2).toString(), "PK");
  if (process.env.KEEP) fs.writeFileSync(process.env.KEEP, bytes);

  await go("storage");
  await p.locator(".tick").first().check();
  await button("Remove 1 files").click();
  await p.getByRole("dialog").getByRole("button", { name: "Remove", exact: true }).click();
  await said("Removed.");
  assert.equal(one("SELECT COUNT(*) AS n FROM stray_files").n, 0);

  await go("record");
  for (const t of ["Price entered", "Plan given for free", "Account paused", "Spending limits changed", "Bill removed", "Unused files removed"]) await p.getByText(t).first().waitFor();
  await p.goto(url + at("people"));
  await p.getByLabel("Find someone").fill("ravi");
  await p.waitForFunction(() => document.querySelectorAll(".list tbody tr").length === 1);
  await p.locator(".list tbody a").click();
  await p.waitForURL(/people\/usr_/);
  assert.deepEqual(wrong, []);
  await c.close();
  say("ok  prices, table, people, limits, rate, bills, export, files, record");
};

/** The sign-in page: the ride first, then the form, and never a form that stays away. */
// What Google's own script does here: a button in the place it is given.
const google = (r) => r.fulfill({ contentType: "text/javascript", body: `window.google={accounts:{id:{initialize(o){this.o=o},renderButton(at,o){const b=document.createElement("button");b.type="button";b.textContent="Continue with Google";b.style.cssText="display:flex;align-items:center;justify-content:center;gap:10px;width:"+o.width+"px;max-width:100%;height:44px;border-radius:22px;border:1px solid #dadce0;background:#fff;color:#3c4043;font:500 14px Roboto,Arial,sans-serif;cursor:pointer";b.insertAdjacentHTML("afterbegin",'<svg width="18" height="18" viewBox="0 0 48 48"><path fill="#EA4335" d="M24 9.5c3.5 0 6.7 1.2 9.2 3.6l6.9-6.9C35.9 2.4 30.5 0 24 0 14.6 0 6.5 5.4 2.6 13.2l8 6.2C12.4 13.7 17.7 9.5 24 9.5z"/><path fill="#4285F4" d="M47 24.6c0-1.6-.2-3.1-.4-4.6H24v9h12.9c-.6 3-2.2 5.5-4.8 7.2l7.7 6C44.4 38 47 32 47 24.6z"/><path fill="#FBBC05" d="M10.5 28.6a14.500 14.500 0 0 1 0-9.200l-8-6.200a24 24 0 0 0 0 21.600z"/><path fill="#34A853" d="M24 48c6.500 0 11.900-2.100 15.900-5.800l-7.700-6c-2.200 1.500-4.900 2.300-8.200 2.300-6.300 0-11.600-4.200-13.500-9.900l-8 6.200C6.500 42.600 14.600 48 24 48z"/></svg>');b.onclick=()=>this.o.callback({credential:"proof"});at.append(b)}}}}` });
const door = async () => {
  const at = async (o, more) => {
    const c = await browser.newContext({ viewport: { width: 1280, height: 720 }, ...o }), p = await c.newPage(), wrong = [];
    p.setDefaultTimeout(12000);
    p.on("pageerror", (e) => wrong.push(e.message));
    await c.route(/accounts\.google\.com/, google);
    if (more) await more(c);
    await p.goto(`${url}/studio`);
    await p.locator(".login").waitFor();
    return { c, p, wrong };
  };
  const lit = (p) => p.locator(".login.lit").waitFor(), email = (p) => p.getByRole("textbox").first();
  // The ride goes by itself, and the form comes with its end.
  let { c, p, wrong } = await at();
  assert.equal(await p.evaluate(() => document.querySelector(".box").inert), true);
  const seen = () => p.evaluate(() => { const c = document.querySelector(".town"), d = c.getContext("2d").getImageData(0, 0, c.width, c.height).data; let n = 0; for (let i = 0; i < d.length; i += 4001 * 4) n = (n * 31 + d[i] + d[i + 1] * 3 + d[i + 2] * 7) % 1e9; return n; });
  assert.ok(await p.evaluate(() => document.querySelector(".nofilm").offsetWidth < 160));
  const first = await seen();
  await lit(p);
  assert.notEqual(await seen(), first);
  await email(p).fill("asha@example.com");
  // Google stands above the address, and its proof goes to the server.
  const asked = p.waitForRequest(/api\/auth\/google/);
  await p.getByRole("button", { name: "Continue with Google" }).click();
  assert.deepEqual((await asked).postDataJSON(), { id_token: "proof" });
  // Not again for another language.
  await p.getByRole("combobox", { name: "Language" }).selectOption("mr");
  await p.getByRole("button", { name: "ईमेलवर कोड पाठवा" }).waitFor();
  await lit(p);
  assert.deepEqual(wrong, []);
  await c.close();
  // Skipped with the button, a key or a tap.
  for (const how of [(x) => x.getByRole("button", { name: "Skip" }).click(), (x) => x.keyboard.press("Tab"), (x) => x.mouse.click(300, 300)]) {
    ({ c, p } = await at());
    await how(p);
    await p.locator(".login.lit").waitFor({ timeout: 1500 });
    assert.equal(await p.getByRole("button", { name: "Skip" }).count(), 0);
    await c.close();
  }
  // Whoever wishes for less motion sees the end at once, and nothing moves.
  ({ c, p } = await at({ reducedMotion: "reduce" }));
  await p.locator(".login.lit").waitFor({ timeout: 2500 });
  await p.evaluate(() => document.fonts.ready);
  await p.waitForTimeout(300);
  const still = () => p.evaluate(() => document.querySelector(".town").toDataURL().length), one = await still();
  await p.waitForTimeout(500);
  assert.equal(await still(), one);
  await c.close();
  // Whoever is in sees the short one, and the pin opens on the page; not again when it is loaded anew.
  ({ c, p, wrong } = await at());
  await p.goto(`${url}/dev/login?&to=/studio`);
  await p.locator(".town").waitFor();
  const from = Date.now();
  await p.locator(".town").waitFor({ state: "detached" });
  assert.ok(Date.now() - from < 6000);
  assert.equal(await p.locator(".login").count(), 0);
  await p.locator(".wall").first().waitFor();
  await p.reload();
  await p.locator(".wall").first().waitFor();
  assert.equal(await p.locator(".town").count(), 0);
  // Signing in: the pin on the map opens on the Studio.
  const me = await p.evaluate(() => fetch("/api/auth/status").then((r) => r.json()));
  await p.evaluate(() => sessionStorage.clear());
  await c.route("**/api/auth/status", (r) => r.fulfill({ json: { ...me, authenticated: false, user: null } }));
  await c.route("**/api/auth/google", (r) => r.fulfill({ json: { user: me.user } }));
  await p.reload();
  await p.getByRole("button", { name: "Skip" }).click();
  await p.getByRole("button", { name: "Continue with Google" }).click();
  await p.locator(".wall").first().waitFor();
  await p.locator(".town").waitFor({ state: "detached" });
  assert.deepEqual(wrong, []);
  await c.close();
  // Small, tall and lying phones, and from right to left.
  for (const [width, height, lang] of [[320, 568, "ur"], [390, 844, "mr"], [844, 390, "en"], [1024, 768, "hi"], [1366, 650, "en"], [1440, 900, "ur"], [768, 1024, "en"], [1920, 1080, "en"]]) {
    ({ c, p } = await at({ viewport: { width, height }, reducedMotion: "reduce" }, (x) => x.addInitScript((l) => localStorage.setItem("mb_language", l), lang)));
    await lit(p);
    const of = await p.evaluate(() => { const b = [...document.querySelectorAll(".box form button")].at(-1); b.scrollIntoView({ block: "end" }); const r = b.getBoundingClientRect(); return [document.documentElement.scrollWidth - innerWidth, r.left >= 0 && r.right <= innerWidth && r.bottom <= innerHeight + 1]; });
    assert.deepEqual(of, [0, true], `${width} x ${height} ${lang}`);
    // The form stands on its own paper, not on the streets.
    assert.ok(await p.evaluate(() => { const c = getComputedStyle(document.querySelector(".box"), "::before"); return c.opacity === "1" && /^(none|matrix\(1, 0, 0, 1, 0, 0\))$/.test(c.transform); }), `paper at ${width}`);
    if (process.env.PICTURES) { await p.evaluate(() => scrollTo(0, 0)); await p.waitForTimeout(200); await p.screenshot({ path: `${process.env.PICTURES}/door-${width}-${lang}.png` }); }
    await c.close();
  }
  say("ok  the ride, the form at its end, and every way without it");
};

const others = async () => {
  const { p, c } = await open({ who: "customer=1" });
  await p.getByText("Studio is only for the owner of My Bike").waitFor();
  const r = await p.evaluate(async () => Promise.all(["/api/admin/users", "/api/admin/app", "/api/admin/money?from=2026-12-01&to=2026-12-02"].map(async (x) => (await fetch(x)).status)));
  assert.deepEqual(r, [404, 404, 404]);
  await c.close();
  say("ok  a customer gets nothing");
};

const only = process.argv[2];
try {
  if (only !== "acts" && only !== "door") await Promise.all([["en", 1280, "light"], ["mr", 390, "dark"], ["hi", 1024, "light"], ["ur", 390, "light"], ["en", 320, "light"]].map(([lang, width, theme]) => looks({ lang, width, theme })));
  if (only !== "acts" && only !== "looks") await door();
  if (only !== "looks" && only !== "door") await others();
  if (only !== "looks" && only !== "door") await acts();
  say("all passed");
} catch (e) {
  say(`FAILED ${e.stack || e}`);
  process.exitCode = 1;
}
await browser.close();
close();
void env;
