// What people write to My Bike, its answer, and the faults of the app.
import assert from "node:assert/strict";
import test from "node:test";
import { scrub } from "../reports.js";
import { callApi, newPerson, setupEnv } from "./support.mjs";

const all = (db, q, ...a) => db.prepare(q).all(...a);
async function boss(t) {
  const { cookie, id } = await newPerson(t, "boss@example.com", "Boss");
  t.accounts.prepare("UPDATE users SET google_sub = 'g-boss' WHERE id = ?").run(id);
  t.accounts.prepare("INSERT INTO super_admin (one, user_id, google_sub, bound_at) VALUES (1, ?, 'g-boss', '')").run(id);
  return { id, api: (m, p, body) => callApi(t.env, m, `/api/admin/${p}`, { cookie, body }) };
}
async function someone(t, email) {
  const { cookie, id } = await newPerson(t, email), api = (m, p, body) => callApi(t.env, m, p, { cookie, body });
  const key = "report/11111111-1111-4111-8111-111111111111.webp";
  t.dbOf(id).prepare("INSERT INTO media_files VALUES (?, NULL, 'report', 'image/webp', 3, '')").run(key);
  await t.env.MEDIA.put(`u/${id}/${key}`, new Uint8Array([1, 2, 3]), { httpMetadata: { contentType: "image/webp" } });
  await t.env.MEDIA.put(`u/${id}/doc/secret.webp`, new Uint8Array([9]));
  return { api, id, key };
}

test("a report reaches the admin with its photo, and its answer comes back", async () => {
  const t = await setupEnv(), b = await boss(t), p = await someone(t, "asha@example.com");
  const bike = await p.api("POST", "/api/bikes", { name: "Shine" }), dash = async () => (await p.api("GET", `/api/dashboard?bike_id=${bike.json.bike?.id ?? bike.json.id}`)).json.answers?.n ?? 0;
  assert.equal((await p.api("POST", "/api/feedback", { text: " " })).status, 400);
  const body = { client_id: "aaaa-1", kind: "problem", text: "The map stays white.", photos: [p.key, "doc/secret.webp", "../x"], version: "3.17.0", device: "Pixel 7" };
  const r = await p.api("POST", "/api/feedback", body);
  assert.equal(r.status, 201, r.text);
  assert.equal((await p.api("POST", "/api/feedback", body)).status, 200, "sent twice is one");
  const list = (await b.api("GET", "reports")).json.reports;
  assert.deepEqual(list.map((x) => [x.text, x.photos, x.name, x.app_version, x.device, x.kind]), [["The map stays white.", 1, "Asha Test", "3.17.0", "Pixel 7", "problem"]]);
  assert.equal((await b.api("GET", "health")).json.waiting.reports, 1);
  assert.equal(all(t.accounts, "SELECT text FROM admin_alerts").length, 1);
  assert.equal((await b.api("GET", `reports/${r.json.id}/photo/0`)).status, 200);
  assert.equal((await b.api("GET", `reports/${r.json.id}/photo/1`)).status, 404, "nothing else of theirs");
  assert.equal((await p.api("GET", "/api/admin/reports")).status, 404, "only the admin");
  assert.equal(await dash(), 0);
  assert.equal((await b.api("POST", `reports/${r.json.id}/answer`, { text: "Fixed in 3.17.1." })).status, 200);
  assert.equal(await dash(), 1, "the bell knows at once");
  assert.equal((await p.api("GET", "/api/feedback")).json.reports[0].answer, "Fixed in 3.17.1.");
  await p.api("POST", "/api/feedback/read", {});
  assert.equal(await dash(), 0);
  await b.api("POST", `reports/${r.json.id}/close`, {});
  assert.deepEqual([(await b.api("GET", "reports")).json.reports.length, (await b.api("GET", "reports?state=closed")).json.reports.length], [0, 1]);
  // The reports of a month are another thing with a similar name.
  assert.equal((await p.api("GET", "/api/reports?period=month")).status, 200);
});

test("a report stays when the records go, and goes with the account", async () => {
  const t = await setupEnv(), p = await someone(t, "asha@example.com");
  await p.api("POST", "/api/feedback", { text: "Nice app", photos: [p.key] });
  await p.api("POST", "/api/erase", { confirm: "DELETE", keep_vehicles: false, now: true });
  assert.equal((await p.api("GET", "/api/feedback")).json.reports.length, 1);
  assert.ok(t.env.MEDIA._keys().includes(`u/${p.id}/${p.key}`));
  await p.api("POST", "/api/account/close", { confirm: "DELETE", now: true });
  assert.equal(all(t.accounts, "SELECT * FROM reports").length, 0);
});

