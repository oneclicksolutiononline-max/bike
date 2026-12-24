// Help after a crash. The phone notices it and counts down; if nobody says "I am fine", it asks
// here, with a key of its own, to tell the family by e-mail where the person is. The key can do
// nothing else, and what is said and to whom was set by the person in the app.
import { errRes, isEmail, jsonRes, nowIso, parseNum, safeJsonParse, toIstDateStr } from "./user_api.js";
import { cleanName, hashOf, isToken, newToken } from "./shares.js";

const MOST_PEOPLE = 3, MOST_IN_A_DAY = 8;

export class Help {
  constructor(storage, accounts) {
    Object.assign(this, { sql: storage.sql, accounts });
  }
  read() {
    return safeJsonParse(this.sql.exec("SELECT value FROM app_config WHERE key = 'help'").toArray()[0]?.value, {});
  }
  write(v) {
    this.sql.exec("INSERT OR REPLACE INTO app_config (key, value, updated_at) VALUES ('help', ?, ?)", JSON.stringify(v), nowIso()).toArray();
  }

  /** What the app asks, under /api/help. */
  async owner(request, userId) {
    const had = this.read();
    if (request.method === "GET") return jsonRes({ ok: true, people: had.people || [], key: had.key ?? null });
    if (request.method !== "PUT") return errRes("Not found", 404);
    const body = await request.json().catch(() => ({})), people = [];
    for (const x of Array.isArray(body.people) ? body.people.slice(0, MOST_PEOPLE) : []) {
      const name = cleanName(x?.name), phone = String(x?.phone ?? "").replace(/[\s()-]/g, ""), email = String(x?.email ?? "").trim().toLowerCase();
      if (!name && !phone && !email) continue;
      if (!name) return errRes("Enter a name.");
      if (!phone && !email) return errRes(`Enter a phone number or an e-mail address for ${name}.`);
      if (phone && !/^\+?\d{8,15}$/.test(phone)) return errRes(`The phone number of ${name} is not right.`);
      if (email && !isEmail(email)) return errRes(`The e-mail address of ${name} is not right.`);
      people.push({ name, phone: phone || null, email: email || null });
    }
    let key = had.key ?? null;
    if (people.length && !key) {
      key = newToken();
      await this.accounts.prepare("INSERT INTO vehicle_links (hash, user_id, created_at) VALUES (?, ?, ?)").bind(await hashOf(key), userId, nowIso()).run();
    } else if (!people.length && key) {
      await this.accounts.prepare("DELETE FROM vehicle_links WHERE hash = ?").bind(await hashOf(key)).run();
      key = null;
    }
    this.write({ ...had, people, key, lang: ["en", "hi", "mr", "ur"].includes(body.lang) ? body.lang : "en" });
    return jsonRes({ ok: true, people, key });
  }

  /** Asked by worker.js: whom to write to, or why not. Every message is counted. */
  ask(key, kind) {
    const v = this.read(), day = toIstDateStr(null), n = v.sent?.day === day ? v.sent.n : 0;
    if (!v.key || v.key !== key) return errRes("Not found", 404);
    const to = (v.people || []).map((p) => p.email).filter(Boolean);
    if (to.length && n >= MOST_IN_A_DAY) return errRes("Too many messages today.", 429);
    if (to.length) this.write({ ...v, sent: { day, n: n + 1 }, ...(kind === "crash" ? { last: nowIso() } : {}) });
    return jsonRes({ ok: true, to, lang: v.lang || "en" });
  }
}

const TEXT = {
  en: { crash: "{name} may have had an accident", crashD: "The phone of {name} noticed a hard impact during a trip, and {name} has not answered since. Call {name} now, or go there.", fine: "{name} is fine", fineD: "{name} has said on the phone that everything is all right.", test: "{name} added you to My Bike", testD: "This is only a test. If My Bike notices that {name} may have had an accident, a message like this comes with the place.", place: "Open the place on the map", at: "Time", emergency: "Emergency number in India: 112", self: "The phone sent this by itself. It can be wrong." },
  hi: { crash: "{name} का एक्सीडेंट हुआ हो सकता है", crashD: "ट्रिप में {name} के फ़ोन को ज़ोर का झटका लगा, और उसके बाद {name} ने जवाब नहीं दिया। अभी {name} को फ़ोन करें या वहाँ जाएँ।", fine: "{name} ठीक है", fineD: "{name} ने फ़ोन पर बताया है कि सब ठीक है।", test: "{name} ने आपको My Bike में जोड़ा है", testD: "यह सिर्फ़ जाँच है। My Bike को लगे कि {name} का एक्सीडेंट हुआ है, तो जगह के साथ ऐसा ही मैसेज आएगा।", place: "जगह मैप पर खोलें", at: "समय", emergency: "भारत का इमरजेंसी नंबर: 112", self: "यह फ़ोन ने अपने आप भेजा है। यह ग़लत भी हो सकता है।" },
  mr: { crash: "{name} यांचा अपघात झाला असू शकतो", crashD: "ट्रिपमध्ये {name} यांच्या फोनला जोरात धक्का बसला, आणि त्यानंतर {name} यांनी उत्तर दिले नाही. आत्ता {name} यांना फोन करा किंवा तिथे जा.", fine: "{name} ठीक आहेत", fineD: "{name} यांनी फोनवर सांगितले आहे की सगळे ठीक आहे.", test: "{name} यांनी तुम्हाला My Bike मध्ये जोडले आहे", testD: "ही फक्त चाचणी आहे. {name} यांचा अपघात झाला असे My Bike ला वाटले, तर जागेसह असाच मेसेज येईल.", place: "जागा मॅपवर उघडा", at: "वेळ", emergency: "भारतातील इमर्जन्सी नंबर: 112", self: "हे फोनने आपोआप पाठवले आहे. ते चुकीचेही असू शकते." },
  ur: { crash: "{name} کا حادثہ ہوا ہو سکتا ہے", crashD: "ٹرپ میں {name} کے فون کو زور کا جھٹکا لگا، اور اس کے بعد {name} نے جواب نہیں دیا۔ ابھی {name} کو فون کریں یا وہاں جائیں۔", fine: "{name} ٹھیک ہیں", fineD: "{name} نے فون پر بتایا ہے کہ سب ٹھیک ہے۔", test: "{name} نے آپ کو My Bike میں شامل کیا ہے", testD: "یہ صرف جانچ ہے۔ My Bike کو لگے کہ {name} کا حادثہ ہوا ہے تو جگہ کے ساتھ ایسا ہی پیغام آئے گا۔", place: "جگہ نقشے پر کھولیں", at: "وقت", emergency: "بھارت کا ایمرجنسی نمبر: 112", self: "یہ فون نے خود بھیجا ہے۔ یہ غلط بھی ہو سکتا ہے۔" },
};
const safe = (s) => String(s).replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);

