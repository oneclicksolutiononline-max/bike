// My Bike — Cloudflare Worker Backend (D1 + Private R2 + Workers Static Assets + Claude AI)

const IST_OFFSET_MS = 5.5 * 60 * 60 * 1000;
const SESSION_COOKIE = "majhi_bike_session";
const SESSION_TTL_SEC = 180 * 24 * 60 * 60; // 180 days
const MAX_MEDIA_BYTES = 10 * 1024 * 1024; // 10 MB

// ---------- Utilities ----------
function nowIso() {
  return new Date().toISOString();
}

function toIstDateStr(isoStr) {
  const d = isoStr ? new Date(isoStr) : new Date();
  const ist = new Date(d.getTime() + IST_OFFSET_MS);
  return ist.toISOString().slice(0, 10);
}

function todayIst() {
  return toIstDateStr(null);
}

function addDays(dateStr, days) {
  const d = new Date(dateStr + "T00:00:00Z");
  d.setUTCDate(d.getUTCDate() + days);
  return d.toISOString().slice(0, 10);
}

function diffDays(fromDateStr, toDateStr) {
  const a = new Date(fromDateStr + "T00:00:00Z").getTime();
  const b = new Date(toDateStr + "T00:00:00Z").getTime();
  return Math.round((b - a) / 86400000);
}

function toAsciiDigits(str) {
  if (str == null) return "";
  return String(str).replace(/[०-९]/g, (c) => String(c.charCodeAt(0) - 0x0966))
    .replace(/[٠-٩]/g, (c) => String(c.charCodeAt(0) - 0x0660));
}

function parseNum(v) {
  if (v === null || v === undefined || v === "") return null;
  const cleaned = toAsciiDigits(String(v)).replace(/,/g, "").trim();
  if (!cleaned) return null;
  const n = Number(cleaned);
  return Number.isFinite(n) ? n : null;
}

function kmToM(km) {
  const n = parseNum(km);
  return n === null ? null : Math.round(n * 1000);
}

function lToMl(litres) {
  const n = parseNum(litres);
  return n === null ? null : Math.round(n * 1000);
}

function rsToPaise(rs) {
  const n = parseNum(rs);
  return n === null ? null : Math.round(n * 100);
}

function normName(s) {
  return String(s || "").trim().replace(/\s+/g, " ").toLowerCase();
}

function safeJsonParse(s, fallback) {
  try { return s ? JSON.parse(s) : fallback; } catch { return fallback; }
}

function jsonRes(data, status = 200, extraHeaders = {}) {
  return new Response(JSON.stringify(data), {
    status,
    headers: {
      "Content-Type": "application/json; charset=utf-8",
      "Cache-Control": "no-store",
      ...extraHeaders,
    },
  });
}

function errRes(message, status = 400, extra = {}) {
  return jsonRes({ ok: false, error: message, ...extra }, status);
}

function uid(prefix = "") {
  return prefix ? `${prefix}_${crypto.randomUUID()}` : crypto.randomUUID();
}

function logEvent(event, meta = {}) {
  console.log(JSON.stringify({ ts: nowIso(), event, ...meta }));
}

// ---------- Crypto & Auth ----------
function toHex(bytes) {
  return Array.from(new Uint8Array(bytes)).map((b) => b.toString(16).padStart(2, "0")).join("");
}

function fromHex(hex) {
  const out = new Uint8Array(hex.length / 2);
  for (let i = 0; i < out.length; i++) out[i] = parseInt(hex.slice(i * 2, i * 2 + 2), 16);
  return out;
}

function timingSafeEq(a, b) {
  const enc = new TextEncoder();
  const ba = enc.encode(String(a));
  const bb = enc.encode(String(b));
  if (ba.length !== bb.length) return false;
  let diff = 0;
  for (let i = 0; i < ba.length; i++) diff |= ba[i] ^ bb[i];
  return diff === 0;
}

async function hashPin(pin, saltHex) {
  const enc = new TextEncoder();
  const key = await crypto.subtle.importKey("raw", enc.encode(pin), "PBKDF2", false, ["deriveBits"]);
  const bits = await crypto.subtle.deriveBits(
    { name: "PBKDF2", salt: fromHex(saltHex), iterations: 60000, hash: "SHA-256" },
    key,
    256
  );
  return toHex(bits);
}

async function getSessionSecret(env) {
  if (env.SESSION_SECRET && env.SESSION_SECRET.length >= 16) return env.SESSION_SECRET;
  const row = await env.DB.prepare("SELECT value FROM app_config WHERE key = 'session_secret'").first();
  if (row && row.value) return row.value;
  const generated = toHex(crypto.getRandomValues(new Uint8Array(32)));
  await env.DB.prepare(
    "INSERT OR REPLACE INTO app_config (key, value, updated_at) VALUES ('session_secret', ?, ?)"
  ).bind(generated, nowIso()).run();
  return generated;
}