test("the website takes a message without an account, not many", async () => {
  const t = await setupEnv(), say = (body) => callApi(t.env, "POST", "/api/contact", { body, headers: { "CF-Connecting-IP": "9.9.9.9" } });
  assert.equal((await say({ text: "Hello", email: "x" })).status, 400);
  for (let i = 0; i < 4; i++) assert.equal((await say({ text: "Delete my account", email: "a@b.in" })).status, 201);
  assert.equal((await say({ text: "Again", email: "a@b.in" })).status, 429);
});

test("with Cloudflare's check a message needs a person, and robots do not use up the day", async () => {
  const t = await setupEnv(), before = globalThis.fetch, asked = [];
  t.env.TURNSTILE_SECRET = "s3"; t.env.TURNSTILE_SITE_KEY = "0xKEY";
  let answer = { success: true, action: "contact" };
  globalThis.fetch = async (url, init) => {
    assert.match(String(url), /challenges\.cloudflare\.com\/turnstile\/v0\/siteverify$/);
    asked.push(JSON.parse(init.body));
    if (!answer) throw new Error("down");
    return new Response(JSON.stringify(answer));
  };
  try {
    const say = (check, ip) => callApi(t.env, "POST", "/api/contact", { body: { text: "Hello there", email: "a@b.in", check }, headers: { "CF-Connecting-IP": ip } });
    assert.deepEqual((await callApi(t.env, "GET", "/api/contact")).json, { ok: true, check: "0xKEY" });
    assert.equal((await say(undefined, "1.1.1.1")).status, 403);
    assert.equal(asked.length, 0);
    assert.equal((await say("tok", "1.1.1.1")).status, 201);
    assert.deepEqual(asked[0], { secret: "s3", response: "tok", remoteip: "1.1.1.1" });
    answer = { success: true, action: "login" };
    assert.equal((await say("tok", "1.1.1.2")).status, 403, "made for another page");
    answer = { success: false, "error-codes": ["timeout-or-duplicate"] };
    for (let i = 0; i < 210; i++) await say("tok", `2.2.${i}.1`);
    answer = null;
    assert.equal((await say("tok", "3.3.3.3")).status, 201, "it goes on when the check itself is down");
    assert.equal(all(t.accounts, "SELECT * FROM reports").length, 2);
  } finally { globalThis.fetch = before; }
});

test("faults are counted by version and name nobody", async () => {
  const t = await setupEnv(), b = await boss(t);
  const send = (faults, ip = "1.1.1.1") => callApi(t.env, "POST", "/api/faults", { body: { faults }, headers: { "CF-Connecting-IP": ip } });
  const fault = { version: "3.17.0", kind: "dart", error: "Bad state: no place for asha@example.com at 18.55923, 73.77871", stack: "#0 Home.build (package:my_bike/screens/home.dart:120:9)\n#1 x", device: "Pixel 7", android: "15", n: 2 };
  assert.equal((await send([fault])).status, 200);
  await send([{ ...fault, error: fault.error.replace("18.55923", "19.11111") }], "2.2.2.2");
  const { faults } = (await b.api("GET", "faults")).json;
  assert.deepEqual(faults.map((f) => [f.version, f.n, f.error]), [["3.17.0", 4, "Bad state: no place for <email> at <n>, <n>"]]);
  assert.equal((await b.api("GET", "health")).json.waiting.faults, 1);
  await b.api("POST", `faults/${encodeURIComponent(faults[0].id)}/close`, {});
  assert.equal((await b.api("GET", "faults")).json.faults.length, 0);
  await send([fault]);
  assert.equal((await b.api("GET", "faults")).json.faults.length, 1, "it is back, so it is shown again");
  await send([{ version: "x", kind: "dart", error: "y" }, { version: "3.1.0", kind: "other", error: "y" }, null]);
  assert.equal(all(t.accounts, "SELECT * FROM app_errors").length, 1);
});

test("nothing that could name someone gets through", () => {
  assert.equal(scrub(`Failed https://x.y/z?lat=1 in /data/user/0/a.b "Asha Patil" +91 98765 43210 'a long secret text'`), "Failed <link> in <path> <text> +<n> <text>");
  assert.equal(scrub("Null check operator used on a null value"), "Null check operator used on a null value");
});

test("the page on the website says what the app says", async () => {
  const { default: fs } = await import("node:fs"), { render } = await import("../scripts/build-legal.mjs");
  const page = fs.readFileSync(new URL("../public/privacy.html", import.meta.url), "utf8");
  assert.equal(page, render(), "run node app/scripts/build-legal.mjs");
  const shape = (l) => fs.readFileSync(new URL(`../../flutter_app/assets/legal/${l}.txt`, import.meta.url), "utf8").trim().split("\n").map((x) => (/^[@#=-] /.test(x) ? x[0] : "p"));
  for (const l of ["hi", "mr", "ur"]) assert.deepEqual(shape(l), shape("en"), l);
});
