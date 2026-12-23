// Who may ask, from which phone, how much and with what.
import test from "node:test";
import assert from "node:assert/strict";
import worker from "../worker.js";
import { signToken } from "../user_api.js";
import { callApi, newPerson, setupEnv } from "./support.mjs";

const PNG = "iVBORw0KGgo=";
const HOME = "/api/dashboard";

async function signIn(ctx, email, device) {
  await callApi(ctx.env, "POST", "/api/auth/code", { body: { email }, headers: { "CF-Connecting-IP": `${email}${device}` } });
  const r = await callApi(ctx.env, "POST", "/api/auth/code/verify", {
    body: { email, code: ctx.mails.at(-1).subject.slice(0, 6) }, headers: { "X-Device": device, "CF-Connecting-IP": `${email}${device}` },
  });
  assert.equal(r.status, 200, r.text);
  return r.setCookie.split(";")[0];
}
const status = async (ctx, cookie, path = HOME, method = "GET", body) => (await callApi(ctx.env, method, path, { cookie, body })).status;
const later = (t, ms) => t.mock.timers.tick(ms);

// 13
test("signing out one phone works at once and leaves the others alone", async () => {
  const ctx = await setupEnv();
  const { cookie: first, id } = await newPerson(ctx, "a@example.com");
  const second = await signIn(ctx, "a@example.com", "Samsung SM-A54<script>");
  const devices = (await callApi(ctx.env, "GET", "/api/auth/devices", { cookie: first })).json.devices;
  assert.equal(devices.length, 2);
  assert.deepEqual(devices.map((d) => [d.device, d.current]).sort(), [["Phone", true], ["Samsung SM-A54script", false]]);
  assert.equal(await status(ctx, second), 200);
  const other = devices.find((d) => !d.current).id;
  assert.equal(await status(ctx, first, "/api/auth/devices/sign-out", "POST", { id: other }), 200);
  assert.equal(await status(ctx, second), 401);
  assert.equal(await status(ctx, second, "/api/profile"), 401);
  assert.equal((await callApi(ctx.env, "GET", "/api/auth/status", { cookie: second })).json.authenticated, false);
  assert.equal(await status(ctx, first), 200);
  // The token itself ends with a normal sign-out, not only its copy on the phone.
  assert.equal(await status(ctx, first, "/api/auth/logout", "POST"), 200);
  assert.equal(await status(ctx, first), 401);
  // Nobody can sign out someone else's phone.
  const b = await newPerson(ctx, "b@example.com");
  const third = await signIn(ctx, "a@example.com", "Third");
  const id3 = ctx.dbOf(id).prepare("SELECT id FROM sessions WHERE device = 'Third'").get().id;
  await callApi(ctx.env, "POST", "/api/auth/devices/sign-out", { cookie: b.cookie, body: { id: id3 } });
  assert.equal(await status(ctx, third), 200);
});

// 14
test("signing out everywhere ends every session and live connection, or says that it could not", async () => {
  const ctx = await setupEnv();
  const { cookie: first, id } = await newPerson(ctx, "a@example.com");
  const second = await signIn(ctx, "a@example.com", "Second");
  const closed = [];
  const object = ctx.objectOf(id);
  object.state.getWebSockets = () => [{ deserializeAttachment: () => ({ v: 2 }), close: (code) => closed.push(code), send() {} }];
  assert.equal(await status(ctx, second, "/api/auth/sign-out-everywhere", "POST"), 200);
  assert.deepEqual(closed, [4001]);
  assert.deepEqual([await status(ctx, first), await status(ctx, second)], [401, 401]);
  const third = await signIn(ctx, "a@example.com", "Third");
  assert.equal(await status(ctx, third), 200);
  // 15: the message to the keeper of the records is lost.
  const get = ctx.env.USERS.get;
  ctx.env.USERS.get = (key) => ({ fetch: (r) => (r.url.endsWith("/sign-out-everywhere") ? Promise.reject(new Error("lost")) : get(key).fetch(r)) });
  assert.equal(await status(ctx, third, "/api/auth/sign-out-everywhere", "POST"), 503);
});