/** The message, in the person's language and in English. */
export function helpMail(kind, name, lang, place, at) {
  const when = new Date(at).toLocaleString("en-IN", { timeZone: "Asia/Kolkata", dateStyle: "medium", timeStyle: "short" });
  const url = place && kind !== "fine" ? `https://www.google.com/maps/search/?api=1&query=${place.lat.toFixed(6)},${place.lng.toFixed(6)}` : null;
  const parts = [...new Set([lang, "en"])].map((l) => {
    const say = (k) => TEXT[l][k].replaceAll("{name}", name);
    const lines = [say(`${kind}D`), `${say("at")}: ${when}`, ...(kind === "crash" ? [say("emergency"), say("self")] : [])];
    return { l, title: say(kind), lines, place: say("place") };
  });
  return {
    subject: parts[0].title,
    text: parts.map((p) => [p.title, "", ...p.lines, ...(url ? [`${p.place}: ${url}`] : [])].join("\n")).join("\n\n----------\n\n"),
    html: `<div style="font-family:-apple-system,Segoe UI,Roboto,sans-serif;max-width:460px;margin:0 auto;padding:28px 20px;color:#111315">${parts.map((p) => `<div${p.l === "ur" ? ' dir="rtl"' : ""} style="margin:0 0 34px"><p style="font-size:25px;line-height:1.3;font-weight:700;margin:0 0 12px">${safe(p.title)}</p>${p.lines.map((x) => `<p style="font-size:16px;line-height:1.5;margin:0 0 8px">${safe(x)}</p>`).join("")}${url ? `<p style="margin:18px 0 0"><a href="${url}" style="display:inline-block;background:#e34e17;color:#fff;font-size:17px;font-weight:700;text-decoration:none;padding:15px 26px;border-radius:28px">${safe(p.place)}</a></p>` : ""}</div>`).join("")}</div>`,
  };
}

/** POST /api/help/now, without a session: the phone may be locked and My Bike closed. */
export async function handleHelp(request, env, ownerOf, from) {
  const key = request.headers.get("X-Help") || "", who = isToken(key) ? await ownerOf(env, key) : null;
  if (!who) return errRes("Not found", 404);
  const q = await request.json().catch(() => ({})), kind = ["crash", "fine", "test"].includes(q?.kind) ? q.kind : null;
  if (!kind) return errRes("Invalid request.");
  const lat = parseNum(q.lat), lng = parseNum(q.lng), place = lat !== null && lng !== null && Math.abs(lat) <= 90 && Math.abs(lng) <= 180 ? { lat, lng } : null;
  const res = await env.USERS.get(env.USERS.idFromName(who.user_id)).fetch(new Request("https://bike-api/internal/help", { method: "POST", headers: { "X-Internal-User": who.user_id }, body: JSON.stringify({ key, kind }) }));
  if (!res.ok) return res;
  const { to, lang } = await res.json();
  if (!to.length) return jsonRes({ ok: true, sent: 0, failed: 0 });
  if (!env.EMAIL) return errRes("E-mail is not set up on the server.", 503);
  // How long ago by the clock of the phone; that clock can be wrong.
  const ago = Math.min(12 * 3600e3, Math.max(0, (parseNum(q.now) ?? 0) - (parseNum(q.at) ?? parseNum(q.now) ?? 0)));
  const mail = helpMail(kind, cleanName(who.first_name) || "My Bike", lang, place, Date.now() - ago);
  const done = await Promise.allSettled(to.map((address) => env.EMAIL.send({ from, to: address, ...mail })));
  const bad = done.filter((d) => d.status === "rejected");
  for (const d of bad) console.log(JSON.stringify({ event: "help_mail_failed", code: d.reason?.code || "unknown" }));
  const sent = to.length - bad.length;
  if (sent) await env.DB.prepare("INSERT INTO usage_total (day, metric, units) VALUES (?, 'cf.email', ?2) ON CONFLICT (day, metric) DO UPDATE SET units = units + ?2").bind(toIstDateStr(null), sent).run().catch(() => {});
  return jsonRes({ ok: sent > 0, sent, failed: bad.length }, sent ? 200 : 502);
}
