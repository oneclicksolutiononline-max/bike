// My Bike backend entry: accounts and sign-in. Everything else is passed to the
// signed-in person's own database (user_data.js).
import { isEmail,
  nowIso, toAsciiDigits, safeJsonParse, jsonRes, errRes, uid, logEvent, toHex, timingSafeEq, hashPin,
  signToken, verifyToken, getCookie, checkRateLimit, getConfig, setConfig, todayIst, withKeys,
} from "./user_api.js";
import { OLD_TOKENS_UNTIL, SESSION_DAYS } from "./sessions.js";
import { handleAdmin } from "./admin.js";
import { cannotClose, close, closing, currentPlan, daysFor, eraseAccount, reopen, trialOf } from "./erase.js";
import { handleGet } from "./get.js";
import { handleHelp } from "./help.js";
import { handleContact, handleErrors } from "./reports.js";
import { hashOf, isToken } from "./shares.js";
import { PAID_PAGE, PAY_PAGE, PAY_SCRIPT, handlePlan, handleWebhook } from "./plans.js";
export { UserData } from "./user_data.js";

const SESSION_COOKIE = "majhi_bike_session";
const SESSION_TTL_SEC = SESSION_DAYS * 24 * 60 * 60;
const SIGNUP_TTL_SEC = 30 * 60;
const STEP_UP_TTL_SEC = 5 * 60;
const CODE_TTL_MS = 10 * 60 * 1000;
const CODE_MAX_TRIES = 5;
const WINDOW_SEC = 15 * 60;
const MAIL_FROM = { email: "login@mail.oneclicksolution.online", name: "My Bike" };

const seconds = () => Math.floor(Date.now() / 1000);
const clientIp = (request) => request.headers.get("CF-Connecting-IP") || "unknown";
const cleanEmail = (v) => String(v || "").trim().toLowerCase();

// Made once and never changed, so each running copy of this worker reads it a single time.
let knownSecret = null;
async function getSessionSecret(env) {
  if (env.SESSION_SECRET && env.SESSION_SECRET.length >= 16) return env.SESSION_SECRET;
  if (knownSecret) return knownSecret;
  const saved = await getConfig(env, "session_secret");
  if (saved) return (knownSecret = saved);
  const made = toHex(crypto.getRandomValues(new Uint8Array(32)));
  await env.DB.prepare("INSERT OR IGNORE INTO app_config (key, value, updated_at) VALUES ('session_secret', ?, ?)").bind(made, nowIso()).run();
  return (knownSecret = await getConfig(env, "session_secret"));
}

// ---------- Limits on guessing ----------
/** Wrong codes and PINs: 8 per network and 60 in all per 15 minutes. */
const wrongBuckets = (request) => [[`wrong:${clientIp(request)}`, 8], ["wrong:all", 60]];
async function tooManyWrong(request, env) {
  for (const [key, max] of wrongBuckets(request)) {
    const row = await env.DB.prepare("SELECT window_start, count FROM rate_limits WHERE bucket_key = ?").bind(key).first();
    if (row && row.count >= max && Date.now() - new Date(row.window_start).getTime() < WINDOW_SEC * 1000) return true;
  }
  return false;
}
async function countWrong(request, env) {
  for (const [key, max] of wrongBuckets(request)) await checkRateLimit(env, key, max, WINDOW_SEC);
}
const TOO_MANY = "Too many wrong tries. Try again in 15 minutes.";

// ---------- Sessions ----------
function sessionCookie(token, maxAge = SESSION_TTL_SEC) {
  return `${SESSION_COOKIE}=${encodeURIComponent(token)}; Path=/; Max-Age=${maxAge}; HttpOnly; Secure; SameSite=Lax`;
}

/** Asks the keeper of this person's records about their signed-in phones. */
async function keeper(env, user, what, about) {
  const res = await env.USERS.get(env.USERS.idFromName(user.id)).fetch(new Request(`https://bike-api/internal/session/${what}`, {
    method: "POST", body: JSON.stringify({ sv: user.session_version, ...about }),
    headers: { "Content-Type": "application/json", "X-Internal-User": user.id, "X-Internal-Legacy": user.legacy === 1 ? "1" : "0" },
  }));
  if (!res.ok) throw new Error(`Session ${what}: ${res.status}`);
  return res.json();
}

const deviceOf = (request) => String(request.headers.get("X-Device") || "").replace(/[^\p{L}\p{N} ()._+-]/gu, "").trim().slice(0, 60) || "Phone";

/** [phone] is what the keeper gave: the session and how many tokens it has had. */
async function sessionToken(env, user, phone) {
  return signToken(
    { role: "user", uid: user.id, sv: user.session_version, sid: phone.id, gen: phone.gen, iat: seconds(), exp: seconds() + SESSION_TTL_SEC },
    await getSessionSecret(env)
  );
}