test("only the live connection of the phone that was signed out is closed", async () => {
  const ctx = await setupEnv();
  const { cookie, id } = await newPerson(ctx, "a@example.com");
  const second = await signIn(ctx, "a@example.com", "Second");
  const list = (await callApi(ctx.env, "GET", "/api/auth/devices", { cookie })).json.devices;
  const closed = [];
  ctx.objectOf(id).state.getWebSockets = () => list.map((d) => ({ deserializeAttachment: () => ({ v: 2, sid: d.id }), close: () => closed.push(d.device), send() {} }));
  await callApi(ctx.env, "POST", "/api/auth/logout", { cookie: second });
  assert.deepEqual(closed, ["Second"]);
});

test("a token is replaced safely, also when its answer is lost, and ends by itself", async (t) => {
  t.mock.timers.enable({ apis: ["Date"], now: Date.parse("2027-01-05T06:00:00Z") });
  const ctx = await setupEnv();
  const { cookie: one } = await newPerson(ctx, "a@example.com");
  const renew = (cookie) => callApi(ctx.env, "POST", "/api/auth/refresh", { cookie });
  const cookieOf = (r) => r.setCookie.split(";")[0];
  await renew(one);
  // The answer never arrived, so the phone asks again with the old one.
  assert.equal(await status(ctx, one), 200);
  later(t, 864e5);
  const two = cookieOf(await renew(one));
  assert.equal(await status(ctx, one), 200, "the new one has not been used yet");
  assert.equal(await status(ctx, two), 200);
  assert.equal(await status(ctx, one), 200, "answers may still be on their way");
  later(t, 3 * 60e3);
  assert.equal(await status(ctx, one), 401);
  assert.equal((await renew(one)).status, 401);
  assert.equal(await status(ctx, two), 200);
  later(t, 59 * 864e5);
  const three = cookieOf(await renew(two));
  later(t, 59 * 864e5);
  assert.equal(await status(ctx, three), 200, "a phone in use stays signed in");
  later(t, 2 * 864e5);
  assert.equal(await status(ctx, three), 401);
});

test("sessions from before this version go on until they are replaced, and not for ever", async (t) => {
  t.mock.timers.enable({ apis: ["Date"], now: Date.parse("2027-01-05T06:00:00Z") });
  const ctx = await setupEnv();
  const { id } = await newPerson(ctx, "a@example.com");
  const old = `majhi_bike_session=${await signToken({ role: "user", uid: id, sv: 1, exp: Math.floor(Date.now() / 1000) + 180 * 86400 }, ctx.env.SESSION_SECRET)}`;
  assert.equal(await status(ctx, old), 200);
  const r = await callApi(ctx.env, "POST", "/api/auth/refresh", { cookie: old, headers: { "X-Device": "Moto G" } });
  assert.equal(await status(ctx, r.setCookie.split(";")[0]), 200);
  later(t, 90 * 864e5);
  assert.equal(await status(ctx, old), 401);
});

test("six guesses at the same moment are still at most five", async () => {
  const ctx = await setupEnv();
  await callApi(ctx.env, "POST", "/api/auth/code", { body: { email: "a@example.com" } });
  const right = ctx.mails.at(-1).subject.slice(0, 6);
  const wrong = right === "111111" ? "222222" : "111111";
  await Promise.all(Array.from({ length: 6 }, (_, i) => callApi(ctx.env, "POST", "/api/auth/code/verify", { body: { email: "a@example.com", code: wrong }, headers: { "CF-Connecting-IP": `10.0.0.${i}` } })));
  assert.equal((await callApi(ctx.env, "POST", "/api/auth/code/verify", { body: { email: "a@example.com", code: right }, headers: { "CF-Connecting-IP": "10.0.1.1" } })).status, 401);
});