async function signToken(payloadObj, secret) {
  const enc = new TextEncoder();
  const dataB64 = btoa(JSON.stringify(payloadObj)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
  const key = await crypto.subtle.importKey("raw", enc.encode(secret), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  const sig = await crypto.subtle.sign("HMAC", key, enc.encode(dataB64));
  const sigB64 = btoa(String.fromCharCode(...new Uint8Array(sig))).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
  return `${dataB64}.${sigB64}`;
}

async function verifyToken(token, secret) {
  if (!token || !token.includes(".")) return null;
  const [dataB64, sigB64] = token.split(".");
  if (!dataB64 || !sigB64) return null;
  const enc = new TextEncoder();
  const key = await crypto.subtle.importKey("raw", enc.encode(secret), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  const sig = await crypto.subtle.sign("HMAC", key, enc.encode(dataB64));
  const expected = btoa(String.fromCharCode(...new Uint8Array(sig))).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
  if (!timingSafeEq(sigB64, expected)) return null;
  try {
    const pad = dataB64.replace(/-/g, "+").replace(/_/g, "/");
    const json = atob(pad + "=".repeat((4 - (pad.length % 4)) % 4));
    const payload = JSON.parse(json);
    if (!payload.exp || payload.exp < Math.floor(Date.now() / 1000)) return null;
    return payload;
  } catch {
    return null;
  }
}

function getCookie(request, name) {
  const raw = request.headers.get("Cookie") || "";
  for (const part of raw.split(";")) {
    const idx = part.indexOf("=");
    if (idx === -1) continue;
    const k = part.slice(0, idx).trim();
    if (k === name) return decodeURIComponent(part.slice(idx + 1).trim());
  }
  return null;
}

function buildSessionCookie(token, maxAge = SESSION_TTL_SEC) {
  return `${SESSION_COOKIE}=${encodeURIComponent(token)}; Path=/; Max-Age=${maxAge}; HttpOnly; Secure; SameSite=Lax`;
}

async function isAuthenticated(request, env) {
  const pinRow = await env.DB.prepare("SELECT value FROM app_config WHERE key = 'pin_hash'").first();
  if (!pinRow || !pinRow.value) return false;
  let token = getCookie(request, SESSION_COOKIE);
  if (!token) {
    const auth = request.headers.get("Authorization") || "";
    if (auth.startsWith("Bearer ")) token = auth.slice(7).trim();
  }
  if (!token) return false;
  const secret = await getSessionSecret(env);
  const payload = await verifyToken(token, secret);
  return !!(payload && payload.role === "owner");
}

// ---------- Idempotency ----------
async function checkIdempotency(env, key) {
  if (!key) return null;
  const row = await env.DB.prepare("SELECT response_json, status_code FROM idempotency_keys WHERE key = ?").bind(key).first();
  if (!row) return null;
  return new Response(row.response_json, {
    status: row.status_code,
    headers: { "Content-Type": "application/json; charset=utf-8", "X-Idempotent-Replay": "1" },
  });
}

async function saveIdempotency(env, key, data, status = 200) {
  if (!key) return;
  await env.DB.prepare(
    "INSERT OR REPLACE INTO idempotency_keys (key, response_json, status_code, created_at) VALUES (?, ?, ?, ?)"
  ).bind(key, JSON.stringify(data), status, nowIso()).run();
}

// ---------- Domain Helpers ----------
async function getLatestReading(env, bikeId) {
  const row = await env.DB.prepare(
    "SELECT * FROM readings WHERE bike_id = ? ORDER BY odo_m DESC, reading_at DESC LIMIT 1"
  ).bind(bikeId).first();
  return row || null;
}

async function getOpenRide(env, bikeId) {
  return (await env.DB.prepare(
    "SELECT * FROM rides WHERE bike_id = ? AND status = 'open' LIMIT 1"
  ).bind(bikeId).first()) || null;
}

async function upsertVendor(env, name, vendorType = "garage", phone = null, place = null) {
  const cleaned = String(name || "").trim().replace(/\s+/g, " ");
  if (!cleaned) return null;
  const norm = normName(cleaned);
  const ts = nowIso();
  const existing = await env.DB.prepare("SELECT * FROM vendors WHERE normalized_name = ?").bind(norm).first();
  if (existing) {
    await env.DB.prepare(
      "UPDATE vendors SET use_count = use_count + 1, last_used_at = ?, phone = COALESCE(?, phone), place = COALESCE(?, place) WHERE id = ?"
    ).bind(ts, phone || null, place || null, existing.id).run();
    return existing.id;
  }
  const id = uid("vnd");
  await env.DB.prepare(
    "INSERT INTO vendors (id, name, normalized_name, vendor_type, phone, place, use_count, last_used_at, created_at) VALUES (?, ?, ?, ?, ?, ?, 1, ?, ?)"
  ).bind(id, cleaned, norm, vendorType, phone || null, place || null, ts, ts).run();
  return id;
}

async function upsertItem(env, name, category = "part", brand = null, ratePaise = null) {
  const cleaned = String(name || "").trim().replace(/\s+/g, " ");
  if (!cleaned) return null;
  const norm = normName(cleaned);
  const ts = nowIso();
  const existing = await env.DB.prepare("SELECT * FROM items WHERE normalized_name = ?").bind(norm).first();
  if (existing) {
    await env.DB.prepare(
      "UPDATE items SET use_count = use_count + 1, last_used_at = ?, default_brand = COALESCE(?, default_brand), last_rate_paise = COALESCE(?, last_rate_paise) WHERE id = ?"
    ).bind(ts, brand || null, ratePaise !== null ? ratePaise : null, existing.id).run();
    return existing.id;
  }
  const id = uid("itm");
  await env.DB.prepare(
    "INSERT INTO items (id, name, normalized_name, category, default_brand, last_rate_paise, use_count, last_used_at, created_at) VALUES (?, ?, ?, ?, ?, ?, 1, ?, ?)"
  ).bind(id, cleaned, norm, category, brand || null, ratePaise !== null ? ratePaise : null, ts, ts).run();
  return id;
}

async function logAudit(env, entityType, entityId, action, oldObj, newObj, reason = null) {
  await env.DB.prepare(
    "INSERT INTO audit_logs (id, entity_type, entity_id, action, old_json, new_json, reason, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?)"
  ).bind(
    uid("aud"),
    entityType,
    entityId,
    action,
    oldObj ? JSON.stringify(oldObj) : null,
    newObj ? JSON.stringify(newObj) : null,
    reason,
    nowIso()
  ).run();
}

// Compute Full-to-Full mileage cycles + realtime fuel estimate
function computeFuelAnalytics(bike, fuelLogsDesc, latestOdoM) {
  const logs = [...fuelLogsDesc].sort((a, b) => a.odo_m - b.odo_m || a.filled_at.localeCompare(b.filled_at));
  const cycles = [];
  let prevFull = null;
  let midFuelMl = 0;

  for (const f of logs) {
    if (prevFull) {
      midFuelMl += f.qty_ml;
      if (f.is_full_tank === 1) {
        const distM = f.odo_m - prevFull.odo_m;
        if (distM > 0 && midFuelMl > 0) {
          const kmpl = (distM / 1000) / (midFuelMl / 1000);
          cycles.push({
            start_date: prevFull.business_date,
            end_date: f.business_date,
            start_odo_m: prevFull.odo_m,
            end_odo_m: f.odo_m,
            distance_m: distM,
            fuel_ml: midFuelMl,
            mileage_kmpl: Math.round(kmpl * 100) / 100,
          });
        }
        prevFull = f;
        midFuelMl = 0;
      }
    } else if (f.is_full_tank === 1) {
      prevFull = f;
      midFuelMl = 0;
    }
  }

  let totalCycleDistM = 0;
  let totalCycleFuelMl = 0;
  for (const c of cycles) {
    totalCycleDistM += c.distance_m;
    totalCycleFuelMl += c.fuel_ml;
  }
  const measuredMileageKmpl = totalCycleFuelMl > 0
    ? Math.round(((totalCycleDistM / 1000) / (totalCycleFuelMl / 1000)) * 100) / 100
    : null;

  const lastCycleMileageKmpl = cycles.length > 0 ? cycles[cycles.length - 1].mileage_kmpl : null;
  const activeMileageKmpl = measuredMileageKmpl || bike.expected_mileage_kmpl || null;
  const mileageBasis = measuredMileageKmpl ? "measured_full_to_full" : (bike.expected_mileage_kmpl ? "owner_estimate" : "none");

  // Estimate remaining petrol in tank
  let estFuelMl = null;
  let estBasis = "unknown";
  let estRangeKm = null;
  let estAsOfOdoM = latestOdoM;
  let needsCheck = false;

  const tankCapMl = bike.tank_capacity_ml || null;
  const lastFullLog = [...logs].reverse().find((l) => l.is_full_tank === 1);

  if (lastFullLog && tankCapMl) {
    const addedAfterMl = logs
      .filter((l) => l.odo_m > lastFullLog.odo_m || (l.odo_m === lastFullLog.odo_m && l.filled_at > lastFullLog.filled_at))
      .reduce((sum, l) => sum + l.qty_ml, 0);
    const drivenM = Math.max(0, latestOdoM - lastFullLog.odo_m);
    if (activeMileageKmpl && activeMileageKmpl > 0) {
      const usedMl = Math.round(((drivenM / 1000) / activeMileageKmpl) * 1000);
      estFuelMl = tankCapMl + addedAfterMl - usedMl;
      estBasis = measuredMileageKmpl ? "full_tank_measured" : "full_tank_estimated_mileage";
    } else {
      estFuelMl = tankCapMl + addedAfterMl;
      estBasis = "no_mileage_yet";
    }
  } else if (bike.initial_fuel_ml !== null && bike.initial_fuel_ml !== undefined) {
    const addedAfterMl = logs.reduce((sum, l) => sum + l.qty_ml, 0);
    const drivenM = Math.max(0, latestOdoM - (bike.initial_odo_m || 0));
    if (activeMileageKmpl && activeMileageKmpl > 0) {
      const usedMl = Math.round(((drivenM / 1000) / activeMileageKmpl) * 1000);
      estFuelMl = bike.initial_fuel_ml + addedAfterMl - usedMl;
      estBasis = measuredMileageKmpl ? "initial_fuel_measured" : "initial_fuel_estimated_mileage";
    } else {
      estFuelMl = bike.initial_fuel_ml + addedAfterMl;
      estBasis = "no_mileage_yet";
    }
  }

  if (estFuelMl !== null) {
    if (estFuelMl < 0 || (tankCapMl && estFuelMl > tankCapMl * 1.15)) {
      needsCheck = true;
    }
    const clampedMl = Math.max(0, tankCapMl ? Math.min(tankCapMl, estFuelMl) : estFuelMl);
    estFuelMl = clampedMl;
    if (activeMileageKmpl && activeMileageKmpl > 0) {
      estRangeKm = Math.round((clampedMl / 1000) * activeMileageKmpl);
    }
  }

  const fuelPercent = (estFuelMl !== null && tankCapMl && tankCapMl > 0)
    ? Math.max(0, Math.min(100, Math.round((estFuelMl / tankCapMl) * 100)))
    : null;

  return {
    cycles,
    measured_mileage_kmpl: measuredMileageKmpl,
    last_cycle_mileage_kmpl: lastCycleMileageKmpl,
    active_mileage_kmpl: activeMileageKmpl,
    mileage_basis: mileageBasis,
    tank_capacity_ml: tankCapMl,
    estimated_fuel_ml: estFuelMl,
    estimated_fuel_percent: fuelPercent,
    estimated_range_km: estRangeKm,
    estimated_basis: estBasis,
    estimated_as_of_odo_m: estAsOfOdoM,
    needs_fuel_check: needsCheck,
  };
}

function evaluateDocStatus(doc, today) {
  if (doc.expiry_status === "not_applicable") {
    return { status: "na", days_left: null, label: "Not applicable" };
  }
  if (!doc.expiry_date || doc.expiry_status === "check_date") {
    return { status: "check_date", days_left: null, label: "Verify date" };
  }
  const days = diffDays(today, doc.expiry_date);
  if (days < 0) return { status: "overdue", days_left: days, label: `Expired ${Math.abs(days)}d ago` };
  if (days === 0) return { status: "due", days_left: 0, label: "Expires today" };
  if (days <= 7) return { status: "urgent", days_left: days, label: `Expires in ${days}d` };
  if (days <= 30) return { status: "soon", days_left: days, label: `${days} days left` };
  return { status: "ok", days_left: days, label: `${days} days left` };
}

function evaluateServiceStatus(svc, currentOdoM, today) {
  if (svc.status === "completed") return { status: "completed", days_left: null, km_left: null, label: "Done" };
  if (svc.status === "snoozed" && svc.snoozed_until && svc.snoozed_until > today) {
    return { status: "snoozed", days_left: diffDays(today, svc.snoozed_until), km_left: null, label: "Snoozed" };
  }
  const daysLeft = svc.due_date ? diffDays(today, svc.due_date) : null;
  const kmLeft = (svc.due_odo_m !== null && svc.due_odo_m !== undefined)
    ? Math.round((svc.due_odo_m - currentOdoM) / 1000)
    : null;
  const warnDays = svc.warn_days_before ?? 7;
  const warnKm = svc.warn_km_before ?? 100;

  let status = "ok";
  if ((daysLeft !== null && daysLeft < 0) || (kmLeft !== null && kmLeft < 0)) {
    status = "overdue";
  } else if (daysLeft === 0 || kmLeft === 0) {
    status = "due";
  } else if ((daysLeft !== null && daysLeft <= warnDays) || (kmLeft !== null && kmLeft <= warnKm)) {
    status = "soon";
  }

  let label = "";
  const parts = [];
  if (daysLeft !== null) {
    if (daysLeft < 0) parts.push(`${Math.abs(daysLeft)}d overdue`);
    else if (daysLeft === 0) parts.push("Due today");
    else parts.push(`${daysLeft}d left`);
  }
  if (kmLeft !== null) {
    if (kmLeft < 0) parts.push(`${Math.abs(kmLeft)} km overdue`);
    else if (kmLeft === 0) parts.push("0 km left");
    else parts.push(`${kmLeft} km left`);
  }
  label = parts.join(" · ") || "Schedule not set";
  return { status, days_left: daysLeft, km_left: kmLeft, label };
}

async function buildAlerts(env, filterBikeId = null) {
  const today = todayIst();
  const bikesRes = await env.DB.prepare(
    filterBikeId
      ? "SELECT * FROM bikes WHERE id = ? AND is_active = 1"
      : "SELECT * FROM bikes WHERE is_active = 1 ORDER BY created_at ASC"
  ).bind(...(filterBikeId ? [filterBikeId] : [])).all();
  const bikes = bikesRes.results || [];
  const alerts = [];

  for (const bike of bikes) {
    const latest = await getLatestReading(env, bike.id);
    const odoM = latest ? latest.odo_m : bike.initial_odo_m;

    // Unclosed ride from previous date
    const openRide = await getOpenRide(env, bike.id);
    if (openRide && openRide.business_date < today) {
      alerts.push({
        id: `open_${openRide.id}`,
        kind: "open_ride",
        severity: "warning",
        bike_id: bike.id,
        bike_name: bike.name,
        title: "Unclosed ride from previous day",
        subtitle: `${openRide.business_date} ride (${(openRide.start_odo_m / 1000).toFixed(1)} km) is still open`,
        tab: "home",
        ref_id: openRide.id,
      });
    }

    // Documents
    const docsRes = await env.DB.prepare(
      "SELECT * FROM documents WHERE bike_id = ? AND is_current = 1"
    ).bind(bike.id).all();
    for (const d of (docsRes.results || [])) {
      const ev = evaluateDocStatus(d, today);
      if (["overdue", "due", "urgent", "soon", "check_date"].includes(ev.status)) {
        alerts.push({
          id: `doc_${d.id}`,
          kind: "document",
          severity: ev.status === "overdue" ? "error" : (ev.status === "due" || ev.status === "urgent" ? "warning" : "info"),
          bike_id: bike.id,
          bike_name: bike.name,
          title: `${d.title} (${d.doc_type})`,
          subtitle: ev.label + (d.expiry_date ? ` · Exp ${d.expiry_date}` : ""),
          tab: "more",
          section: "documents",
          ref_id: d.id,
          days_left: ev.days_left,
        });
      }
    }

    // Services
    const svcRes = await env.DB.prepare(
      "SELECT * FROM service_schedules WHERE bike_id = ? AND status != 'completed'"
    ).bind(bike.id).all();
    for (const s of (svcRes.results || [])) {
      const ev = evaluateServiceStatus(s, odoM, today);
      if (["overdue", "due", "soon"].includes(ev.status)) {
        alerts.push({
          id: `svc_${s.id}`,
          kind: "service",
          severity: ev.status === "overdue" ? "error" : (ev.status === "due" ? "warning" : "info"),
          bike_id: bike.id,
          bike_name: bike.name,
          title: s.title,
          subtitle: ev.label,
          tab: "more",
          section: "services",
          ref_id: s.id,
          days_left: ev.days_left,
          km_left: ev.km_left,
        });
      }
    }
  }

  const rank = { error: 0, warning: 1, info: 2 };
  alerts.sort((a, b) => (rank[a.severity] ?? 9) - (rank[b.severity] ?? 9));
  return alerts;
}

// ---------- AI Helpers (Claude API + Local Fallback) ----------
async function getAiQuota(env) {
  const today = todayIst();
  const limitRow = await env.DB.prepare("SELECT value FROM app_config WHERE key = 'ai_daily_limit'").first();
  const dateRow = await env.DB.prepare("SELECT value FROM app_config WHERE key = 'ai_used_date'").first();
  const usedRow = await env.DB.prepare("SELECT value FROM app_config WHERE key = 'ai_used_today'").first();
  const limit = Number(limitRow?.value || 50);
  const used = dateRow?.value === today ? Number(usedRow?.value || 0) : 0;
  return { limit, used, today, claude_configured: !!(env.ANTHROPIC_API_KEY && env.ANTHROPIC_API_KEY.startsWith("sk-")) };
}

async function bumpAiQuota(env, today, prevUsed) {
  const ts = nowIso();
  await env.DB.batch([
    env.DB.prepare("INSERT OR REPLACE INTO app_config (key, value, updated_at) VALUES ('ai_used_date', ?, ?)").bind(today, ts),
    env.DB.prepare("INSERT OR REPLACE INTO app_config (key, value, updated_at) VALUES ('ai_used_today', ?, ?)").bind(String(prevUsed + 1), ts),
  ]);
}

async function callClaude(env, messages, systemPrompt, maxTokens = 700) {
  const model = env.CLAUDE_MODEL || "claude-sonnet-4-20250514";
  const res = await fetch("https://api.anthropic.com/v1/messages", {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      "x-api-key": env.ANTHROPIC_API_KEY,
      "anthropic-version": "2023-06-01",
    },
    body: JSON.stringify({
      model,
      max_tokens: maxTokens,
      system: systemPrompt,
      messages,
    }),
  });
  if (!res.ok) {
    const t = await res.text().catch(() => "");
    throw new Error(`Claude API HTTP ${res.status}: ${t.slice(0, 180)}`);
  }
  const data = await res.json();
  const text = (data.content || []).filter((c) => c.type === "text").map((c) => c.text).join("\n").trim();
  return text;
}

function extractJsonObject(text) {
  const match = text.match(/\{[\s\S]*\}/);
  if (!match) return null;
  try { return JSON.parse(match[0]); } catch { return null; }
}

// Smart local Marathi/Hindi/English voice transcript parser (works even without Claude API key!)
function parseVoiceLocally(rawText) {
  const text = toAsciiDigits(String(rawText || "")).trim();
  const lower = text.toLowerCase();
  const result = {
    intent: "note",
    transcript: rawText,
    place: null,
    qty_l: null,
    rate: null,
    amount: null,
    odo_km: null,
    is_full_tank: null,
    item_name: null,
    vendor_name: null,
    note: rawText,
    source: "local_parser",
  };

  // Marathi spoken fractions
  let norm = lower
    .replace(/अडीच|अडिच|adhich/g, "2.5")
    .replace(/दीड|दिड|deed/g, "1.5")
    .replace(/पावणे\s*दोन/g, "1.75")
    .replace(/अर्धा|अर्धे|aadha/g, "0.5")
    .replace(/साडे\s*(\d+)/g, (_, n) => `${Number(n) + 0.5}`);

  const isFuel = /पेट्रोल|petrol|fuel|डिझेल|diesel|लिटर|liter|litre|\bl\b|पंप|pump|फुल\s*टँक|full\s*tank/.test(norm);
  const isMaint = /पार्ट|part|बदला|change|ऑईल|oil|टायर|tyre|बल्ब|bulb|ब्रेक|brake|चैन|chain|सर्व्हिस|service|बिल|bill|गॅरेज|garage/.test(norm);
  const isClose = /बंद|close|stop|घरी\s*आलो|पोहोचलो|end/.test(norm);
  const isStart = /सुरू|start|निघालो|open/.test(norm);

  if (isFuel) result.intent = "refuel";
  else if (isMaint) result.intent = "maintenance";
  else if (isClose) result.intent = "ride_close";
  else if (isStart) result.intent = "ride_start";

  if (/फुल\s*टँक|पूर्ण\s*टाकी|full\s*tank|full\s*bhar/.test(norm)) result.is_full_tank = true;

  const qtyMatch = norm.match(/(\d+(?:\.\d+)?)\s*(?:लिटर|liter|litre|ltr|l\b)/);
  if (qtyMatch) result.qty_l = Number(qtyMatch[1]);

  const rateMatch = norm.match(/(?:दर|rate|भाव|@)\s*(?:₹|रुपये|rs\.?)?\s*(\d+(?:\.\d+)?)/) ||
    norm.match(/(\d+(?:\.\d+)?)\s*(?:रुपये|rs\.?|\/l)?\s*(?:दर|rate|भाव)/);
  if (rateMatch) result.rate = Number(rateMatch[1]);

  const amtMatch = norm.match(/(?:रुपये|₹|rs\.?|amount|रक्कम|एकूण|total)\s*(\d+(?:\.\d+)?)/) ||
    norm.match(/(\d+(?:\.\d+)?)\s*(?:रुपये|रुपयांचं|रुपयांचे|rs\b|rupees)/);
  if (amtMatch && (!rateMatch || Number(amtMatch[1]) !== result.rate)) {
    result.amount = Number(amtMatch[1]);
  }

  const odoMatch = norm.match(/(?:मीटर|meter|odo|ओडो|किमी|km)\s*(\d+(?:\.\d+)?)/) ||
    norm.match(/(\d+(?:\.\d+)?)\s*(?:किमी|km|किलोमीटर)/);
  if (odoMatch) result.odo_km = Number(odoMatch[1]);

  // Place hint: "कल्याणला ..." / "पुण्याला ..." / "to Pune"
  const placeMr = text.match(/([ऀ-ॿA-Za-z]+)(?:ला|मध्ये|जवळ|वरून)/);
  if (placeMr && !/पेट्रोल|रुपय|लिटर|मीटर|गाडी|बाईक/.test(placeMr[1])) {
    result.place = placeMr[1];
  } else {
    const placeEn = text.match(/(?:to|at|from|in)\s+([A-Za-z][A-Za-z\s]{1,20})/i);
    if (placeEn) result.place = placeEn[1].trim();
  }

  if (result.qty_l && result.rate && !result.amount) {
    result.amount = Math.round(result.qty_l * result.rate * 100) / 100;
  }
  return result;
}

// ---------- Main Fetch Handler ----------
export default {
  async fetch(request, env, ctx) {
    const url = new URL(request.url);
    const path = url.pathname;
    const method = request.method.toUpperCase();

    try {
      if (!path.startsWith("/api/")) {
        if (env.ASSETS) {
          const assetRes = await env.ASSETS.fetch(request);
          if (assetRes.status !== 404 || method !== "GET") return assetRes;
          return env.ASSETS.fetch(new Request(new URL("/index.html", url.origin), request));
        }
        return errRes("Not found", 404);
      }

      // Public health & auth status endpoints
      if (path === "/api/health" && method === "GET") {
        return jsonRes({ ok: true, service: "bike-api", ts: nowIso() });
      }

      if (path === "/api/auth/status" && method === "GET") {
        const pinRow = await env.DB.prepare("SELECT value FROM app_config WHERE key = 'pin_hash'").first();
        const pinSet = !!(pinRow && pinRow.value);
        const authed = pinSet ? await isAuthenticated(request, env) : false;
        return jsonRes({ ok: true, pin_set: pinSet, authenticated: authed });
      }

      if (path === "/api/auth/setup" && method === "POST") {
        const pinRow = await env.DB.prepare("SELECT value FROM app_config WHERE key = 'pin_hash'").first();
        if (pinRow && pinRow.value) return errRes("PIN is already set.", 409);
        const body = await request.json();
        const pin = toAsciiDigits(String(body.pin || "")).trim();
        if (!/^\d{4,8}$/.test(pin)) return errRes("Please enter a 4 to 8 digit PIN.");
        const salt = toHex(crypto.getRandomValues(new Uint8Array(16)));
        const hash = await hashPin(pin, salt);
        const ts = nowIso();
        await env.DB.batch([
          env.DB.prepare("INSERT OR REPLACE INTO app_config (key, value, updated_at) VALUES ('pin_salt', ?, ?)").bind(salt, ts),
          env.DB.prepare("INSERT OR REPLACE INTO app_config (key, value, updated_at) VALUES ('pin_hash', ?, ?)").bind(hash, ts),
        ]);
        const secret = await getSessionSecret(env);
        const token = await signToken({ role: "owner", iat: Math.floor(Date.now() / 1000), exp: Math.floor(Date.now() / 1000) + SESSION_TTL_SEC }, secret);
        logEvent("owner_pin_setup");
        return jsonRes({ ok: true, authenticated: true }, 201, { "Set-Cookie": buildSessionCookie(token) });
      }

      if (path === "/api/auth/login" && method === "POST") {
        const body = await request.json();
        const pin = toAsciiDigits(String(body.pin || "")).trim();
        const saltRow = await env.DB.prepare("SELECT value FROM app_config WHERE key = 'pin_salt'").first();
        const hashRow = await env.DB.prepare("SELECT value FROM app_config WHERE key = 'pin_hash'").first();
        if (!saltRow?.value || !hashRow?.value) return errRes("Please set up a PIN first.", 400);
        const computed = await hashPin(pin, saltRow.value);
        if (!timingSafeEq(computed, hashRow.value)) return errRes("Incorrect PIN. Please try again.", 401);
        const secret = await getSessionSecret(env);
        const token = await signToken({ role: "owner", iat: Math.floor(Date.now() / 1000), exp: Math.floor(Date.now() / 1000) + SESSION_TTL_SEC }, secret);
        return jsonRes({ ok: true, authenticated: true }, 200, { "Set-Cookie": buildSessionCookie(token) });
      }

      if (path === "/api/auth/logout" && method === "POST") {
        return jsonRes({ ok: true }, 200, { "Set-Cookie": buildSessionCookie("", 0) });
      }

      // ---------- Everything below requires owner auth ----------
      const authed = await isAuthenticated(request, env);
      if (!authed) return errRes("Please unlock with your PIN.", 401, { needs_auth: true });

      const idemKey = request.headers.get("X-Idempotency-Key");
      if (["POST", "PUT", "PATCH"].includes(method) && idemKey) {
        const replay = await checkIdempotency(env, idemKey);
        if (replay) return replay;
      }

      // ---------- Change PIN ----------
      if (path === "/api/auth/change-pin" && method === "POST") {
        const body = await request.json();
        const oldPin = toAsciiDigits(String(body.old_pin || "")).trim();
        const newPin = toAsciiDigits(String(body.new_pin || "")).trim();
        if (!/^\d{4,8}$/.test(newPin)) return errRes("New PIN must be 4 to 8 digits.");
        const saltRow = await env.DB.prepare("SELECT value FROM app_config WHERE key = 'pin_salt'").first();
        const hashRow = await env.DB.prepare("SELECT value FROM app_config WHERE key = 'pin_hash'").first();
        const oldHash = await hashPin(oldPin, saltRow.value);
        if (!timingSafeEq(oldHash, hashRow.value)) return errRes("Current PIN is incorrect.", 401);
        const newSalt = toHex(crypto.getRandomValues(new Uint8Array(16)));
        const newHash = await hashPin(newPin, newSalt);
        const ts = nowIso();
        await env.DB.batch([
          env.DB.prepare("INSERT OR REPLACE INTO app_config (key, value, updated_at) VALUES ('pin_salt', ?, ?)").bind(newSalt, ts),
          env.DB.prepare("INSERT OR REPLACE INTO app_config (key, value, updated_at) VALUES ('pin_hash', ?, ?)").bind(newHash, ts),
        ]);
        return jsonRes({ ok: true });
      }

      // ---------- Private R2 Media ----------
      if (path === "/api/media/upload" && method === "POST") {
        const ct = request.headers.get("Content-Type") || "";
        let fileBuf, mimeType = "image/jpeg", category = "other", bikeId = null;
        if (ct.includes("multipart/form-data")) {
          const form = await request.formData();
          const file = form.get("file");
          if (!file || typeof file === "string") return errRes("No file received.");
          mimeType = file.type || "image/jpeg";
          category = String(form.get("category") || "other");
          bikeId = form.get("bike_id") ? String(form.get("bike_id")) : null;
          fileBuf = await file.arrayBuffer();
        } else {
          const body = await request.json();
          if (!body.data_base64) return errRes("File data is empty.");
          mimeType = body.mime_type || "image/jpeg";
          category = body.category || "other";
          bikeId = body.bike_id || null;
          const b64 = body.data_base64.includes(",") ? body.data_base64.split(",")[1] : body.data_base64;
          const bin = atob(b64);
          const arr = new Uint8Array(bin.length);
          for (let i = 0; i < bin.length; i++) arr[i] = bin.charCodeAt(i);
          fileBuf = arr.buffer;
        }
        if (fileBuf.byteLength > MAX_MEDIA_BYTES) return errRes("File must be smaller than 10 MB.", 413);
        const ext = mimeType.includes("pdf") ? "pdf" : mimeType.includes("png") ? "png" : mimeType.includes("webp") ? "webp" : "jpg";
        const safeCat = category.replace(/[^a-z_]/gi, "").toLowerCase() || "other";
        const key = `${safeCat}/${crypto.randomUUID()}.${ext}`;
        await env.MEDIA.put(key, fileBuf, { httpMetadata: { contentType: mimeType } });
        await env.DB.prepare(
          "INSERT INTO media_files (key, bike_id, category, mime_type, size_bytes, created_at) VALUES (?, ?, ?, ?, ?, ?)"
        ).bind(key, bikeId, safeCat, mimeType, fileBuf.byteLength, nowIso()).run();
        return jsonRes({ ok: true, key, mime_type: mimeType, size_bytes: fileBuf.byteLength }, 201);
      }

      if (path.startsWith("/api/media/") && method === "GET") {
        const key = decodeURIComponent(path.slice("/api/media/".length));
        if (!key || key.includes("..")) return errRes("Invalid file key.", 400);
        const obj = await env.MEDIA.get(key);
        if (!obj) return errRes("File not found.", 404);
        const headers = new Headers();
        obj.writeHttpMetadata(headers);
        headers.set("Cache-Control", "private, max-age=3600");
        headers.set("X-Content-Type-Options", "nosniff");
        return new Response(obj.body, { headers });
      }

      // ---------- AI Status, OCR & Voice Parsing ----------
      if (path === "/api/ai/status" && method === "GET") {
        const q = await getAiQuota(env);
        return jsonRes({ ok: true, ...q });
      }

      if (path === "/api/ai/ocr" && method === "POST") {
        const q = await getAiQuota(env);
        if (!q.claude_configured) {
          return jsonRes({
            ok: false,
            error: "Claude API key is not configured yet. Add ANTHROPIC_API_KEY secret on bike-api Worker to enable auto OCR.",
            needs_claude_key: true,
          }, 503);
        }
        if (q.used >= q.limit) {
          return errRes(`Daily AI limit (${q.limit}) reached. Please enter values manually.`, 429);
        }
        const body = await request.json();
        const task = body.task || "meter"; // meter | pump | receipt | document
        let mediaType = body.mime_type || "image/jpeg";
        let b64 = body.data_base64 || "";
        if (b64.includes(",")) {
          const m = b64.match(/^data:([^;]+);base64,/);
          if (m) mediaType = m[1];
          b64 = b64.split(",")[1];
        }
        if (!b64 && body.media_key) {
          const obj = await env.MEDIA.get(body.media_key);
          if (!obj) return errRes("Photo not found.", 404);
          mediaType = obj.httpMetadata?.contentType || "image/jpeg";
          const bytes = new Uint8Array(await obj.arrayBuffer());
          let bin = "";
          for (let i = 0; i < bytes.length; i += 0x8000) {
            bin += String.fromCharCode(...bytes.subarray(i, i + 0x8000));
          }
          b64 = btoa(bin);
        }
        if (!b64) return errRes("No photo provided.");

        const prompts = {
          meter: `You read motorcycle dashboard/odometer photos. Extract ONLY the TOTAL ODOMETER (ODO) reading, NOT trip meter (TRIP A/B), NOT clock/time, NOT speed, NOT fuel bar.
Return strictly valid JSON:
{"odo_km": number|null, "raw_text": string, "confidence": "high"|"medium"|"low", "warning_mr": string|null}
If blurry/glare/uncertain or decimal dot unclear (e.g., 1350.0 vs 13500), set confidence "low" and explain briefly in Marathi in warning_mr.`,
          pump: `You read petrol pump dispenser displays in India. Extract sale amount (₹), volume/litres (L), and rate per litre (₹/L).
Return strictly valid JSON:
{"amount": number|null, "qty_l": number|null, "rate": number|null, "confidence": "high"|"medium"|"low", "warning_mr": string|null}`,
          receipt: `You read Indian petrol pump or garage receipts/slips. Extract pump/vendor name, date (YYYY-MM-DD), bill number, litres, rate, total amount.
Return strictly valid JSON:
{"vendor_name": string|null, "date": string|null, "bill_number": string|null, "qty_l": number|null, "rate": number|null, "amount": number|null, "confidence": "high"|"medium"|"low", "warning_mr": string|null}`,
          document: `You read Indian vehicle government documents (RC book, PUC certificate, Motor Insurance policy, Driving License, Invoice, Warranty). Extract document type, title, document/policy number, vehicle registration number, issuer, issue date, valid from, and EXPIRY DATE (YYYY-MM-DD format strictly). Never invent dates.
Return strictly valid JSON:
{"doc_type": "RC"|"PUC"|"INSURANCE"|"LICENSE"|"INVOICE"|"WARRANTY"|"OTHER", "title": string|null, "doc_number": string|null, "vehicle_number": string|null, "issuer": string|null, "issue_date": string|null, "valid_from": string|null, "expiry_date": string|null, "cost": number|null, "confidence": "high"|"medium"|"low", "warning_mr": string|null}`,
        };

        const contentBlock = mediaType === "application/pdf"
          ? { type: "document", source: { type: "base64", media_type: "application/pdf", data: b64 } }
          : { type: "image", source: { type: "base64", media_type: mediaType, data: b64 } };

        const aiText = await callClaude(
          env,
          [{ role: "user", content: [contentBlock, { type: "text", text: prompts[task] || prompts.meter }] }],
          "You are a precise OCR extraction assistant for an Indian motorcycle log app. Always return ONLY a single valid JSON object.",
          600
        );
        await bumpAiQuota(env, q.today, q.used);
        const parsed = extractJsonObject(aiText);
        logEvent("ai_ocr", { task, ok: !!parsed });
        if (!parsed) return errRes("Could not read image. Please retake photo or enter manually.", 422);
        return jsonRes({ ok: true, task, data: parsed, ai_used_today: q.used + 1, ai_daily_limit: q.limit });
      }

      if (path === "/api/ai/parse-voice" && method === "POST") {
        const body = await request.json();
        const transcript = String(body.transcript || "").trim();
        if (!transcript) return errRes("Voice text is empty.");
        const q = await getAiQuota(env);
        if (q.claude_configured && q.used < q.limit) {
          try {
            const aiText = await callClaude(
              env,
              [{
                role: "user",
                content: `Parse this Marathi/Hindi/English voice note from a motorcycle rider into structured JSON.
Voice note: "${transcript}"
Return strictly valid JSON:
{"intent": "refuel"|"ride_start"|"ride_close"|"stop"|"maintenance"|"note", "place": string|null, "qty_l": number|null, "rate": number|null, "amount": number|null, "odo_km": number|null, "is_full_tank": boolean|null, "item_name": string|null, "vendor_name": string|null, "note": string}`
              }],
              "Return ONLY valid JSON. Understand Marathi spoken numbers (अडीच=2.5, दीड=1.5, साडे पाच=5.5, एकशे पाच रुपये चाळीस पैसे=105.40).",
              400
            );
            await bumpAiQuota(env, q.today, q.used);
            const parsed = extractJsonObject(aiText);
            if (parsed) return jsonRes({ ok: true, data: { ...parsed, transcript, source: "claude" } });
          } catch (e) {
            logEvent("ai_voice_fallback", { err: String(e.message).slice(0, 80) });
          }
        }
        return jsonRes({ ok: true, data: parseVoiceLocally(transcript) });
      }

      // ---------- Bikes (Asset Master) ----------
      if (path === "/api/bikes" && method === "GET") {
        const res = await env.DB.prepare("SELECT * FROM bikes WHERE is_active = 1 ORDER BY created_at ASC").all();
        const bikes = res.results || [];
        const enriched = [];
        for (const b of bikes) {
          const latest = await getLatestReading(env, b.id);
          const openRide = await getOpenRide(env, b.id);
          enriched.push({ ...b, latest_odo_m: latest ? latest.odo_m : b.initial_odo_m, open_ride: openRide });
        }
        return jsonRes({ ok: true, bikes: enriched });
      }

      if (path === "/api/bikes" && method === "POST") {
        const body = await request.json();
        const name = String(body.name || "").trim();
        if (!name) return errRes("Please enter a bike name.");
        const id = uid("bike");
        const ts = nowIso();
        const initOdoM = kmToM(body.initial_odo_km ?? 0) ?? 0;
        const tankCapMl = body.tank_capacity_l !== undefined && body.tank_capacity_l !== "" ? lToMl(body.tank_capacity_l) : null;
        const initFuelMl = body.initial_fuel_l !== undefined && body.initial_fuel_l !== "" ? lToMl(body.initial_fuel_l) : null;
        const expMileage = parseNum(body.expected_mileage_kmpl);
        const purchasePricePaise = body.purchase_price !== undefined && body.purchase_price !== "" ? rsToPaise(body.purchase_price) : null;
        const businessDate = body.purchase_date || todayIst();

        const stmts = [
          env.DB.prepare(`INSERT INTO bikes (
            id, name, brand, model, reg_number, bike_type, tank_capacity_ml, initial_odo_m,
            initial_fuel_ml, expected_mileage_kmpl, purchase_date, showroom, purchase_price_paise,
            warranty_end_date, photo_key, is_active, created_at, updated_at
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 1, ?, ?)`).bind(
            id, name, body.brand || null, body.model || null,
            body.reg_number ? String(body.reg_number).toUpperCase().trim() : null,
            body.bike_type || "motorcycle", tankCapMl, initOdoM, initFuelMl, expMileage,
            body.purchase_date || null, body.showroom || null, purchasePricePaise,
            body.warranty_end_date || null, body.photo_key || null, ts, ts
          ),
          env.DB.prepare(`INSERT INTO readings (
            id, bike_id, odo_m, reading_at, business_date, source, photo_key, note, created_at, updated_at
          ) VALUES (?, ?, ?, ?, ?, 'initial', ?, 'Opening reading', ?, ?)`).bind(
            uid("rdg"), id, initOdoM, ts, businessDate, body.meter_photo_key || null, ts, ts
          ),
        ];

        // Optional first service schedule during onboarding
        if (body.first_service_date || body.first_service_km) {
          stmts.push(
            env.DB.prepare(`INSERT INTO service_schedules (
              id, bike_id, title, service_type, due_date, due_odo_m, warn_days_before, warn_km_before, status, created_at, updated_at
            ) VALUES (?, ?, 'First Service', 'regular', ?, ?, 7, 100, 'active', ?, ?)`).bind(
              uid("svc"), id, body.first_service_date || null,
              body.first_service_km ? kmToM(body.first_service_km) : null, ts, ts
            )
          );
        }
        await env.DB.batch(stmts);
        const resp = { ok: true, id, bike: await env.DB.prepare("SELECT * FROM bikes WHERE id = ?").bind(id).first() };
        await saveIdempotency(env, idemKey, resp, 201);
        return jsonRes(resp, 201);
      }

      if (path.startsWith("/api/bikes/") && method === "PUT") {
        const id = path.split("/")[3];
        const existing = await env.DB.prepare("SELECT * FROM bikes WHERE id = ?").bind(id).first();
        if (!existing) return errRes("Bike not found.", 404);
        const body = await request.json();
        const tankCapMl = body.tank_capacity_l !== undefined ? (body.tank_capacity_l === "" || body.tank_capacity_l === null ? null : lToMl(body.tank_capacity_l)) : existing.tank_capacity_ml;
        const initFuelMl = body.initial_fuel_l !== undefined ? (body.initial_fuel_l === "" || body.initial_fuel_l === null ? null : lToMl(body.initial_fuel_l)) : existing.initial_fuel_ml;
        const expMileage = body.expected_mileage_kmpl !== undefined ? parseNum(body.expected_mileage_kmpl) : existing.expected_mileage_kmpl;
        await env.DB.prepare(`UPDATE bikes SET
          name = ?, brand = ?, model = ?, reg_number = ?, bike_type = ?, tank_capacity_ml = ?,
          initial_fuel_ml = ?, expected_mileage_kmpl = ?, purchase_date = ?, showroom = ?,
          purchase_price_paise = ?, warranty_end_date = ?, photo_key = ?, updated_at = ?
          WHERE id = ?`).bind(
          body.name ? String(body.name).trim() : existing.name,
          body.brand !== undefined ? body.brand : existing.brand,
          body.model !== undefined ? body.model : existing.model,
          body.reg_number !== undefined ? (body.reg_number ? String(body.reg_number).toUpperCase().trim() : null) : existing.reg_number,
          body.bike_type || existing.bike_type,
          tankCapMl, initFuelMl, expMileage,
          body.purchase_date !== undefined ? body.purchase_date : existing.purchase_date,
          body.showroom !== undefined ? body.showroom : existing.showroom,
          body.purchase_price !== undefined ? (body.purchase_price === "" || body.purchase_price === null ? null : rsToPaise(body.purchase_price)) : existing.purchase_price_paise,
          body.warranty_end_date !== undefined ? body.warranty_end_date : existing.warranty_end_date,
          body.photo_key !== undefined ? body.photo_key : existing.photo_key,
          nowIso(), id
        ).run();
        return jsonRes({ ok: true, bike: await env.DB.prepare("SELECT * FROM bikes WHERE id = ?").bind(id).first() });
      }

      if (path.startsWith("/api/bikes/") && method === "DELETE") {
        const id = path.split("/")[3];
        await env.DB.prepare("UPDATE bikes SET is_active = 0, updated_at = ? WHERE id = ?").bind(nowIso(), id).run();
        return jsonRes({ ok: true });
      }

      // ---------- Dashboard (आज tab) ----------
      if (path === "/api/dashboard" && method === "GET") {
        const bikesRes = await env.DB.prepare("SELECT * FROM bikes WHERE is_active = 1 ORDER BY created_at ASC").all();
        const bikes = bikesRes.results || [];
        const alerts = await buildAlerts(env);
        const ai = await getAiQuota(env);
        const today = todayIst();

        if (bikes.length === 0) {
          return jsonRes({ ok: true, bikes: [], selected_bike: null, alerts, alert_count: alerts.length, ai, today });
        }

        const reqBikeId = url.searchParams.get("bike_id");
        const bike = bikes.find((b) => b.id === reqBikeId) || bikes[0];
        const latestReading = await getLatestReading(env, bike.id);
        const latestOdoM = latestReading ? latestReading.odo_m : bike.initial_odo_m;
        const openRide = await getOpenRide(env, bike.id);

        const todayRidesRes = await env.DB.prepare(
          "SELECT * FROM rides WHERE bike_id = ? AND business_date = ? ORDER BY start_at DESC"
        ).bind(bike.id, today).all();
        const todayRides = todayRidesRes.results || [];
        const todayCompletedM = todayRides
          .filter((r) => r.status !== "open" && r.distance_m)
          .reduce((s, r) => s + r.distance_m, 0);

        const monthPrefix = today.slice(0, 7);
        const monthRidesRes = await env.DB.prepare(
          "SELECT COALESCE(SUM(distance_m), 0) AS total_m, COUNT(*) AS cnt FROM rides WHERE bike_id = ? AND business_date LIKE ? AND status != 'open'"
        ).bind(bike.id, monthPrefix + "%").first();
        const monthFuelRes = await env.DB.prepare(
          "SELECT COALESCE(SUM(amount_paise), 0) AS amt, COALESCE(SUM(qty_ml), 0) AS qty FROM fuel_logs WHERE bike_id = ? AND business_date LIKE ?"
        ).bind(bike.id, monthPrefix + "%").first();
        const monthMaintRes = await env.DB.prepare(
          "SELECT COALESCE(SUM(total_paise), 0) AS amt FROM maintenance_bills WHERE bike_id = ? AND business_date LIKE ?"
        ).bind(bike.id, monthPrefix + "%").first();

        const fuelLogsRes = await env.DB.prepare(
          "SELECT * FROM fuel_logs WHERE bike_id = ? ORDER BY odo_m DESC, filled_at DESC"
        ).bind(bike.id).all();
        const fuelAnalytics = computeFuelAnalytics(bike, fuelLogsRes.results || [], latestOdoM);

        // Recent mixed activity (last 5)
        const recRides = await env.DB.prepare("SELECT id, 'ride' AS kind, business_date, start_at AS ts, start_odo_m, end_odo_m, distance_m, start_place, end_place, status, close_method FROM rides WHERE bike_id = ? ORDER BY start_at DESC LIMIT 5").bind(bike.id).all();
        const recFuel = await env.DB.prepare("SELECT id, 'fuel' AS kind, business_date, filled_at AS ts, odo_m, qty_ml, amount_paise, pump_name, is_full_tank FROM fuel_logs WHERE bike_id = ? ORDER BY filled_at DESC LIMIT 5").bind(bike.id).all();
        const recBills = await env.DB.prepare("SELECT id, 'bill' AS kind, business_date, created_at AS ts, odo_m, total_paise, vendor_name FROM maintenance_bills WHERE bike_id = ? ORDER BY created_at DESC LIMIT 5").bind(bike.id).all();
        const activity = [...(recRides.results || []), ...(recFuel.results || []), ...(recBills.results || [])]
          .sort((a, b) => (b.ts || "").localeCompare(a.ts || ""))
          .slice(0, 6);

        const bikeAlerts = alerts.filter((a) => a.bike_id === bike.id);
        return jsonRes({
          ok: true,
          today,
          bikes,
          selected_bike: bike,
          latest_reading: latestReading,
          latest_odo_m: latestOdoM,
          open_ride: openRide,
          today_completed_m: todayCompletedM,
          today_ride_count: todayRides.length,
          month_summary: {
            month: monthPrefix,
            distance_m: monthRidesRes?.total_m || 0,
            rides: monthRidesRes?.cnt || 0,
            fuel_paise: monthFuelRes?.amt || 0,
            fuel_ml: monthFuelRes?.qty || 0,
            maint_paise: monthMaintRes?.amt || 0,
          },
          fuel_analytics: fuelAnalytics,
          bike_alerts: bikeAlerts,
          alerts,
          alert_count: alerts.length,
          recent_activity: activity,
          ai,
        });
      }

      // ---------- Rides & Auto-Rollover ----------
      if (path === "/api/rides/start" && method === "POST") {
        const body = await request.json();
        const bikeId = body.bike_id;
        if (!bikeId) return errRes("Please select a bike.");
        const bike = await env.DB.prepare("SELECT * FROM bikes WHERE id = ?").bind(bikeId).first();
        if (!bike) return errRes("Bike not found.", 404);

        const odoM = kmToM(body.odo_km);
        if (odoM === null || odoM < 0) return errRes("Please enter a valid odometer reading.");

        const latest = await getLatestReading(env, bikeId);
        const minOdoM = latest ? latest.odo_m : bike.initial_odo_m;
        if (odoM < minOdoM) {
          return errRes(`Reading cannot be lower than last reading (${(minOdoM / 1000).toFixed(1)} km).`, 422, {
            min_odo_m: minOdoM,
          });
        }

        const ts = body.at || nowIso();
        const businessDate = body.business_date || toIstDateStr(ts);
        const openRide = await getOpenRide(env, bikeId);
        const mode = body.mode || "auto"; // auto | rollover | keep_open

        // If an open ride exists and caller hasn't confirmed rollover or keep_open yet -> return prompt!
        if (openRide && mode === "auto") {
          return jsonRes({
            ok: false,
            needs_rollover_confirm: true,
            open_ride: openRide,
            proposed_odo_m: odoM,
            proposed_date: businessDate,
            prev_distance_m: odoM - openRide.start_odo_m,
            is_different_day: openRide.business_date !== businessDate,
          }, 409);
        }

        const readingId = uid("rdg");
        const stmts = [
          env.DB.prepare(`INSERT INTO readings (
            id, bike_id, odo_m, reading_at, business_date, source, ocr_raw_value, photo_key, note, created_at, updated_at
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`).bind(
            readingId, bikeId, odoM, ts, businessDate,
            body.source || "manual", body.ocr_raw_value || null, body.photo_key || null,
            body.note || null, ts, ts
          ),
        ];

        if (openRide && mode === "keep_open") {
          // Keep existing ride open; optionally append a stop
          if (body.place) {
            const stops = safeJsonParse(openRide.stops_json, []);
            stops.push({ name: body.place, time: ts, note: body.note || "", odo_m: odoM });
            stmts.push(
              env.DB.prepare("UPDATE rides SET stops_json = ?, updated_at = ? WHERE id = ?")
                .bind(JSON.stringify(stops), ts, openRide.id)
            );
          }
          await env.DB.batch(stmts);
          const resp = { ok: true, mode: "keep_open", reading_id: readingId, ride: await env.DB.prepare("SELECT * FROM rides WHERE id = ?").bind(openRide.id).first() };
          await saveIdempotency(env, idemKey, resp, 200);
          return jsonRes(resp);
        }

        // Atomic rollover: close previous open ride AND open new ride using the EXACT SAME reading!
        let closedRide = null;
        if (openRide && mode === "rollover") {
          const prevDistM = odoM - openRide.start_odo_m;
          stmts.push(
            env.DB.prepare(`UPDATE rides SET
              end_reading_id = ?, end_odo_m = ?, end_at = NULL, end_time_known = 0,
              distance_m = ?, status = 'auto_closed', close_method = 'rollover', updated_at = ?
              WHERE id = ? AND status = 'open'`).bind(readingId, odoM, prevDistM, ts, openRide.id)
          );
          closedRide = { id: openRide.id, business_date: openRide.business_date, distance_m: prevDistM };
        }

        const newRideId = uid("ride");
        stmts.push(
          env.DB.prepare(`INSERT INTO rides (
            id, bike_id, business_date, start_reading_id, start_odo_m, start_at, start_place,
            status, stops_json, note, created_at, updated_at
          ) VALUES (?, ?, ?, ?, ?, ?, ?, 'open', '[]', ?, ?, ?)`).bind(
            newRideId, bikeId, businessDate, readingId, odoM, ts, body.place || null, body.note || null, ts, ts
          )
        );
        await env.DB.batch(stmts);

        const newRide = await env.DB.prepare("SELECT * FROM rides WHERE id = ?").bind(newRideId).first();
        const gapM = (!openRide && odoM > minOdoM && latest && latest.source !== "initial") ? (odoM - minOdoM) : 0;
        const resp = {
          ok: true,
          mode: closedRide ? "rollover" : "started",
          reading_id: readingId,
          closed_ride: closedRide,
          ride: newRide,
          unrecorded_gap_m: gapM,
        };
        await saveIdempotency(env, idemKey, resp, 201);
        return jsonRes(resp, 201);
      }

      if (path.match(/^\/api\/rides\/[^/]+\/stop$/) && method === "POST") {
        const rideId = path.split("/")[3];
        const ride = await env.DB.prepare("SELECT * FROM rides WHERE id = ?").bind(rideId).first();
        if (!ride) return errRes("Ride not found.", 404);
        const body = await request.json();
        const place = String(body.name || body.place || "").trim();
        if (!place) return errRes("Enter a place name.");
        const stops = safeJsonParse(ride.stops_json, []);
        stops.push({ name: place, time: body.time || nowIso(), note: body.note || "", lat: body.lat ?? null, lng: body.lng ?? null });
        await env.DB.prepare("UPDATE rides SET stops_json = ?, updated_at = ? WHERE id = ?")
          .bind(JSON.stringify(stops), nowIso(), rideId).run();
        return jsonRes({ ok: true, ride: await env.DB.prepare("SELECT * FROM rides WHERE id = ?").bind(rideId).first() });
      }

      if (path.match(/^\/api\/rides\/[^/]+\/close$/) && method === "POST") {
        const rideId = path.split("/")[3];
        const ride = await env.DB.prepare("SELECT * FROM rides WHERE id = ?").bind(rideId).first();
        if (!ride) return errRes("Ride not found.", 404);
        if (ride.status !== "open") return errRes("This ride is already closed.", 409);
        const body = await request.json();
        const odoM = kmToM(body.odo_km);
        if (odoM === null) return errRes("Enter a valid closing reading.");
        if (odoM < ride.start_odo_m) {
          return errRes(`Closing reading cannot be lower than start (${(ride.start_odo_m / 1000).toFixed(1)} km).`, 422);
        }
        const latest = await getLatestReading(env, ride.bike_id);
        if (latest && odoM < latest.odo_m) {
          return errRes(`Closing reading cannot be lower than last reading (${(latest.odo_m / 1000).toFixed(1)} km).`, 422);
        }
        const ts = body.at || nowIso();
        const businessDate = toIstDateStr(ts);
        const readingId = uid("rdg");
        const distM = odoM - ride.start_odo_m;
        const closeMethod = businessDate > ride.business_date ? "overnight_closed" : "manual";

        await env.DB.batch([
          env.DB.prepare(`INSERT INTO readings (
            id, bike_id, odo_m, reading_at, business_date, source, ocr_raw_value, photo_key, note, created_at, updated_at
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`).bind(
            readingId, ride.bike_id, odoM, ts, businessDate,
            body.source || "manual", body.ocr_raw_value || null, body.photo_key || null,
            body.note || null, ts, ts
          ),
          env.DB.prepare(`UPDATE rides SET
            end_reading_id = ?, end_odo_m = ?, end_at = ?, end_time_known = 1, end_place = ?,
            distance_m = ?, status = 'closed', close_method = ?, note = COALESCE(?, note), updated_at = ?
            WHERE id = ?`).bind(
            readingId, odoM, ts, body.place || null, distM, closeMethod, body.note || null, ts, rideId
          ),
        ]);
        const updated = await env.DB.prepare("SELECT * FROM rides WHERE id = ?").bind(rideId).first();
        const resp = { ok: true, ride: updated, distance_m: distM };
        await saveIdempotency(env, idemKey, resp, 200);
        return jsonRes(resp);
      }

      if (path.match(/^\/api\/rides\/[^/]+\/correct$/) && method === "PUT") {
        const rideId = path.split("/")[3];
        const ride = await env.DB.prepare("SELECT * FROM rides WHERE id = ?").bind(rideId).first();
        if (!ride) return errRes("Ride not found.", 404);
        const body = await request.json();
        const newEndM = body.end_odo_km !== undefined ? kmToM(body.end_odo_km) : ride.end_odo_m;
        const newStartM = body.start_odo_km !== undefined ? kmToM(body.start_odo_km) : ride.start_odo_m;
        if (newEndM !== null && newEndM < newStartM) return errRes("Closing reading cannot be lower than start.");
        const ts = nowIso();
        const reason = String(body.reason || "Manual edit").trim();
        const stmts = [
          env.DB.prepare(`UPDATE rides SET
            start_odo_m = ?, end_odo_m = ?, distance_m = ?, start_place = ?, end_place = ?,
            note = ?, is_corrected = 1, correction_note = ?, updated_at = ?
            WHERE id = ?`).bind(
            newStartM, newEndM, newEndM !== null ? (newEndM - newStartM) : null,
            body.start_place !== undefined ? body.start_place : ride.start_place,
            body.end_place !== undefined ? body.end_place : ride.end_place,
            body.note !== undefined ? body.note : ride.note,
            reason, ts, rideId
          ),
        ];
        // If rollover-linked and user chose linked correction, update next ride's start too!
        if (body.correction_mode === "linked" && ride.end_reading_id && newEndM !== null) {
          const nextRide = await env.DB.prepare(
            "SELECT * FROM rides WHERE start_reading_id = ? AND id != ?"
          ).bind(ride.end_reading_id, rideId).first();
          if (nextRide) {
            stmts.push(
              env.DB.prepare(`UPDATE rides SET start_odo_m = ?, distance_m = CASE WHEN end_odo_m IS NOT NULL THEN end_odo_m - ? ELSE NULL END, is_corrected = 1, correction_note = ?, updated_at = ? WHERE id = ?`)
                .bind(newEndM, newEndM, reason, ts, nextRide.id)
            );
          }
          stmts.push(env.DB.prepare("UPDATE readings SET odo_m = ?, updated_at = ? WHERE id = ?").bind(newEndM, ts, ride.end_reading_id));
        }
        await env.DB.batch(stmts);
        const after = await env.DB.prepare("SELECT * FROM rides WHERE id = ?").bind(rideId).first();
        await logAudit(env, "ride", rideId, "correct", ride, after, reason);
        return jsonRes({ ok: true, ride: after });
      }

      // ---------- History (नोंदी tab) ----------
      if (path === "/api/history" && method === "GET") {
        const bikeId = url.searchParams.get("bike_id");
        const month = url.searchParams.get("month") || "";
        const whereBike = bikeId ? "bike_id = ?" : "1=1";
        const whereMonth = month ? "AND business_date LIKE ?" : "";
        const args = [...(bikeId ? [bikeId] : []), ...(month ? [month + "%"] : [])];

        const [ridesR, fuelR, billsR] = await Promise.all([
          env.DB.prepare(`SELECT * FROM rides WHERE ${whereBike} ${whereMonth} ORDER BY business_date DESC, start_at DESC LIMIT 200`).bind(...args).all(),
          env.DB.prepare(`SELECT * FROM fuel_logs WHERE ${whereBike} ${whereMonth} ORDER BY business_date DESC, filled_at DESC LIMIT 200`).bind(...args).all(),
          env.DB.prepare(`SELECT * FROM maintenance_bills WHERE ${whereBike} ${whereMonth} ORDER BY business_date DESC, created_at DESC LIMIT 200`).bind(...args).all(),
        ]);

        const byDate = {};
        const push = (d, item) => { (byDate[d] ||= []).push(item); };
        for (const r of (ridesR.results || [])) {
          push(r.business_date, { kind: "ride", ...r, stops: safeJsonParse(r.stops_json, []) });
        }
        for (const f of (fuelR.results || [])) push(f.business_date, { kind: "fuel", ...f });
        for (const b of (billsR.results || [])) push(b.business_date, { kind: "bill", ...b });

        const groups = Object.keys(byDate).sort((a, b) => b.localeCompare(a)).map((date) => ({
          date,
          items: byDate[date],
          total_distance_m: byDate[date].filter((x) => x.kind === "ride" && x.distance_m).reduce((s, x) => s + x.distance_m, 0),
          total_spend_paise: byDate[date].reduce((s, x) => s + (x.kind === "fuel" ? x.amount_paise : x.kind === "bill" ? x.total_paise : 0), 0),
        }));
        return jsonRes({ ok: true, groups });
      }

      // ---------- Fuel Logs ----------
      if (path === "/api/fuel" && method === "GET") {
        const bikeId = url.searchParams.get("bike_id");
        const month = url.searchParams.get("month") || "";
        const bike = bikeId ? await env.DB.prepare("SELECT * FROM bikes WHERE id = ?").bind(bikeId).first() : null;
        const sql = bikeId
          ? `SELECT * FROM fuel_logs WHERE bike_id = ? ${month ? "AND business_date LIKE ?" : ""} ORDER BY business_date DESC, odo_m DESC`
          : `SELECT * FROM fuel_logs ${month ? "WHERE business_date LIKE ?" : ""} ORDER BY business_date DESC, odo_m DESC LIMIT 200`;
        const args = [...(bikeId ? [bikeId] : []), ...(month ? [month + "%"] : [])];
        const logsRes = await env.DB.prepare(sql).bind(...args).all();
        const logs = logsRes.results || [];
        let analytics = null;
        if (bike) {
          const allLogs = await env.DB.prepare("SELECT * FROM fuel_logs WHERE bike_id = ? ORDER BY odo_m DESC").bind(bike.id).all();
          const latest = await getLatestReading(env, bike.id);
          analytics = computeFuelAnalytics(bike, allLogs.results || [], latest ? latest.odo_m : bike.initial_odo_m);
        }
        return jsonRes({ ok: true, fuel_logs: logs, analytics });
      }

      if (path === "/api/fuel" && method === "POST") {
        const body = await request.json();
        const bikeId = body.bike_id;
        const bike = await env.DB.prepare("SELECT * FROM bikes WHERE id = ?").bind(bikeId).first();
        if (!bike) return errRes("Bike not found.", 404);
        const odoM = kmToM(body.odo_km);
        const qtyMl = lToMl(body.qty_l);
        const ratePaise = rsToPaise(body.rate);
        if (odoM === null || odoM < 0) return errRes("Enter a valid odometer reading.");
        if (!qtyMl || qtyMl <= 0) return errRes("Fuel quantity must be greater than zero.");
        if (!ratePaise || ratePaise <= 0) return errRes("Enter the fuel rate per litre.");
        if (bike.tank_capacity_ml && qtyMl > bike.tank_capacity_ml * 1.1) {
          return errRes(`Fuel qty exceeds tank size (${(bike.tank_capacity_ml / 1000).toFixed(1)} L). Please verify.`, 422);
        }
        const computedAmountPaise = Math.round((qtyMl / 1000) * ratePaise);
        const amountPaise = (body.amount !== undefined && body.amount !== "" && body.amount !== null)
          ? rsToPaise(body.amount)
          : computedAmountPaise;
        const ts = body.filled_at || nowIso();
        const businessDate = body.business_date || toIstDateStr(ts);
        const openRide = await getOpenRide(env, bikeId);
        const readingId = uid("rdg");
        const fuelId = uid("fuel");

        if (body.pump_name) {
          await upsertVendor(env, body.pump_name, "pump", null, body.place || null);
        }

        await env.DB.batch([
          env.DB.prepare(`INSERT INTO readings (
            id, bike_id, odo_m, reading_at, business_date, source, photo_key, note, created_at, updated_at
          ) VALUES (?, ?, ?, ?, ?, 'refuel', ?, ?, ?, ?)`).bind(
            readingId, bikeId, odoM, ts, businessDate, body.meter_photo_key || null, "Refuel reading", ts, ts
          ),
          env.DB.prepare(`INSERT INTO fuel_logs (
            id, bike_id, ride_id, reading_id, odo_m, business_date, filled_at, pump_name, place,
            qty_ml, rate_paise, computed_amount_paise, amount_paise, amount_diff_reason,
            is_full_tank, payment_mode, meter_photo_key, pump_photo_key, receipt_photo_key,
            note, created_at, updated_at
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`).bind(
            fuelId, bikeId, openRide ? openRide.id : null, readingId, odoM, businessDate, ts,
            body.pump_name || null, body.place || null, qtyMl, ratePaise, computedAmountPaise,
            amountPaise, body.amount_diff_reason || null, body.is_full_tank ? 1 : 0,
            body.payment_mode || "UPI", body.meter_photo_key || null, body.pump_photo_key || null,
            body.receipt_photo_key || null, body.note || null, ts, ts
          ),
        ]);
        const created = await env.DB.prepare("SELECT * FROM fuel_logs WHERE id = ?").bind(fuelId).first();
        const resp = { ok: true, id: fuelId, fuel_log: created, ride_kept_open: !!openRide };
        await saveIdempotency(env, idemKey, resp, 201);
        return jsonRes(resp, 201);
      }

      if (path.startsWith("/api/fuel/") && method === "DELETE") {
        const id = path.split("/")[3];
        await env.DB.prepare("DELETE FROM fuel_logs WHERE id = ?").bind(id).run();
        return jsonRes({ ok: true });
      }

      // ---------- Auto-built Vendors & Items ----------
      if (path === "/api/vendors" && method === "GET") {
        const q = normName(url.searchParams.get("q") || "");
        const type = url.searchParams.get("type") || "";
        const res = await env.DB.prepare(
          `SELECT * FROM vendors WHERE 1=1 ${q ? "AND normalized_name LIKE ?" : ""} ${type ? "AND vendor_type = ?" : ""} ORDER BY use_count DESC, last_used_at DESC LIMIT 100`
        ).bind(...(q ? [`%${q}%`] : []), ...(type ? [type] : [])).all();
        return jsonRes({ ok: true, vendors: res.results || [] });
      }

      if (path === "/api/vendors" && method === "POST") {
        const body = await request.json();
        const id = await upsertVendor(env, body.name, body.vendor_type || "garage", body.phone, body.place);
        if (!id) return errRes("Enter vendor name.");
        return jsonRes({ ok: true, id, vendor: await env.DB.prepare("SELECT * FROM vendors WHERE id = ?").bind(id).first() }, 201);
      }

      if (path === "/api/items" && method === "GET") {
        const q = normName(url.searchParams.get("q") || "");
        const res = await env.DB.prepare(
          `SELECT * FROM items ${q ? "WHERE normalized_name LIKE ?" : ""} ORDER BY use_count DESC, last_used_at DESC LIMIT 150`
        ).bind(...(q ? [`%${q}%`] : [])).all();
        return jsonRes({ ok: true, items: res.results || [] });
      }

      if (path === "/api/items" && method === "POST") {
        const body = await request.json();
        const id = await upsertItem(env, body.name, body.category || "part", body.default_brand, body.last_rate ? rsToPaise(body.last_rate) : null);
        if (!id) return errRes("Enter item name.");
        return jsonRes({ ok: true, id, item: await env.DB.prepare("SELECT * FROM items WHERE id = ?").bind(id).first() }, 201);
      }

      // ---------- Maintenance & Parts Bills ----------
      if (path === "/api/maintenance" && method === "GET") {
        const bikeId = url.searchParams.get("bike_id");
        const month = url.searchParams.get("month") || "";
        const sql = bikeId
          ? `SELECT * FROM maintenance_bills WHERE bike_id = ? ${month ? "AND business_date LIKE ?" : ""} ORDER BY business_date DESC, created_at DESC`
          : `SELECT * FROM maintenance_bills ${month ? "WHERE business_date LIKE ?" : ""} ORDER BY business_date DESC, created_at DESC LIMIT 200`;
        const args = [...(bikeId ? [bikeId] : []), ...(month ? [month + "%"] : [])];
        const billsRes = await env.DB.prepare(sql).bind(...args).all();
        const bills = billsRes.results || [];
        const itemsRes = await env.DB.prepare(
          bikeId ? "SELECT * FROM maintenance_items WHERE bike_id = ? ORDER BY business_date DESC" : "SELECT * FROM maintenance_items ORDER BY business_date DESC LIMIT 500"
        ).bind(...(bikeId ? [bikeId] : [])).all();
        const byBill = {};
        for (const it of (itemsRes.results || [])) (byBill[it.bill_id] ||= []).push(it);
        const full = bills.map((b) => ({ ...b, items: byBill[b.id] || [] }));
        return jsonRes({ ok: true, bills: full });
      }

      if (path === "/api/maintenance" && method === "POST") {
        const body = await request.json();
        const bikeId = body.bike_id;
        if (!bikeId) return errRes("Please select a bike.");
        const rawItems = Array.isArray(body.items) ? body.items.filter((i) => i && String(i.item_name || "").trim()) : [];
        if (rawItems.length === 0 && !parseNum(body.labour) && !parseNum(body.other_charges)) {
          return errRes("Add at least one part or labour charge.");
        }
        const ts = nowIso();
        const businessDate = body.business_date || todayIst();
        const odoM = body.odo_km !== undefined && body.odo_km !== "" && body.odo_km !== null ? kmToM(body.odo_km) : null;
        const vendorId = body.vendor_name ? await upsertVendor(env, body.vendor_name, "garage", body.vendor_phone || null, body.vendor_place || null) : null;

        let partsTotalPaise = 0;
        const itemRows = [];
        for (const it of rawItems) {
          const qty = parseNum(it.qty) ?? 1;
          const unitRatePaise = rsToPaise(it.unit_rate ?? 0) ?? 0;
          const lineTotalPaise = Math.round(qty * unitRatePaise);
          partsTotalPaise += lineTotalPaise;
          const itemId = await upsertItem(env, it.item_name, it.category || "part", it.brand || null, unitRatePaise || null);
          const warrantyMonths = parseNum(it.warranty_months);
          const warrantyEnd = warrantyMonths ? addDays(businessDate, Math.round(warrantyMonths * 30)) : null;
          itemRows.push({
            id: uid("mit"), itemId, name: String(it.item_name).trim(), brand: it.brand || null,
            part_number: it.part_number || null, qty, unitRatePaise, lineTotalPaise,
            warrantyMonths, warrantyEnd,
          });
        }

        const labourPaise = rsToPaise(body.labour ?? 0) ?? 0;
        const otherPaise = rsToPaise(body.other_charges ?? 0) ?? 0;
        const discountPaise = rsToPaise(body.discount ?? 0) ?? 0;
        const totalPaise = Math.max(0, partsTotalPaise + labourPaise + otherPaise - discountPaise);
        const billId = uid("bill");

        const stmts = [
          env.DB.prepare(`INSERT INTO maintenance_bills (
            id, bike_id, vendor_id, vendor_name, business_date, odo_m, bill_number, bill_photo_key,
            labour_paise, other_charges_paise, discount_paise, parts_total_paise, total_paise,
            is_service, service_schedule_id, payment_mode, note, created_at, updated_at
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`).bind(
            billId, bikeId, vendorId, body.vendor_name ? String(body.vendor_name).trim() : null,
            businessDate, odoM, body.bill_number || null, body.bill_photo_key || null,
            labourPaise, otherPaise, discountPaise, partsTotalPaise, totalPaise,
            body.is_service ? 1 : 0, body.service_schedule_id || null,
            body.payment_mode || "UPI", body.note || null, ts, ts
          ),
        ];

        for (const r of itemRows) {
          stmts.push(
            env.DB.prepare(`INSERT INTO maintenance_items (
              id, bill_id, bike_id, item_id, item_name, brand, part_number, qty, unit_rate_paise,
              line_total_paise, warranty_months, warranty_end_date, business_date, odo_m, created_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`).bind(
              r.id, billId, bikeId, r.itemId, r.name, r.brand, r.part_number, r.qty, r.unitRatePaise,
              r.lineTotalPaise, r.warrantyMonths, r.warrantyEnd, businessDate, odoM, ts
            )
          );
        }

        if (odoM !== null) {
          stmts.push(
            env.DB.prepare(`INSERT INTO readings (
              id, bike_id, odo_m, reading_at, business_date, source, note, created_at, updated_at
            ) VALUES (?, ?, ?, ?, ?, 'service', 'Maintenance entry', ?, ?)`).bind(uid("rdg"), bikeId, odoM, ts, businessDate, ts, ts)
          );
        }

        // If completing a scheduled service
        if (body.service_schedule_id) {
          const svc = await env.DB.prepare("SELECT * FROM service_schedules WHERE id = ?").bind(body.service_schedule_id).first();
          if (svc) {
            stmts.push(
              env.DB.prepare(`UPDATE service_schedules SET status = 'completed', last_completed_date = ?, last_completed_odo_m = ?, last_bill_id = ?, updated_at = ? WHERE id = ?`)
                .bind(businessDate, odoM, billId, ts, svc.id)
            );
            if (svc.interval_days || svc.interval_km) {
              stmts.push(
                env.DB.prepare(`INSERT INTO service_schedules (
                  id, bike_id, title, service_type, due_date, due_odo_m, interval_days, interval_km,
                  warn_days_before, warn_km_before, status, created_at, updated_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'active', ?, ?)`).bind(
                  uid("svc"), svc.bike_id, svc.title, svc.service_type,
                  svc.interval_days ? addDays(businessDate, svc.interval_days) : null,
                  (svc.interval_km && odoM !== null) ? (odoM + svc.interval_km * 1000) : null,
                  svc.interval_days, svc.interval_km, svc.warn_days_before, svc.warn_km_before, ts, ts
                )
              );
            }
          }
        }

        await env.DB.batch(stmts);
        const resp = { ok: true, id: billId, total_paise: totalPaise };
        await saveIdempotency(env, idemKey, resp, 201);
        return jsonRes(resp, 201);
      }

      if (path.startsWith("/api/maintenance/") && method === "DELETE") {
        const id = path.split("/")[3];
        await env.DB.prepare("DELETE FROM maintenance_bills WHERE id = ?").bind(id).run();
        return jsonRes({ ok: true });
      }

      // ---------- Government Documents ----------
      if (path === "/api/documents" && method === "GET") {
        const bikeId = url.searchParams.get("bike_id");
        const today = todayIst();
        const res = await env.DB.prepare(
          bikeId
            ? "SELECT * FROM documents WHERE bike_id = ? ORDER BY is_current DESC, expiry_date ASC, created_at DESC"
            : "SELECT * FROM documents ORDER BY is_current DESC, expiry_date ASC, created_at DESC"
        ).bind(...(bikeId ? [bikeId] : [])).all();
        const docs = (res.results || []).map((d) => ({ ...d, computed: evaluateDocStatus(d, today) }));
        return jsonRes({ ok: true, documents: docs });
      }

      if (path === "/api/documents" && method === "POST") {
        const body = await request.json();
        const bikeId = body.bike_id;
        if (!bikeId) return errRes("Please select a bike.");
        const docType = body.doc_type || "OTHER";
        const title = String(body.title || docType).trim();
        const ts = nowIso();
        const docId = uid("doc");
        const expiryDate = body.expiry_date || null;
        const expiryStatus = body.expiry_status || (expiryDate ? "known" : "check_date");
        const stmts = [];

        if (body.renew_from_id) {
          stmts.push(
            env.DB.prepare("UPDATE documents SET is_current = 0, updated_at = ? WHERE id = ?").bind(ts, body.renew_from_id)
          );
        }
        stmts.push(
          env.DB.prepare(`INSERT INTO documents (
            id, bike_id, doc_type, title, doc_number, vehicle_number_detected, issuer,
            issue_date, valid_from, expiry_date, expiry_status, cost_paise, file_key,
            back_file_key, file_mime, previous_doc_id, is_current, note, created_at, updated_at
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 1, ?, ?, ?)`).bind(
            docId, bikeId, docType, title, body.doc_number || null, body.vehicle_number_detected || null,
            body.issuer || null, body.issue_date || null, body.valid_from || null, expiryDate,
            expiryStatus, rsToPaise(body.cost ?? 0) ?? 0, body.file_key || null,
            body.back_file_key || null, body.file_mime || null, body.renew_from_id || null,
            body.note || null, ts, ts
          )
        );
        await env.DB.batch(stmts);
        return jsonRes({ ok: true, id: docId, document: await env.DB.prepare("SELECT * FROM documents WHERE id = ?").bind(docId).first() }, 201);
      }

      if (path.startsWith("/api/documents/") && method === "PUT") {
        const id = path.split("/")[3];
        const existing = await env.DB.prepare("SELECT * FROM documents WHERE id = ?").bind(id).first();
        if (!existing) return errRes("Document not found.", 404);
        const body = await request.json();
        const expiryDate = body.expiry_date !== undefined ? (body.expiry_date || null) : existing.expiry_date;
        const expiryStatus = body.expiry_status || (expiryDate ? "known" : "check_date");
        await env.DB.prepare(`UPDATE documents SET
          doc_type = ?, title = ?, doc_number = ?, issuer = ?, issue_date = ?, valid_from = ?,
          expiry_date = ?, expiry_status = ?, cost_paise = ?, note = ?, updated_at = ?
          WHERE id = ?`).bind(
          body.doc_type || existing.doc_type,
          body.title || existing.title,
          body.doc_number !== undefined ? body.doc_number : existing.doc_number,
          body.issuer !== undefined ? body.issuer : existing.issuer,
          body.issue_date !== undefined ? body.issue_date : existing.issue_date,
          body.valid_from !== undefined ? body.valid_from : existing.valid_from,
          expiryDate, expiryStatus,
          body.cost !== undefined ? (rsToPaise(body.cost) ?? 0) : existing.cost_paise,
          body.note !== undefined ? body.note : existing.note,
          nowIso(), id
        ).run();
        return jsonRes({ ok: true });
      }

      if (path.startsWith("/api/documents/") && method === "DELETE") {
        const id = path.split("/")[3];
        await env.DB.prepare("DELETE FROM documents WHERE id = ?").bind(id).run();
        return jsonRes({ ok: true });
      }

      // ---------- Service Schedules & Alerts ----------
      if (path === "/api/services" && method === "GET") {
        const bikeId = url.searchParams.get("bike_id");
        const today = todayIst();
        const res = await env.DB.prepare(
          bikeId
            ? "SELECT * FROM service_schedules WHERE bike_id = ? ORDER BY CASE status WHEN 'active' THEN 0 WHEN 'snoozed' THEN 1 ELSE 2 END, due_date ASC"
            : "SELECT * FROM service_schedules ORDER BY CASE status WHEN 'active' THEN 0 WHEN 'snoozed' THEN 1 ELSE 2 END, due_date ASC"
        ).bind(...(bikeId ? [bikeId] : [])).all();
        const latestCache = {};
        const out = [];
        for (const s of (res.results || [])) {
          if (latestCache[s.bike_id] === undefined) {
            const lr = await getLatestReading(env, s.bike_id);
            const b = await env.DB.prepare("SELECT initial_odo_m FROM bikes WHERE id = ?").bind(s.bike_id).first();
            latestCache[s.bike_id] = lr ? lr.odo_m : (b?.initial_odo_m || 0);
          }
          out.push({ ...s, computed: evaluateServiceStatus(s, latestCache[s.bike_id], today) });
        }
        return jsonRes({ ok: true, services: out });
      }

      if (path === "/api/services" && method === "POST") {
        const body = await request.json();
        if (!body.bike_id || !body.title) return errRes("Select a bike and enter service title.");
        const id = uid("svc");
        const ts = nowIso();
        await env.DB.prepare(`INSERT INTO service_schedules (
          id, bike_id, title, service_type, due_date, due_odo_m, interval_days, interval_km,
          warn_days_before, warn_km_before, status, note, created_at, updated_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'active', ?, ?, ?)`).bind(
          id, body.bike_id, String(body.title).trim(), body.service_type || "regular",
          body.due_date || null, body.due_odo_km ? kmToM(body.due_odo_km) : null,
          parseNum(body.interval_days), parseNum(body.interval_km),
          parseNum(body.warn_days_before) ?? 7, parseNum(body.warn_km_before) ?? 100,
          body.note || null, ts, ts
        ).run();
        return jsonRes({ ok: true, id }, 201);
      }

      if (path.match(/^\/api\/services\/[^/]+\/complete$/) && method === "POST") {
        const id = path.split("/")[3];
        const svc = await env.DB.prepare("SELECT * FROM service_schedules WHERE id = ?").bind(id).first();
        if (!svc) return errRes("Service schedule not found.", 404);
        const body = await request.json();
        const doneDate = body.completed_date || todayIst();
        const doneOdoM = body.completed_odo_km !== undefined && body.completed_odo_km !== "" ? kmToM(body.completed_odo_km) : null;
        const ts = nowIso();
        const stmts = [
          env.DB.prepare("UPDATE service_schedules SET status = 'completed', last_completed_date = ?, last_completed_odo_m = ?, updated_at = ? WHERE id = ?")
            .bind(doneDate, doneOdoM, ts, id),
        ];
        if (svc.interval_days || svc.interval_km) {
          stmts.push(
            env.DB.prepare(`INSERT INTO service_schedules (
              id, bike_id, title, service_type, due_date, due_odo_m, interval_days, interval_km,
              warn_days_before, warn_km_before, status, created_at, updated_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'active', ?, ?)`).bind(
              uid("svc"), svc.bike_id, svc.title, svc.service_type,
              svc.interval_days ? addDays(doneDate, svc.interval_days) : null,
              (svc.interval_km && doneOdoM !== null) ? (doneOdoM + svc.interval_km * 1000) : null,
              svc.interval_days, svc.interval_km, svc.warn_days_before, svc.warn_km_before, ts, ts
            )
          );
        }
        await env.DB.batch(stmts);
        return jsonRes({ ok: true });
      }

      if (path.match(/^\/api\/services\/[^/]+\/snooze$/) && method === "POST") {
        const id = path.split("/")[3];
        const body = await request.json();
        const days = parseNum(body.days) ?? 3;
        await env.DB.prepare("UPDATE service_schedules SET status = 'snoozed', snoozed_until = ?, updated_at = ? WHERE id = ?")
          .bind(addDays(todayIst(), days), nowIso(), id).run();
        return jsonRes({ ok: true });
      }

      if (path.startsWith("/api/services/") && method === "DELETE") {
        const id = path.split("/")[3];
        await env.DB.prepare("DELETE FROM service_schedules WHERE id = ?").bind(id).run();
        return jsonRes({ ok: true });
      }

      if (path === "/api/alerts" && method === "GET") {
        const bikeId = url.searchParams.get("bike_id") || null;
        const alerts = await buildAlerts(env, bikeId);
        return jsonRes({ ok: true, alerts, count: alerts.length });
      }

      // ---------- Reports (अहवाल tab + Excel/PDF data) ----------
      if (path === "/api/reports" && method === "GET") {
        const bikeId = url.searchParams.get("bike_id");
        const period = url.searchParams.get("period") || "monthly"; // daily | monthly | range
        const today = todayIst();
        let fromDate, toDate;
        if (period === "daily") {
          fromDate = toDate = url.searchParams.get("date") || today;
        } else if (period === "range") {
          fromDate = url.searchParams.get("from") || today.slice(0, 7) + "-01";
          toDate = url.searchParams.get("to") || today;
        } else {
          const m = url.searchParams.get("month") || today.slice(0, 7);
          const [y, mo] = m.split("-").map(Number);
          fromDate = `${m}-01`;
          const lastDay = new Date(Date.UTC(y, mo, 0)).getUTCDate();
          toDate = `${m}-${String(lastDay).padStart(2, "0")}`;
        }

        const bikeFilter = bikeId ? "AND bike_id = ?" : "";
        const bikeArgs = bikeId ? [bikeId] : [];
        const [ridesR, fuelR, billsR, itemsR, docsR, svcR] = await Promise.all([
          env.DB.prepare(`SELECT * FROM rides WHERE business_date >= ? AND business_date <= ? ${bikeFilter} ORDER BY business_date ASC, start_at ASC`).bind(fromDate, toDate, ...bikeArgs).all(),
          env.DB.prepare(`SELECT * FROM fuel_logs WHERE business_date >= ? AND business_date <= ? ${bikeFilter} ORDER BY business_date ASC, filled_at ASC`).bind(fromDate, toDate, ...bikeArgs).all(),
          env.DB.prepare(`SELECT * FROM maintenance_bills WHERE business_date >= ? AND business_date <= ? ${bikeFilter} ORDER BY business_date ASC`).bind(fromDate, toDate, ...bikeArgs).all(),
          env.DB.prepare(`SELECT * FROM maintenance_items WHERE business_date >= ? AND business_date <= ? ${bikeFilter} ORDER BY business_date ASC`).bind(fromDate, toDate, ...bikeArgs).all(),
          env.DB.prepare(`SELECT * FROM documents WHERE is_current = 1 ${bikeId ? "AND bike_id = ?" : ""} ORDER BY expiry_date ASC`).bind(...bikeArgs).all(),
          env.DB.prepare(`SELECT * FROM service_schedules WHERE status != 'completed' ${bikeId ? "AND bike_id = ?" : ""} ORDER BY due_date ASC`).bind(...bikeArgs).all(),
        ]);

        const rides = (ridesR.results || []).map((r) => ({ ...r, stops: safeJsonParse(r.stops_json, []) }));
        const fuelLogs = fuelR.results || [];
        const bills = billsR.results || [];
        const mItems = itemsR.results || [];

        // Detect unrecorded gaps between consecutive rides per bike
        let gapM = 0;
        let prevEndByBike = {};
        for (const r of rides) {
          if (prevEndByBike[r.bike_id] !== undefined && r.start_odo_m > prevEndByBike[r.bike_id]) {
            gapM += (r.start_odo_m - prevEndByBike[r.bike_id]);
          }
          if (r.end_odo_m !== null) prevEndByBike[r.bike_id] = r.end_odo_m;
        }

        const totalDistanceM = rides.filter((r) => r.status !== "open" && r.distance_m).reduce((s, r) => s + r.distance_m, 0);
        const totalFuelMl = fuelLogs.reduce((s, f) => s + f.qty_ml, 0);
        const totalFuelPaise = fuelLogs.reduce((s, f) => s + f.amount_paise, 0);
        const totalMaintPaise = bills.reduce((s, b) => s + b.total_paise, 0);
        const docSpendPaise = (docsR.results || []).filter((d) => d.issue_date >= fromDate && d.issue_date <= toDate).reduce((s, d) => s + (d.cost_paise || 0), 0);
        const totalSpendPaise = totalFuelPaise + totalMaintPaise + docSpendPaise;
        const costPerKm = totalDistanceM > 0 ? Math.round((totalSpendPaise / (totalDistanceM / 1000))) / 100 : null;

        // Daily summary rows
        const dailyMap = {};
        const touch = (d) => (dailyMap[d] ||= { date: d, rides: 0, distance_m: 0, fuel_ml: 0, fuel_paise: 0, maint_paise: 0, places: [] });
        for (const r of rides) {
          const row = touch(r.business_date);
          row.rides++;
          if (r.status !== "open" && r.distance_m) row.distance_m += r.distance_m;
          if (r.start_place) row.places.push(r.start_place);
          for (const st of r.stops) if (st.name) row.places.push(st.name);
          if (r.end_place) row.places.push(r.end_place);
        }
        for (const f of fuelLogs) {
          const row = touch(f.business_date);
          row.fuel_ml += f.qty_ml;
          row.fuel_paise += f.amount_paise;
        }
        for (const b of bills) {
          const row = touch(b.business_date);
          row.maint_paise += b.total_paise;
        }
        const daily = Object.values(dailyMap).sort((a, b) => a.date.localeCompare(b.date));

        let fuelAnalytics = null;
        if (bikeId) {
          const bike = await env.DB.prepare("SELECT * FROM bikes WHERE id = ?").bind(bikeId).first();
          if (bike) {
            const allFuel = await env.DB.prepare("SELECT * FROM fuel_logs WHERE bike_id = ? ORDER BY odo_m DESC").bind(bikeId).all();
            const lr = await getLatestReading(env, bikeId);
            fuelAnalytics = computeFuelAnalytics(bike, allFuel.results || [], lr ? lr.odo_m : bike.initial_odo_m);
          }
        }

        return jsonRes({
          ok: true,
          period, from: fromDate, to: toDate,
          summary: {
            total_rides: rides.length,
            total_distance_m: totalDistanceM,
            unrecorded_gap_m: gapM,
            total_fuel_ml: totalFuelMl,
            total_fuel_paise: totalFuelPaise,
            total_maint_paise: totalMaintPaise,
            total_doc_paise: docSpendPaise,
            total_spend_paise: totalSpendPaise,
            cost_per_km_rs: costPerKm,
          },
          daily,
          rides,
          fuel_logs: fuelLogs,
          bills,
          maintenance_items: mItems,
          documents: (docsR.results || []).map((d) => ({ ...d, computed: evaluateDocStatus(d, today) })),
          services: svcR.results || [],
          fuel_analytics: fuelAnalytics,
        });
      }

      // ---------- Full Backup JSON Export ----------
      if (path === "/api/backup/export" && method === "GET") {
        const tables = ["bikes", "readings", "rides", "fuel_logs", "vendors", "items", "maintenance_bills", "maintenance_items", "documents", "service_schedules", "audit_logs", "media_files"];
        const dump = { exported_at: nowIso(), version: 1, data: {} };
        for (const t of tables) {
          const r = await env.DB.prepare(`SELECT * FROM ${t}`).all();
          dump.data[t] = r.results || [];
        }
        return new Response(JSON.stringify(dump, null, 2), {
          headers: {
            "Content-Type": "application/json; charset=utf-8",
            "Content-Disposition": `attachment; filename="majhi-bike-backup-${todayIst()}.json"`,
          },
        });
      }

      return errRes(`Unknown endpoint: ${method} ${path}`, 404);
    } catch (err) {
      logEvent("worker_error", { path, method, error: String(err?.message || err) });
      return errRes("Internal server error. Please try again.", 500);
    }
  },
};