/** An account that is being deleted. Whoever asked for that can take it back, or not wait for it. */
async function closedAnswer(env, user) {
  const w = await closing(env, user.id), mine = w?.asked_by === "person";
  return errRes(mine ? `This account is deleted on ${w.erase_at.slice(0, 10)}. Update My Bike to take it back.` : "This account was deleted by My Bike. Write to My Bike if that is wrong.", 403, {
    closed: { erase_at: w?.erase_at ?? null, by: w?.asked_by ?? "admin", token: mine ? await signToken({ scope: "reopen", uid: user.id, exp: seconds() + SIGNUP_TTL_SEC }, await getSessionSecret(env)) : null },
  });
}

async function startSession(request, env, user) {
  if (user.closed_at) return closedAnswer(env, user);
  if (user.suspended_at) return errRes("This account is paused. Write to My Bike to open it again.", 403, { suspended: true });
  const token = await sessionToken(env, user, await keeper(env, user, "open", { device: deviceOf(request) }));
  await env.DB.prepare("UPDATE users SET last_login_at = ? WHERE id = ?").bind(nowIso(), user.id).run();
  return jsonRes({ ok: true, authenticated: true, user: await publicUser(env, user) }, 200, { "Set-Cookie": sessionCookie(token) });
}

async function sessionOf(request, env) {
  const token = getCookie(request, SESSION_COOKIE);
  return token ? verifyToken(token, await getSessionSecret(env)) : null;
}

async function currentUser(request, env, payload = undefined) {
  payload ??= await sessionOf(request, env);
  if (!payload) return null;
  // Sessions from before accounts belong to the original owner.
  if (payload.role === "owner" && !payload.uid && !payload.scope) {
    const owner = await env.DB.prepare("SELECT * FROM users WHERE legacy = 1").first();
    // They were made with the PIN, which stopped working when the email was confirmed. They know
    // nothing of signing out everywhere, so they stop with it.
    return owner?.email_proven ? null : owner;
  }
  if (payload.role !== "user" || (!payload.sid && Date.now() > OLD_TOKENS_UNTIL)) return null;
  const user = await env.DB.prepare("SELECT * FROM users WHERE id = ?").bind(payload.uid).first();
  if (!user || user.session_version !== payload.sv) return null;
  return !payload.sid || (await keeper(env, user, "check", { sid: payload.sid, gen: payload.gen })).ok ? user : null;
}

// ---------- The Super Admin ----------
// The one address that may become it, as a SHA-256 so that it is not spelled out here.
const ADMIN_ADDRESS = "a8a87b4a026fa13c76e8b279e2c31de35e96e60149be181731129de0c0af7079";

/**
 * Whether [user] is the Super Admin. The first time the named, Google-confirmed address is seen
 * its account and Google's own number for it are written down for good; from then on only those
 * two count, not the address.
 */
async function isAdmin(env, user) {
  if (!user?.google_sub) return false;
  try {
    let admin = await env.DB.prepare("SELECT user_id, google_sub FROM super_admin").first();
    if (!admin && user.email_proven === 1 && toHex(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(user.email))) === (env.ADMIN_ADDRESS || ADMIN_ADDRESS)) {
      await env.DB.prepare("INSERT OR IGNORE INTO super_admin (one, user_id, google_sub, bound_at) VALUES (1, ?, ?, ?)").bind(user.id, user.google_sub, nowIso()).run();
      logEvent("super_admin_bound");
      admin = await env.DB.prepare("SELECT user_id, google_sub FROM super_admin").first();
    }
    return !!admin && admin.user_id === user.id && admin.google_sub === user.google_sub;
  } catch {
    // The accounts database has not been brought up to date yet.
    return false;
  }
}

// ---------- Profile ----------
const PROFILE_FIELDS = ["first_name", "surname", "birth_date", "country", "phone", "photo_key"];
const EXTRA_FIELDS = ["city", "blood_group", "emergency_name", "emergency_phone", "licence_number"];

async function publicUser(env, user) {
  const extra = safeJsonParse(user.extra_json, {});
  // The owner looks after the API keys that everyone's app uses.
  const admin = await isAdmin(env, user);
  // `admin` is read by app versions from before there was a Super Admin, for the page of keys.
  const out = { id: user.id, email: user.email, admin: admin || user.legacy === 1, super_admin: admin };
  for (const f of PROFILE_FIELDS) out[f] = user[f] || null;
  for (const f of EXTRA_FIELDS) out[f] = extra[f] || null;
  const all = [...PROFILE_FIELDS, ...EXTRA_FIELDS];
  // The email is always there, so it counts as the first completed item.
  out.completion = Math.round(((1 + all.filter((f) => out[f]).length) / (1 + all.length)) * 100);
  out.missing = all.filter((f) => !out[f]);
  return out;
}