test("every address asks who is there", async () => {
  const ctx = await setupEnv();
  const source = (await import("node:fs")).readFileSync(new URL("../user_api.js", import.meta.url), "utf8");
  const paths = [...new Set([...source.matchAll(/path === "(\/api\/[^"]+)"/g)].map((m) => m[1]))];
  assert.ok(paths.length > 30, String(paths.length));
  for (const p of [...paths, "/api/rides/x", "/api/media/doc%2Fx.jpg", "/api/profile", "/api/live", "/api/sufi", "/api/unknown"]) {
    for (const method of ["GET", "POST", "PUT", "DELETE"]) assert.equal(await status(ctx, undefined, p, method, method === "GET" ? undefined : {}), 401, `${method} ${p}`);
  }
  // Nor can anyone say who they are by themselves.
  const { id } = await newPerson(ctx, "a@example.com");
  const forged = await callApi(ctx.env, "GET", HOME, { headers: { "X-Internal-User": id, "X-Internal-Session": "1" } });
  assert.equal(forged.status, 401);
  for (const what of ["open", "check", "list", "close"]) {
    assert.equal((await callApi(ctx.env, "POST", `/internal/session/${what}`, { body: {}, headers: { "X-Internal-User": id } })).status, 404);
  }
});

test("only real photos and PDFs are kept, and nothing too large is read", async () => {
  const ctx = await setupEnv();
  const { cookie, id } = await newPerson(ctx, "a@example.com");
  const up = (data, type) => callApi(ctx.env, "POST", "/api/media/upload", { cookie, body: { data_base64: Buffer.from(data).toString("base64"), mime_type: type, category: "doc" } });
  for (const [data, type] of [["<svg onload=alert(1)>", "image/svg+xml"], ["<html>", "image/jpeg"], ["MZ\x90\0", "application/pdf"]]) assert.equal((await up(data, type)).status, 415, data);
  assert.equal((await up("", "image/png")).status, 400);
  // It is called what it is, not what was said.
  const pdf = (await up("%PDF-1.7 x", "text/html")).json;
  assert.deepEqual([pdf.mime_type, pdf.key.endsWith(".pdf")], ["application/pdf", true]);
  const big = await callApi(ctx.env, "POST", "/api/fuel", { cookie, body: { note: "x".repeat(300000) } });
  assert.equal(big.status, 413);
  const told = await worker.fetch(new Request("https://x/api/fuel", { method: "POST", body: "{}", headers: { Cookie: cookie, "Content-Length": "99999999" } }), ctx.env, {});
  assert.equal(told.status, 413);
  assert.equal((await callApi(ctx.env, "POST", "/api/income", { cookie, body: undefined })).status, 400);
  const res = await worker.fetch(new Request(`https://x/api/media/${encodeURIComponent(pdf.key)}`, { headers: { Cookie: cookie } }), ctx.env, {});
  assert.match(res.headers.get("Cache-Control"), /^private/);
  assert.match(res.headers.get("Content-Security-Policy"), /sandbox/);
  assert.equal(res.headers.get("X-Content-Type-Options"), "nosniff");
  // Sent twice under one id it is one photo.
  const same = () => callApi(ctx.env, "POST", "/api/media/upload", { cookie, body: { data_base64: PNG, category: "bill", upload_id: "11111111-2222-3333-4444-555555555555" } });
  assert.equal((await same()).json.key, (await same()).json.key);
  assert.equal(ctx.dbOf(id).prepare("SELECT COUNT(*) AS n FROM media_files WHERE category = 'bill'").get().n, 1);
});

// 25
test("the owner of the oldest records cannot read other people's files by their place", async () => {
  const ctx = await setupEnv();
  const { cookie, id } = await newPerson(ctx, "a@example.com");
  const { key } = (await callApi(ctx.env, "POST", "/api/media/upload", { cookie, body: { data_base64: PNG, category: "doc" } })).json;
  const { authCookie } = await import("./support.mjs");
  const owner = await authCookie(ctx.env);
  for (const k of [`u/${id}/${key}`, `./u/${id}/${key}`, key]) assert.equal(await status(ctx, owner, `/api/media/${encodeURIComponent(k)}`), 404, k);
});

test("one account cannot keep the server busy", async () => {
  const ctx = await setupEnv();
  ctx.env.MOST_IN_A_MINUTE = "5";
  const { cookie } = await newPerson(ctx, "a@example.com");
  const all = [];
  for (let i = 0; i < 7; i++) all.push(await status(ctx, cookie));
  assert.deepEqual([...new Set(all.slice(-2))], [429]);
});

// 21
test("a backup brings back everything once, shows first what it would add, and changes nothing that is there", async () => {
  const ctx = await setupEnv();
  const a = await newPerson(ctx, "a@example.com");
  const call = (cookie, method, path, body) => callApi(ctx.env, method, path, { cookie, body });
  const bike = (await call(a.cookie, "POST", "/api/bikes", { name: "Shine", distance_mode: "gps_only" })).json.id;
  const { key } = (await call(a.cookie, "POST", "/api/media/upload", { data_base64: PNG, category: "bill" })).json;
  await call(a.cookie, "POST", "/api/maintenance", { bike_id: bike, client_id: "m", vendor_name: "G", bill_photo_key: key, items: [{ item_name: "Oil", qty: 1, unit_rate: 300 }] });
  await call(a.cookie, "POST", "/api/fuel", { bike_id: bike, client_id: "f", amount: 500, rate: 100 });
  const dump = (await call(a.cookie, "GET", "/api/backup/export")).json;
  assert.ok(!JSON.stringify(dump).match(/encrypted_key|session_secret|idempotency/));

  const all = Object.values(dump.counts).reduce((x, y) => x + y, 0);
  const added = (r) => Object.values(r.json.summary).reduce((n, t) => n + t.inserted, 0);
  // Into another account, as after losing the first one.
  const b = await newPerson(ctx, "b@example.com");
  const rows = (id) => dump && Object.keys(dump.data).reduce((n, t) => n + ctx.dbOf(id).prepare(`SELECT COUNT(*) AS n FROM ${t}`).get().n, 0);
  const look = await call(b.cookie, "POST", "/api/backup/restore", { data: dump.data, dry_run: true });
  assert.deepEqual([look.status, added(look), rows(b.id)], [200, all, 0]);
  assert.deepEqual((await call(b.cookie, "POST", "/api/media/missing", { keys: [key] })).json.missing, [key]);
  assert.equal(added(await call(b.cookie, "POST", "/api/backup/restore", { data: dump.data })), all);
  assert.equal(added(await call(b.cookie, "POST", "/api/backup/restore", { data: dump.data })), 0);
  assert.equal((await call(b.cookie, "GET", `/api/dashboard?bike_id=${bike}`)).json.lifetime.maint_paise, 30000);
  // The same phone retrying an entry that is in the backup does not double it.
  assert.equal((await call(b.cookie, "POST", "/api/fuel", { bike_id: bike, client_id: "f", amount: 500, rate: 100 })).json.idempotent_replay, true);

  // What was corrected since stays, and strange content is left out.
  ctx.dbOf(a.id).exec("UPDATE bikes SET name = 'Corrected'");
  const odd = { data: { bikes: [...dump.data.bikes, { id: "evil", name: { x: 1 }, "name) VALUES (1);--": 1 }, null, 7], users: [{ id: 1 }], integrations: [{ id: "anthropic" }] } };
  assert.equal(added(await call(a.cookie, "POST", "/api/backup/restore", odd)), 0);
  assert.equal(ctx.dbOf(a.id).prepare("SELECT name FROM bikes").get().name, "Corrected");
  assert.equal((await call(a.cookie, "POST", "/api/backup/restore", { data: 5 })).status, 400);
});
