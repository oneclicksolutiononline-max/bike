// The page of whoever has been lent a vehicle, in a real browser with a phone that moves:
//   node app/test/ride-page.browser.mjs         (needs Playwright with Chromium)
import assert from "node:assert/strict";
import { createRequire } from "node:module";
import { serve } from "./studio-server.mjs";
import { made } from "./make-app-samples.mjs";

const { chromium } = createRequire(import.meta.url)("playwright");
const { url, close } = await serve(), DIR = process.env.PICTURES;
console.log = () => {};
const say = (t) => process.stdout.write(`${t}\n`), browser = await chromium.launch();

const phone = async (o = {}) => {
  const c = await browser.newContext({ viewport: { width: 390, height: 800 }, locale: "mr-IN", permissions: ["geolocation"], geolocation: { latitude: 18.52, longitude: 73.85, accuracy: 8 }, ...o });
  const p = await c.newPage(), wrong = [];
  p.setDefaultTimeout(8000);
  p.on("pageerror", (e) => wrong.push(e.message));
  return { c, p, wrong };
};
const owner = async () => {
  const c = await browser.newContext(), p = await c.newPage();
  await p.goto(`${url}/dev/login?to=/studio`);
  const api = (method, path, body) => p.evaluate(async ([m, x, b]) => { const r = await fetch(x, { method: m, headers: { "Content-Type": "application/json" }, body: b && JSON.stringify(b) }); return { status: r.status, ...(await r.json()) }; }, [method, path, body]);
  const bike = (await api("GET", "/api/dashboard")).selected_bike?.id ?? (await api("POST", "/api/bikes", { name: "Splendor", reg_number: "MH12AB1234", expected_mileage_kmpl: 50, tank_capacity_l: 10, distance_mode: "gps_only" })).bike_id;
  return { api, bike: bike ?? (await api("GET", "/api/dashboard")).selected_bike.id };
};
const look = (p, name) => DIR && p.screenshot({ path: `${DIR}/${name}.png` });

