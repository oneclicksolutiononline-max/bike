// That people agreed, to which words, and that they took it back; and that it can be proven.
import assert from "node:assert/strict";
import test from "node:test";
import { NOW, TEXTS } from "../consent-texts.js";
import { PURPOSES, whole } from "../consents.js";
import { VERSION, current } from "../scripts/build-consents.mjs";
import { callApi, newPerson, setupEnv } from "./support.mjs";

const all = (db, q, ...a) => db.prepare(q).all(...a);
const say = (purpose, choice, n, more = {}) => ({ id: `answer-${purpose}-${n}`, purpose, choice, version: NOW, lang: "mr", at: "2026-12-24T10:00:00+05:30", ...more });

test("the words on the server are those of the app, in every language", () => {
  assert.equal(NOW, VERSION);
  assert.deepEqual(TEXTS[NOW], current(), "run node app/scripts/build-consents.mjs");
  for (const [l, t] of Object.entries(TEXTS[NOW])) {
    assert.deepEqual(Object.keys(t), Object.keys(TEXTS[NOW].en), l);
    // The law: what is kept, what for, and how to take it back and complain.
    for (const p of PURPOSES) for (const k of ["title", "data", "use", "who", "without"]) assert.ok(t[p][k]?.length > 3, `${l} ${p} ${k}`);
    assert.ok(t.common.rights && t.common.complain.includes("90"), l);
  }
});

test("an approval is kept with its words and taken back as easily, and nothing is written over", async () => {
  const t = await setupEnv(), { cookie, id } = await newPerson(t, "asha@example.com"), api = (m, b) => callApi(t.env, m, "/api/consents", { cookie, body: b });
  const about = { version: "3.18.0", device: "Pixel 7" };
  assert.equal((await api("POST", { ...about, answers: [say("account", "given", 1), say("location", "given", 1)] })).status, 200);
  assert.equal((await api("POST", { ...about, answers: [say("account", "given", 1)] })).status, 200, "sent twice is one");
  await api("POST", { ...about, answers: [say("location", "taken_back", 2)] });
  const s = (await api("GET")).json;
  assert.deepEqual([s.state.account.choice, s.state.location.choice, s.rows.length, s.whole], ["given", "taken_back", 3, true]);
  assert.deepEqual([s.rows[0].lang, s.rows[0].app_version, s.rows[0].device, s.rows[0].version], ["mr", "3.18.0", "Pixel 7", NOW]);
  for (const bad of [say("spying", "given", 3), say("ai", "maybe", 3), say("ai", "given", 3, { version: "0" }), say("ai", "given", 3, { id: "x" })]) assert.equal((await api("POST", { answers: [bad] })).status, 422);
  const db = t.dbOf(id);
  assert.throws(() => db.exec("UPDATE consents SET choice = 'given'"), /never changed/);
  assert.throws(() => db.exec("DELETE FROM consents"), /never removed/);
  // Somebody with the database in their hands could still do it, but it shows.
  const rows = all(db, "SELECT * FROM consents ORDER BY n");
  assert.equal(await whole(rows), true);
  assert.equal(await whole(rows.map((r, i) => (i === 2 ? { ...r, choice: "given" } : r))), false);
  assert.equal(await whole(rows.filter((_, i) => i !== 1)), false);
});

test("new words ask again only for what they are about, and the old ones stay readable", async () => {
  const dart = (await import("node:fs")).readFileSync(new URL("../../flutter_app/lib/services/consents.dart", import.meta.url), "utf8");
  assert.equal(/static const version = '(\d+)'/.exec(dart)[1], NOW);
  const since = Object.fromEntries([.../since = \{([^}]*)\}/.exec(dart)[1].matchAll(/'(\w+)': (\d+)/g)].map((m) => [m[1], Number(m[2])]));
  for (const p of Object.keys(TEXTS[NOW].en).filter((k) => k !== "common")) {
    const from = since[p] ?? 1, words = (v) => JSON.stringify(Object.values(TEXTS[v]).map((t) => t[p]));
    for (let v = from; v <= Number(NOW); v++) assert.equal(words(v), words(NOW), `${p} says something else since ${v}`);
    if (from > 1) assert.notEqual(words(from - 1), words(NOW), `${p} is asked again for nothing`);
  }
  const t = await setupEnv(), { cookie } = await newPerson(t, "asha@example.com"), api = (m, b) => callApi(t.env, m, "/api/consents", { cookie, body: b });
  await api("POST", { answers: [say("account", "given", 1, { version: "1", lang: "en" }), say("location", "given", 1, { version: "1", lang: "en" }), say("account", "given", 2, { lang: "en" })] });
  const { rows, whole: good, state } = (await api("GET")).json;
  assert.match(rows[0].words.parts[2].text, /Cloudflare keeps it for us and sends our emails/);
  assert.deepEqual([rows[1].words, rows[2].words, good, state.account.version], [undefined, undefined, true, "2"]);
});

test("deleting the account leaves only the proof, for a year, and it names nobody", async () => {
  const t = await setupEnv(), p = await newPerson(t, "asha@example.com"), api = (m, path, b) => callApi(t.env, m, path, { cookie: p.cookie, body: b });
  await api("POST", "/api/consents", { answers: [say("account", "given", 1)] });
  await api("POST", "/api/erase", { confirm: "DELETE", now: true });
  assert.equal((await api("GET", "/api/consents")).json.rows.length, 1, "it is not one of the records");
  const r = await api("POST", "/api/account/close", { confirm: "DELETE", now: true });
  assert.equal(r.json.gone, true, r.text);
  const [proof] = all(t.accounts, "SELECT * FROM consent_proofs");
  assert.equal(JSON.parse(proof.rows_json)[0].choice, "given");
  assert.ok(!JSON.stringify(proof).includes(p.id) && !JSON.stringify(proof).includes("asha"));
  assert.equal(await whole(JSON.parse(proof.rows_json)), true);
  const { sweep } = await import("../erase.js");
  await sweep(t.env);
  assert.equal(all(t.accounts, "SELECT * FROM consent_proofs").length, 1);
  t.accounts.exec("UPDATE consent_proofs SET erase_at = '2020-01-01'");
  await sweep(t.env);
  assert.equal(all(t.accounts, "SELECT * FROM consent_proofs").length, 0);
});

test("nobody below 18 gets an account", async () => {
  const t = await setupEnv(), email = "kid@example.com";
  await callApi(t.env, "POST", "/api/auth/code", { body: { email } });
  const v = await callApi(t.env, "POST", "/api/auth/code/verify", { body: { email, code: t.mails.at(-1).subject.slice(0, 6) } });
  const sign = (birth_date) => callApi(t.env, "POST", "/api/auth/signup", { body: { signup_token: v.json.signup_token, first_name: "A", surname: "B", birth_date, country: "India", phone: "+91 9000000000" } });
  const young = new Date(Date.now() - 17.9 * 365.25 * 864e5).toISOString().slice(0, 10), old = new Date(Date.now() - 18.1 * 365.25 * 864e5).toISOString().slice(0, 10);
  assert.deepEqual([(await sign(young)).status, (await sign(young)).json.age], [403, true]);
  assert.equal((await sign(old)).status, 200);
});