/** Returns an error text, or null when the given values are fine. */
function checkProfile(p, { required = false } = {}) {
  const need = (v, what) => (required && !v ? `Enter your ${what}.` : null);
  const age = p.birth_date ? (Date.now() - Date.parse(p.birth_date)) / (365.25 * 864e5) : null;
  return need(p.first_name, "name") || need(p.surname, "surname") || need(p.birth_date, "date of birth")
    || need(p.country, "country") || need(p.phone, "mobile number")
    || (p.birth_date && !(/^\d{4}-\d{2}-\d{2}$/.test(p.birth_date) && age >= 0 && age < 120) ? "Enter a valid date of birth." : null)
    || (p.phone && !/^\+?[0-9 ()-]{6,20}$/.test(p.phone) ? "Enter a valid mobile number." : null);
}

function readProfile(body) {
  const out = {};
  for (const f of [...PROFILE_FIELDS, ...EXTRA_FIELDS]) {
    if (body[f] !== undefined) out[f] = body[f] === null ? null : toAsciiDigits(String(body[f])).trim().slice(0, 160) || null;
  }
  return out;
}

// ---------- Email codes ----------
function sixDigits() {
  // Rejection sampling keeps every code equally likely.
  const buf = new Uint32Array(1);
  do crypto.getRandomValues(buf); while (buf[0] >= 4294000000);
  return String(buf[0] % 1000000).padStart(6, "0");
}