try {
  const o = await owner(), link = (await o.api("POST", "/api/shares", { bike_id: o.bike })).share.url;
  const { c, p, wrong } = await phone();
  await p.goto(link);
  await p.getByRole("button", { name: "ट्रिप सुरू करा" }).waitFor();
  assert.ok(await p.getByText("Splendor").isVisible());
  assert.ok((await p.evaluate(() => document.documentElement.scrollWidth - innerWidth)) <= 0);
  await look(p, "ride-1");
  assert.equal(await p.locator("[data-app]:visible").count(), 0, "the app is for Android only");
  // Without permission it does not start, and says how to give it.
  await c.clearPermissions();
  await p.getByLabel("तुमचे नाव").fill("Ravi");
  await p.getByRole("button", { name: "ट्रिप सुरू करा" }).click();
  await p.getByText("या पानासाठी लोकेशन बंद आहे").waitFor();
  await look(p, "ride-2");
  assert.equal((await o.api("GET", `/api/dashboard?bike_id=${o.bike}`)).open_ride, null);
  await c.grantPermissions(["geolocation"]);
  await p.getByRole("button", { name: "ट्रिप सुरू करा" }).click();
  await p.locator("#km").waitFor();
  say("ok  asks for location first, then starts");

  // Two hundred metres and more, one position after the other.
  const move = async (n, from = 0) => { for (let i = 1; i <= n; i++) { await c.setGeolocation({ latitude: 18.52 + (from + i) * 0.0002, longitude: 73.85, accuracy: 8 }); await p.waitForTimeout(2050); } };
  await move(4);
  await p.evaluate(() => dispatchEvent(new Event("online")));
  await p.waitForFunction(() => Number(document.getElementById("km").textContent) >= 0.1);
  let live = (await o.api("GET", `/api/shares/live?bike_id=${o.bike}`)).share;
  assert.deepEqual([live.rider_name, live.signal, live.distance_m > 60 && live.distance_m < 100], ["Ravi", "ok", true], JSON.stringify(live));
  await look(p, "ride-3");
  assert.equal(await p.getByRole("button", { name: /संपव|End|Stop/ }).count(), 0, "only the owner can end it");
  say("ok  the owner sees it move");

  // No internet for a while: nothing is lost, also when the page is opened anew.
  await c.setOffline(true);
  await move(3, 4);
  await p.evaluate(() => dispatchEvent(new Event("online")));
  await p.getByText("इंटरनेट नाही. आले की पाठवले जाईल.").waitFor();
  await c.setOffline(false);
  await p.reload();
  await p.locator("#riding").waitFor();
  await p.waitForTimeout(500);
  await p.evaluate(() => dispatchEvent(new Event("online")));
  await p.waitForTimeout(700);
  live = (await o.api("GET", `/api/shares/live?bike_id=${o.bike}`)).share;
  assert.ok(live.distance_m > 120, `${live.distance_m} m`);
  say("ok  goes on after no internet and a reload");

  // Location switched off during the trip: a red page until it is on again, and the owner knows.
  await c.clearPermissions();
  await p.evaluate(() => { const g = navigator.geolocation, w = g.watchPosition.bind(g); void w; });
  await p.reload();
  await p.locator("#off").waitFor();
  await p.waitForTimeout(600);
  assert.equal((await o.api("GET", `/api/dashboard?bike_id=${o.bike}`)).share.signal, "off");
  await look(p, "ride-4");
  await c.grantPermissions(["geolocation"]);
  await p.getByRole("button", { name: "लोकेशन चालू केले" }).click();
  await p.locator("#off").waitFor({ state: "hidden" });
  say("ok  asks for location until it is back");

  // Another phone with the same link.
  const second = await phone({ locale: "en-IN" });
  await second.p.goto(link);
  await second.p.getByText("already running on another phone").waitFor();
  // The owner ends it: the page says so by itself, and the link is dead.
  const end = await o.api("POST", `/api/rides/${live.ride_id}/close`, {});
  assert.equal(end.ride.rider_name, "Ravi");
  await p.evaluate(() => dispatchEvent(new Event("online")));
  await p.getByText("ट्रिप संपली").waitFor();
  await look(p, "ride-5");
  await p.reload();
  await p.getByText("ही लिंक आता चालत नाही").waitFor();
  assert.deepEqual(await p.evaluate(() => Object.keys(localStorage)), [], "nothing is left on their phone");
  say("ok  over once the owner ends it");

  // On an Android phone the app is offered, which goes on with the phone locked.
  {
    const n = (await o.api("POST", "/api/shares", { bike_id: o.bike })).share.url, q = await phone({ userAgent: "Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0.0.0 Mobile Safari/537.36" });
    await q.p.goto(n);
    await q.p.getByRole("button", { name: "ट्रिप सुरू करा" }).click();
    await q.p.locator("#riding").waitFor();
    const key = await q.p.evaluate(() => JSON.parse(localStorage.getItem(Object.keys(localStorage).find((k) => k.endsWith(":key"))))), token = n.split("#")[1];
    assert.equal(await q.p.locator("#riding [data-open]").getAttribute("href"), `intent://ride/${token}?k=${key}&l=mr#Intent;scheme=mybike;package=com.mybike.my_bike;S.browser_fallback_url=${encodeURIComponent(`${url}/get?l=mr`)};end`);
    await look(q.p, "ride-app");
    // The app has taken over: this page stops by itself, and the link stays good.
    await second.p.evaluate(async ([t, k]) => { await fetch("/api/ride/fixes", { method: "POST", headers: { "X-Ride": t, "Content-Type": "application/json" }, body: JSON.stringify({ key: k, app: true, now: Date.now(), fixes: [] }) }); }, [token, key]);
    await q.p.evaluate(() => dispatchEvent(new Event("online")));
    await q.p.getByText("ट्रिप ॲपमध्ये चालू आहे").waitFor();
    const still = (await o.api("GET", `/api/shares/live?bike_id=${o.bike}`)).share;
    assert.deepEqual([still.in_app, still.signal], [true, "ok"]);
    await o.api("POST", `/api/rides/${still.ride_id}/close`, {});
    assert.deepEqual(q.wrong, []);
    say("ok  hands the trip over to the app");
  }

  for (const [l, w] of [["en", 320], ["hi", 390], ["ur", 320]]) {
    const n = (await o.api("POST", "/api/shares", { bike_id: o.bike, rider_name: "Ravi" })).share.url, q = await phone({ locale: `${l}-IN`, viewport: { width: w, height: 640 } });
    await q.p.goto(n);
    await q.p.locator("#start").waitFor();
    assert.ok((await q.p.evaluate(() => document.documentElement.scrollWidth - innerWidth)) <= 0, l);
    assert.equal(await q.p.evaluate(() => document.body.innerText.includes("undefined") || /\{\w+\}/.test(document.body.innerText)), false, l);
    await look(q.p, `ride-${l}`);
    assert.deepEqual(q.wrong, []);
  }
  assert.deepEqual([...wrong, ...second.wrong], []);
  say("ok  four languages, small phones");
  say("all passed");
} catch (e) {
  say(`FAILED ${e.stack || e}`);
  process.exitCode = 1;
}
await browser.close();
close();
void made;
