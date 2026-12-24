// The page of someone who uses a vehicle again and again, with a link of their own:
//   node app/test/people-page.browser.mjs       (needs Playwright with Chromium)
import assert from "node:assert/strict";
import { createRequire } from "node:module";
import { serve } from "./studio-server.mjs";

const { chromium } = createRequire(import.meta.url)("playwright");
const { url, close } = await serve(), DIR = process.env.PICTURES;
console.log = () => {};
const browser = await chromium.launch();

try {
  const oc = await browser.newContext(), op = await oc.newPage();
  await op.goto(`${url}/dev/login?to=/studio`);
  const api = (method, path, body) => op.evaluate(async ([m, x, b]) => { const r = await fetch(x, { method: m, headers: { "Content-Type": "application/json" }, body: b && JSON.stringify(b) }); return { status: r.status, ...(await r.json()) }; }, [method, path, body]);
  let bike = (await api("GET", "/api/dashboard")).selected_bike?.id;
  bike ??= (await api("POST", "/api/bikes", { name: "Splendor", expected_mileage_kmpl: 50, tank_capacity_l: 10, distance_mode: "gps_only" })).bike_id ?? (await api("GET", "/api/dashboard")).selected_bike.id;
  const person = (await api("POST", "/api/people", { bike_id: bike, name: "Asha" })).person;

  const c = await browser.newContext({ viewport: { width: 360, height: 740 }, locale: "mr-IN", permissions: ["geolocation"], geolocation: { latitude: 18.52, longitude: 73.85, accuracy: 8 } }), p = await c.newPage(), wrong = [];
  p.setDefaultTimeout(8000);
  p.on("pageerror", (e) => wrong.push(e.message));
  p.on("dialog", (d) => d.accept());
  const look = async (name) => { assert.ok((await p.evaluate(() => document.documentElement.scrollWidth - innerWidth)) <= 0, name); if (DIR) await p.screenshot({ path: `${DIR}/${name}.png`, fullPage: true }); };
  const button = (name) => p.getByRole("button", { name });
  await p.goto(person.url);
  await p.getByText("Asha, ही लिंक तुमची आहे").waitFor();
  assert.equal(await p.getByLabel("तुमचे नाव").isVisible(), false, "the owner has given the name");
  await look("own-1");
  await button("ट्रिप सुरू करा").click();
  await p.locator("#km").waitFor();
  for (let i = 1; i <= 3; i++) { await c.setGeolocation({ latitude: 18.52 + i * 0.0003, longitude: 73.85, accuracy: 8 }); await p.waitForTimeout(2050); }
  await look("own-2");
  await button("ट्रिप संपवा").click();
  await button("मी पेट्रोलचे पैसे दिले").click();
  await button("सेव्ह करा").click();
  await p.getByText("रक्कम टाका.").waitFor();
  await p.getByLabel("रुपये").fill("200");
  await p.getByLabel("लिटर").fill("2");
  await look("own-3");
  await button("सेव्ह करा").click();
  await p.getByText("सेव्ह झाले.").waitFor();
  assert.equal(await p.locator("#paid").textContent(), "₹200");
  await look("own-4");
  const who = (await api("GET", `/api/people?bike_id=${bike}`)).people[0];
  assert.deepEqual([who.name, who.trips, who.petrol_paise, who.distance_m > 60], ["Asha", 1, 20000, true], JSON.stringify(who));

  // The owner ends the next one: the page is ready for another, until the link is taken away.
  await button("ट्रिप सुरू करा").click();
  await p.locator("#km").waitFor();
  assert.equal((await api("POST", `/api/rides/${(await api("GET", `/api/dashboard?bike_id=${bike}`)).open_ride.id}/close`, {})).status, 200);
  await p.evaluate(() => dispatchEvent(new Event("online")));
  await button("ट्रिप सुरू करा").waitFor();
  assert.equal((await api("DELETE", `/api/people/${person.id}`)).status, 200);
  await p.reload();
  await p.getByText("ही लिंक आता चालत नाही").waitFor();
  assert.deepEqual(wrong, []);
  process.stdout.write("ok  a link of one's own: start, end, petrol, account, taken away\n");
} finally {
  await browser.close();
  close?.();
}