async function hashCode(env, email, purpose, code) {
  const enc = new TextEncoder();
  const key = await crypto.subtle.importKey("raw", enc.encode(await getSessionSecret(env)), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  return toHex(await crypto.subtle.sign("HMAC", key, enc.encode(`${email}|${purpose}|${code}`)));
}

// Android opens links to this path in the app (see assetlinks below).
const APP_LINK_PATH = "/open";
const ASSET_LINKS = [{
  relation: ["delegate_permission/common.handle_all_urls"],
  target: {
    namespace: "android_app",
    package_name: "com.mybike.my_bike",
    sha256_cert_fingerprints: ["9B:0F:6F:75:E4:4F:38:11:D4:25:A6:D0:E9:EA:CA:24:2B:79:D1:F1:CD:F4:DC:5D:53:74:07:E7:ED:15:3A:24"],
  },
}];
const OPEN_PAGE = `<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width"><title>My Bike</title><body style="font-family:-apple-system,Segoe UI,Roboto,sans-serif;max-width:420px;margin:0 auto;padding:48px 20px;color:#111315"><h1 style="font-size:28px">Open this on your phone</h1><p style="font-size:17px;line-height:1.5;color:#5f636b">This link opens the My Bike app. If the app did not open, go to it yourself and type the 6 digits from the email.</p>`;

function codeMail(code, purpose, email, origin) {
  // After "#", so the code never reaches a server log. Only the app reads it.
  const link = `${origin}${APP_LINK_PATH}#code=${code}&for=${purpose}&email=${encodeURIComponent(email)}`;
  const what = purpose === "step_up" ? "change API keys" : "sign in";
  const note = "It works for 10 minutes. If you did not ask for it, ignore this email and do not share the code.";
  return {
    subject: `${code} is your My Bike code`,
    text: `Your My Bike code to ${what} is ${code}\n\nOr open this on your phone: ${link}\n\n${note}`,
    html: `<div style="font-family:-apple-system,Segoe UI,Roboto,sans-serif;max-width:420px;margin:0 auto;padding:32px 20px;color:#111315"><p style="font-size:16px;margin:0 0 20px">Your My Bike code to ${what}:</p><p style="font-size:40px;font-weight:700;letter-spacing:8px;margin:0 0 24px">${code}</p><p style="margin:0 0 24px"><a href="${link}" style="display:inline-block;background:#e34e17;color:#fff;font-size:17px;font-weight:700;text-decoration:none;padding:15px 28px;border-radius:28px">Open My Bike</a></p><p style="font-size:14px;color:#5f636b;margin:0">${note}</p></div>`,
  };
}

/** Returns null when the code went out, otherwise the response to give. */
async function sendCode(request, env, email, purpose) {
  if (!env.EMAIL) return errRes("Email sign-in is not set up on the server yet.", 503);
  const limits = [[`code:ip:${clientIp(request)}`, 6, WINDOW_SEC], [`code:to:${email}`, 5, WINDOW_SEC], ["code:all", 200, 24 * 3600]];
  for (const [key, max, win] of limits) {
    if (!(await checkRateLimit(env, key, max, win)).allowed) return errRes("Too many codes requested. Try again in a while.", 429);
  }
  await env.DB.batch([
    env.DB.prepare("DELETE FROM login_codes WHERE expires_at < ?").bind(Date.now()),
    env.DB.prepare("DELETE FROM rate_limits WHERE window_start < ?").bind(new Date(Date.now() - 2 * 864e5).toISOString()),
  ]);
  const code = sixDigits();
  await env.DB.prepare("INSERT OR REPLACE INTO login_codes (email, purpose, code_hash, tries, expires_at) VALUES (?, ?, ?, 0, ?)")
    .bind(email, purpose, await hashCode(env, email, purpose, code), Date.now() + CODE_TTL_MS).run();
  try {
    await env.EMAIL.send({ from: MAIL_FROM, to: email, ...codeMail(code, purpose, email, new URL(request.url).origin) });
    await env.DB.prepare("INSERT INTO usage_total (day, metric, units) VALUES (?, 'cf.email', 1) ON CONFLICT (day, metric) DO UPDATE SET units = units + 1").bind(todayIst()).run().catch(() => {});
  } catch (e) {
    logEvent("code_mail_failed", { purpose, code: e?.code || "unknown" });
    return e?.code === "E_RECIPIENT_PLAN_RESTRICTED" || e?.code === "E_RECIPIENT_NOT_ALLOWED"
      ? errRes("Codes cannot be sent to this address yet. Use Google sign-in, or ask the My Bike owner to enable email for everyone.", 503, { mail_restricted: true })
      : errRes("The code could not be sent. Try again in a minute.", 502);
  }
  return null;
}

/** True once for the right code. Wrong tries count against that code. */
async function useCode(env, email, purpose, code) {
  // Counted before it is compared, so that many guesses at once are still only five.
  const row = await env.DB.prepare("UPDATE login_codes SET tries = tries + 1 WHERE email = ? AND purpose = ? AND tries < ? AND expires_at > ? RETURNING code_hash")
    .bind(email, purpose, CODE_MAX_TRIES, Date.now()).first();
  if (!row || !/^\d{6}$/.test(code) || !timingSafeEq(await hashCode(env, email, purpose, code), row.code_hash)) return false;
  const used = await env.DB.prepare("DELETE FROM login_codes WHERE email = ? AND purpose = ? AND code_hash = ?").bind(email, purpose, row.code_hash).run();
  return used.meta.changes === 1;
}

// ---------- Google sign-in ----------
const b64url = (s) => Uint8Array.from(atob(s.replace(/-/g, "+").replace(/_/g, "/")), (c) => c.charCodeAt(0));

/** Checks a Google ID token's signature, audience and dates. Returns its claims or null. */
async function checkGoogleToken(env, token) {
  const [head, body, sig] = String(token || "").split(".");
  if (!head || !body || !sig || !env.GOOGLE_CLIENT_ID) return null;
  try {
    const { kid, alg } = JSON.parse(new TextDecoder().decode(b64url(head)));
    if (alg !== "RS256") return null;
    const { keys } = await (await fetch("https://www.googleapis.com/oauth2/v3/certs")).json();
    const jwk = keys.find((k) => k.kid === kid);
    if (!jwk) return null;
    const key = await crypto.subtle.importKey("jwk", jwk, { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" }, false, ["verify"]);
    if (!(await crypto.subtle.verify("RSASSA-PKCS1-v1_5", key, b64url(sig), new TextEncoder().encode(`${head}.${body}`)))) return null;
    const c = JSON.parse(new TextDecoder().decode(b64url(body)));
    const issuer = c.iss === "https://accounts.google.com" || c.iss === "accounts.google.com";
    return issuer && c.aud === env.GOOGLE_CLIENT_ID && c.exp > seconds() && c.sub && c.email && c.email_verified === true ? c : null;
  } catch {
    return null;
  }
}

/** Signs in an existing account, or hands back what sign-up needs. */
async function signInOrUp(request, env, email, { googleSub = null, firstName = null, surname = null } = {}) {
  let user = googleSub ? await env.DB.prepare("SELECT * FROM users WHERE google_sub = ?").bind(googleSub).first() : null;
  user ||= await env.DB.prepare("SELECT * FROM users WHERE email = ?").bind(email).first();
  if (user) {
    await env.DB.prepare("UPDATE users SET email_proven = 1, google_sub = COALESCE(google_sub, ?) WHERE id = ?").bind(googleSub, user.id).run();
    return startSession(request, env, user);
  }
  return newPerson(env, email, googleSub, firstName, surname);
}

async function newPerson(env, email, googleSub, firstName = null, surname = null) {
  const signupToken = await signToken({ scope: "signup", email, google_sub: googleSub, exp: seconds() + SIGNUP_TTL_SEC }, await getSessionSecret(env));
  return jsonRes({ ok: true, new_user: true, signup_token: signupToken, email, first_name: firstName, surname });
}

// ---------- PIN of the original owner, until their email has worked once ----------
async function checkOwnerPin(env, body) {
  const pin = toAsciiDigits(String(body.pin || "")).trim();
  const [salt, hash] = [await getConfig(env, "pin_salt"), await getConfig(env, "pin_hash")];
  return !!salt && !!hash && timingSafeEq(await hashPin(pin, salt), hash);
}

async function handleAuth(request, env, path, method) {
  const legacy = () => env.DB.prepare("SELECT * FROM users WHERE legacy = 1").first();

  if (path === "/api/auth/status" && method === "GET") {
    const [user, owner] = [await currentUser(request, env), await legacy()];
    return jsonRes({
      ok: true,
      authenticated: !!user,
      user: user ? await publicUser(env, user) : null,
      google_client_id: env.GOOGLE_CLIENT_ID || null,
      email_login: !!env.EMAIL,
      // Read by app versions from before accounts.
      pin_set: !!(owner && !owner.email_proven && (await getConfig(env, "pin_hash"))),
    });
  }

  if (path === "/api/auth/logout" && method === "POST") {
    const session = await sessionOf(request, env);
    const user = session?.sid ? await currentUser(request, env, session) : null;
    if (user) await keeper(env, user, "close", { sid: session.sid });
    return jsonRes({ ok: true }, 200, { "Set-Cookie": sessionCookie("", 0) });
  }

  if (path === "/api/auth/devices" && method === "GET") {
    const session = await sessionOf(request, env);
    const user = await currentUser(request, env, session);
    if (!user) return errRes("Please sign in.", 401, { needs_auth: true });
    return jsonRes({ ok: true, devices: await keeper(env, user, "list", { sid: session.sid }) });
  }

  if (method !== "POST") return errRes("Not found", 404);
  const body = await request.json().catch(() => ({}));

  if (path === "/api/auth/code") {
    const email = cleanEmail(body.email);
    if (!isEmail(email)) return errRes("Enter a valid email address.");
    return (await sendCode(request, env, email, "login")) || jsonRes({ ok: true, expires_in_sec: CODE_TTL_MS / 1000 });
  }

  if (path === "/api/auth/code/verify") {
    if (await tooManyWrong(request, env)) return errRes(TOO_MANY, 429);
    const email = cleanEmail(body.email);
    if (!(await useCode(env, email, "login", toAsciiDigits(String(body.code || "")).trim()))) {
      await countWrong(request, env);
      return errRes("That code is wrong or has expired.", 401);
    }
    return signInOrUp(request, env, email);
  }

  if (["/api/auth/google", "/api/auth/signup"].includes(path) && !(await checkRateLimit(env, `try:${clientIp(request)}`, 40, WINDOW_SEC)).allowed) {
    return errRes(TOO_MANY, 429);
  }

  if (path === "/api/auth/google") {
    if (!env.GOOGLE_CLIENT_ID) return errRes("Google sign-in is not set up yet.", 503);
    const c = await checkGoogleToken(env, body.id_token);
    if (!c) return errRes("Google sign-in could not be confirmed. Try again.", 401);
    return signInOrUp(request, env, cleanEmail(c.email), { googleSub: c.sub, firstName: c.given_name || null, surname: c.family_name || null });
  }

  if (path === "/api/auth/signup") {
    const t = await verifyToken(String(body.signup_token || ""), await getSessionSecret(env));
    if (!t || t.scope !== "signup") return errRes("Sign-up took too long. Start again.", 401);
    const p = readProfile(body);
    const problem = checkProfile(p, { required: true });
    if (problem) return errRes(problem);
    // The law asks for a parent's proven consent below 18, which cannot be checked here.
    if (Date.now() - Date.parse(p.birth_date) < 18 * 365.25 * 864e5) return errRes("My Bike is for people of 18 or older.", 403, { age: true });
    const ts = nowIso();
    const id = uid("usr");
    await env.DB.prepare(`INSERT OR IGNORE INTO users
      (id, email, google_sub, first_name, surname, birth_date, country, phone, email_proven, created_at, updated_at)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, 1, ?, ?)`)
      .bind(id, t.email, t.google_sub, p.first_name, p.surname, p.birth_date, p.country, p.phone, ts, ts).run();
    const user = await env.DB.prepare("SELECT * FROM users WHERE email = ?").bind(t.email).first();
    if (user?.id === id) {
      logEvent("account_created");
      await trialOf(env, user);
    }
    return startSession(request, env, user);
  }

  if (path === "/api/auth/reopen") {
    const t = await verifyToken(String(body.token || ""), await getSessionSecret(env));
    const user = t?.scope === "reopen" ? await env.DB.prepare("SELECT * FROM users WHERE id = ?").bind(t.uid).first() : null;
    if (!user?.closed_at || (await closing(env, user.id))?.asked_by !== "person") return errRes("That took too long. Sign in again.", 401);
    if (body.what === "new") {
      await eraseAccount(env, user.id);
      return newPerson(env, user.email, user.google_sub, user.first_name, user.surname);
    }
    await reopen(env, user.id);
    return startSession(request, env, await env.DB.prepare("SELECT * FROM users WHERE id = ?").bind(user.id).first());
  }

  if (path === "/api/auth/login") {
    if (await tooManyWrong(request, env)) return errRes(TOO_MANY, 429);
    const owner = await legacy();
    if (!owner || owner.email_proven) return errRes("Update My Bike and sign in with your email.", 403);
    if (!(await checkOwnerPin(env, body))) {
      await countWrong(request, env);
      return errRes("Incorrect PIN. Please try again.", 401);
    }
    return startSession(request, env, owner);
  }

  // ---------- Below here a session is needed ----------
  const session = await sessionOf(request, env);
  const user = await currentUser(request, env, session);
  if (!user) return errRes("Please sign in.", 401, { needs_auth: true });

  // A phone in use gets a new token now and then; the one before it stops working.
  if (path === "/api/auth/refresh") {
    const phone = session.sid
      ? await keeper(env, user, "renew", { sid: session.sid, gen: session.gen })
      : await keeper(env, user, "open", { device: deviceOf(request) });
    if (!phone) return errRes("Please sign in.", 401, { needs_auth: true });
    return jsonRes({ ok: true, user: await publicUser(env, user) }, 200, { "Set-Cookie": sessionCookie(await sessionToken(env, user, phone)) });
  }
  if (path === "/api/auth/devices/sign-out") {
    await keeper(env, user, "close", { sid: String(body.id || "") });
    return jsonRes({ ok: true });
  }

  const stepUp = async (by) => jsonRes({
    ok: true, expires_in_sec: STEP_UP_TTL_SEC,
    step_up_token: await signToken({ scope: "credentials_write", by, uid: user.id, exp: seconds() + STEP_UP_TTL_SEC }, await getSessionSecret(env)),
  });

  // What the Super Admin changes concerns everyone, so there it takes Google itself.
  const boss = path.startsWith("/api/auth/step-up/") && (await isAdmin(env, user));
  if (boss && !body.id_token) return errRes("Confirm with your Google account.", 403, { needs_google: true });
  if (path === "/api/auth/step-up/code") {
    return (await sendCode(request, env, user.email, "step_up")) || jsonRes({ ok: true, email: user.email });
  }
  if (path === "/api/auth/step-up/verify" || path === "/api/auth/verify-pin") {
    if (await tooManyWrong(request, env)) return errRes(TOO_MANY, 429);
    if (body.id_token) {
      const c = await checkGoogleToken(env, body.id_token);
      const same = c && (user.google_sub ? c.sub === user.google_sub : cleanEmail(c.email) === user.email);
      if (same) return stepUp("google");
      await countWrong(request, env);
      return errRes(c ? "That is a different Google account. Choose the one you use for My Bike." : "Google could not confirm it is you. Try again.", 401);
    }
    const ok = path.endsWith("verify-pin")
      ? user.legacy === 1 && !user.email_proven && (await checkOwnerPin(env, body))
      : await useCode(env, user.email, "step_up", toAsciiDigits(String(body.code || "")).trim());
    if (ok) return stepUp("code");
    await countWrong(request, env);
    return errRes("That code is wrong or has expired.", 401);
  }
  if (path === "/api/auth/sign-out-everywhere") {
    await env.DB.prepare("UPDATE users SET session_version = session_version + 1 WHERE id = ?").bind(user.id).run();
    const told = await signOutAll(env, user.id);
    // The other phones would stay signed in for a few more minutes, so it is not called done.
    if (!told?.ok) return errRes("Not all phones could be reached. Try again in a minute.", 503);
    return jsonRes({ ok: true }, 200, { "Set-Cookie": sessionCookie("", 0) });
  }
  return errRes("Not found", 404);
}

/** The keeper of someone's records stops believing the old sessions and closes the live connections. */
async function signOutAll(env, userId) {
  const tell = () => env.USERS.get(env.USERS.idFromName(userId)).fetch(
    new Request("https://bike-api/internal/sign-out-everywhere", { method: "POST", headers: { "X-Internal-User": userId } }));
  return tell().catch(tell).catch((e) => logEvent("sign_out_not_told", { error: String(e?.message || e).slice(0, 160) }));
}

/** Someone deletes their own account: closed at once, gone after the days they have to take it back, or now. */
async function handleClose(request, env, user) {
  const body = await request.json().catch(() => ({}));
  if (body.confirm !== "DELETE") return errRes("Write DELETE to confirm.");
  const no = await cannotClose(env, user);
  if (no) return no;
  const w = await close(env, user, "person", daysFor(await currentPlan(env.DB, user.id)));
  await signOutAll(env, user.id);
  let gone = false;
  // If that fails now, it is closed all the same and the night does it.
  if (body.now === true) {
    await env.DB.prepare("UPDATE deletions SET erase_at = ? WHERE user_id = ? AND kind = 'account'").bind(nowIso(), user.id).run();
    gone = await eraseAccount(env, user.id).then(() => true).catch((e) => (logEvent("not_erased", { kind: "account", error: String(e?.message || e).slice(0, 120) }), false));
  }
  return jsonRes({ ok: true, gone, erase_at: w.erase_at }, 200, { "Set-Cookie": sessionCookie("", 0) });
}

const page = (html, csp) => new Response(html, { headers: { "Content-Type": "text/html; charset=utf-8", "Cache-Control": "no-store", "Referrer-Policy": "no-referrer", "Content-Security-Policy": csp } });

// ---------- Whoever has a lent vehicle ----------
const lenders = new Map();
/** Whose records a link belongs to. It is asked every few seconds during a trip, so it is remembered for a minute. */
async function lenderOf(env, token) {
  const hash = await hashOf(token), known = lenders.get(hash);
  if (known && known.until > Date.now()) return known;
  const row = await env.DB.prepare("SELECT v.user_id, u.first_name FROM vehicle_links v JOIN users u ON u.id = v.user_id WHERE v.hash = ? AND u.closed_at IS NULL").bind(hash).first();
  if (lenders.size > 500) lenders.clear();
  if (!row) return null;
  const found = { ...row, until: Date.now() + 60000 };
  lenders.set(hash, found);
  return found;
}

async function handleRider(request, env, path, method) {
  const what = { "GET /api/ride": "state", "POST /api/ride/start": "start", "POST /api/ride/fixes": "fixes", "POST /api/ride/end": "end", "POST /api/ride/fuel": "fuel" }[`${method} ${path}`];
  if (!what) return errRes("Not found", 404);
  const token = request.headers.get("X-Ride") || "", lender = isToken(token) ? await lenderOf(env, token) : null;
  if (!lender) {
    if (!(await checkRateLimit(env, `ride:${clientIp(request)}`, 60, WINDOW_SEC)).allowed) return errRes(TOO_MANY, 429);
    return errRes("This link is over.", 410, { gone: true });
  }
  const said = method === "POST" ? await request.json().catch(() => ({})) : { key: request.headers.get("X-Ride-Phone") };
  const body = JSON.stringify({ key: said?.key, name: said?.name, now: said?.now, fixes: said?.fixes, signal: said?.signal, app: said?.app === true, lang: said?.lang, id: said?.id, amount: said?.amount, litres: said?.litres, place: said?.place, start_place: said?.start_place, token, owner: lender.first_name });
  return env.USERS.get(env.USERS.idFromName(lender.user_id)).fetch(new Request(`https://bike-api/internal/rider/${what}`, { method: "POST", headers: { "X-Internal-User": lender.user_id }, body }));
}

async function handleProfile(request, env, user, method) {
  if (method === "PUT") {
    const p = readProfile(await request.json());
    const problem = checkProfile(p);
    if (problem) return errRes(problem);
    const extra = safeJsonParse(user.extra_json, {});
    for (const f of EXTRA_FIELDS) if (p[f] !== undefined) extra[f] = p[f];
    const next = (f) => (p[f] !== undefined ? p[f] : user[f]);
    await env.DB.prepare(`UPDATE users SET first_name = ?, surname = ?, birth_date = ?, country = ?, phone = ?, photo_key = ?,
      extra_json = ?, updated_at = ? WHERE id = ?`)
      .bind(...PROFILE_FIELDS.map(next).map((v) => v ?? null), JSON.stringify(extra), nowIso(), user.id).run();
    user = await env.DB.prepare("SELECT * FROM users WHERE id = ?").bind(user.id).first();
  }
  return jsonRes({ ok: true, profile: await publicUser(env, user) });
}

/** The most a request may bring: photos and backups are large, everything else is small. */
const MB = 1024 * 1024;
const roomFor = (path) => (/^\/api\/(media\/upload|ai\/ocr)$/.test(path) ? 15 * MB : path === "/api/backup/restore" ? 40 * MB
  : /^\/api\/rides\/[^/]+\/(trace-chunk|close|sync-summary)$/.test(path) ? 4 * MB : MB / 4);

/** Too much is refused before it is read, also when the sender does not say how much it is. */
function bounded(request, path) {
  const most = roomFor(path);
  if (Number(request.headers.get("Content-Length")) > most) return null;
  if (!request.body || request.headers.has("Content-Length")) return request;
  let n = 0;
  const count = new TransformStream({
    transform(chunk, to) {
      n += chunk.byteLength;
      if (n > most) to.error(new RangeError("too large"));
      else to.enqueue(chunk);
    },
  });
  return new Request(request, { body: request.body.pipeThrough(count), duplex: "half" });
}

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    const path = url.pathname;
    const method = request.method.toUpperCase();
    try {
      if (path.startsWith("/api/")) {
        request = bounded(request, path);
        if (!request) return errRes("That is too large.", 413);
      }
      if (path === "/.well-known/assetlinks.json") return jsonRes(ASSET_LINKS);
      if (path === APP_LINK_PATH) {
        return new Response(OPEN_PAGE, { headers: { "Content-Type": "text/html; charset=utf-8", "Cache-Control": "no-store", "Referrer-Policy": "no-referrer" } });
      }
      if (path === "/terms") return Response.redirect(new URL(`/privacy${url.search}#terms`, url.origin).href, 302);
      if (path === "/get/apk" || path === "/get/info") return await handleGet(request, path);
      if (path === "/pay") return page(PAY_PAGE, "default-src 'none'; script-src 'self' https://sdk.cashfree.com; style-src 'unsafe-inline'; connect-src https://*.cashfree.com; frame-src https://*.cashfree.com; form-action https://*.cashfree.com; img-src https://*.cashfree.com data:; base-uri 'none'");
      if (path === "/pay.js") return new Response(PAY_SCRIPT, { headers: { "Content-Type": "text/javascript; charset=utf-8", "Cache-Control": "no-store" } });
      if (path === "/pay/done") return page(PAID_PAGE, "default-src 'none'; style-src 'unsafe-inline'");
      // studio.<domain> opens it without the rest of the address.
      if (path === "/" && url.hostname.startsWith("studio.")) return Response.redirect(new URL("/studio", url.origin).href, 302);
      if (!path.startsWith("/api/")) {
        if (!env.ASSETS) return errRes("Not found", 404);
        const res = await env.ASSETS.fetch(request);
        if (res.status !== 404 || method !== "GET") return res;
        // Every page of My Bike Studio is the same file; it draws what the address says.
        return env.ASSETS.fetch(new Request(new URL(/^\/studio(\/|$)/.test(path) ? "/studio" : "/index.html", url.origin), request));
      }
      if (path === "/api/health" && method === "GET") return jsonRes({ ok: true, service: "bike-api", ts: nowIso() });
      if (path.startsWith("/api/auth/")) return await handleAuth(request, env, path, method);
      if (path === "/api/ride" || path.startsWith("/api/ride/")) return await handleRider(request, env, path, method);
      if (path === "/api/help/now" && method === "POST") {
        if (!(await checkRateLimit(env, `help:${clientIp(request)}`, 30, WINDOW_SEC)).allowed) return errRes(TOO_MANY, 429);
        return await handleHelp(request, env, lenderOf, MAIL_FROM);
      }
      if (path === "/api/contact" && method === "GET") return jsonRes({ ok: true, check: env.TURNSTILE_SECRET && env.TURNSTILE_SITE_KEY || null });
      if (path === "/api/contact" && method === "POST") return await handleContact(request, env, clientIp(request));
      if (path === "/api/faults" && method === "POST") return await handleErrors(request, env, clientIp(request));
      if (path === "/api/pay/cashfree" && method === "POST") return await handleWebhook(request, withKeys(env));

      const session = await sessionOf(request, env);
      // The keeper of the records checks the session version itself, without the accounts database.
      const central = path === "/api/profile" || path === "/api/account/close" || path.startsWith("/api/admin/") || path.startsWith("/api/plan/");
      const direct = session?.role === "user" && session.uid && !central;
      const user = direct ? { id: session.uid, session_version: session.sv } : session && (await currentUser(request, env, session));
      if (!user) return errRes("Please sign in.", 401, { needs_auth: true });
      if (path === "/api/profile") return await handleProfile(request, env, user, method);
      if (path === "/api/account/close") return method === "POST" ? await handleClose(request, env, user) : errRes("Not found", 404);
      if (central) {
        const admin = await isAdmin(env, user);
        if (path.startsWith("/api/plan/")) {
          if (!(await checkRateLimit(env, `plan:${user.id}`, 40, WINDOW_SEC)).allowed) return errRes("Too many tries. Wait a few minutes.", 429);
          return await handlePlan(request, withKeys(env), user, path, method, admin);
        }
        // To everyone else these addresses do not exist.
        if (!admin) return errRes("Not found", 404);
        const t = await verifyToken(request.headers.get("X-Step-Up-Token") || "", await getSessionSecret(env));
        return await handleAdmin(request, withKeys(env), user, path, method, t?.scope === "credentials_write" && t.uid === user.id && t.by === "google");
      }

      // Only this worker may say who is asking, so any such header from outside is dropped.
      const headers = new Headers(request.headers);
      for (const h of [...headers.keys()]) if (h.toLowerCase().startsWith("x-internal-")) headers.delete(h);
      headers.delete("Cookie");
      headers.set("X-Internal-User", user.id);
      headers.set("X-Internal-Session", String(user.session_version));
      headers.set("X-Internal-Until", String(session.exp));
      if (session.sid) {
        headers.set("X-Internal-Sid", session.sid);
        headers.set("X-Internal-Gen", String(session.gen));
      }
      const step = headers.get("X-Step-Up-Token");
      if (step) {
        const t = await verifyToken(step, await getSessionSecret(env));
        if (t?.scope === "credentials_write" && t.uid === user.id) headers.set("X-Internal-Step-Up", "1");
        headers.delete("X-Step-Up-Token");
      }
      return await env.USERS.get(env.USERS.idFromName(user.id)).fetch(new Request(request, { headers }));
    } catch (err) {
      if (err instanceof RangeError && err.message === "too large") return errRes("That is too large.", 413);
      logEvent("worker_error", { path, method, error: String(err?.message || err).slice(0, 160) });
      return errRes("Internal server error. Please try again.", 500);
    }
  },
};
