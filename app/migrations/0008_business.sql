-- My Bike D1 migration 0008: the business side. Only adds; nothing that exists is changed
-- or removed, and the server version before this one keeps working with it.

-- ---------- The one Super Admin ----------
-- Tied to the account and to Google's own unchangeable number for it, once and for all.
CREATE TABLE IF NOT EXISTS super_admin (
  one INTEGER PRIMARY KEY CHECK (one = 1),
  user_id TEXT NOT NULL,
  google_sub TEXT NOT NULL,
  bound_at TEXT NOT NULL
);
CREATE TRIGGER IF NOT EXISTS super_admin_stays BEFORE UPDATE ON super_admin BEGIN SELECT RAISE(ABORT, 'The Super Admin cannot be changed'); END;
CREATE TRIGGER IF NOT EXISTS super_admin_kept BEFORE DELETE ON super_admin BEGIN SELECT RAISE(ABORT, 'The Super Admin cannot be removed'); END;

ALTER TABLE users ADD COLUMN suspended_at TEXT;
ALTER TABLE users ADD COLUMN last_seen_day TEXT;

CREATE TABLE IF NOT EXISTS admin_audit (
  id TEXT PRIMARY KEY, at TEXT NOT NULL, admin_id TEXT NOT NULL, action TEXT NOT NULL,
  target TEXT, before_json TEXT, after_json TEXT, reason TEXT
);
CREATE INDEX IF NOT EXISTS idx_admin_audit_at ON admin_audit(at);
CREATE TRIGGER IF NOT EXISTS admin_audit_stays BEFORE UPDATE ON admin_audit BEGIN SELECT RAISE(ABORT, 'Entries stay as they are'); END;
CREATE TRIGGER IF NOT EXISTS admin_audit_kept BEFORE DELETE ON admin_audit BEGIN SELECT RAISE(ABORT, 'Entries stay as they are'); END;

-- Budgets, limits, the free trial and the like, one JSON value each.
CREATE TABLE IF NOT EXISTS business_settings (key TEXT PRIMARY KEY, value TEXT NOT NULL, updated_at TEXT NOT NULL);

-- ---------- What was used ----------
-- Added up by each person's object and handed in now and then. The number in usage_seq makes
-- sure that a hand-in repeated after a lost answer counts once.
CREATE TABLE IF NOT EXISTS usage_total (day TEXT NOT NULL, metric TEXT NOT NULL, units INTEGER NOT NULL, PRIMARY KEY (day, metric)) WITHOUT ROWID;
CREATE TABLE IF NOT EXISTS usage_user (month TEXT NOT NULL, user_id TEXT NOT NULL, metric TEXT NOT NULL, units INTEGER NOT NULL, PRIMARY KEY (month, user_id, metric)) WITHOUT ROWID;
CREATE TABLE IF NOT EXISTS usage_seq (user_id TEXT PRIMARY KEY, seq INTEGER NOT NULL) WITHOUT ROWID;
-- The same measured by the provider itself. It takes the place of our own count.
CREATE TABLE IF NOT EXISTS provider_usage (day TEXT NOT NULL, metric TEXT NOT NULL, units INTEGER NOT NULL, synced_at TEXT NOT NULL, PRIMARY KEY (day, metric)) WITHOUT ROWID;
CREATE TABLE IF NOT EXISTS provider_sync (provider TEXT PRIMARY KEY, last_try_at TEXT, last_ok_at TEXT, complete_until TEXT, error TEXT);

CREATE TABLE IF NOT EXISTS user_storage (
  user_id TEXT PRIMARY KEY, db_bytes INTEGER NOT NULL DEFAULT 0, media_bytes INTEGER NOT NULL DEFAULT 0, files INTEGER NOT NULL DEFAULT 0,
  kinds_json TEXT NOT NULL DEFAULT '{}', updated_at TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS storage_daily (day TEXT PRIMARY KEY, db_bytes INTEGER NOT NULL, media_bytes INTEGER NOT NULL, d1_bytes INTEGER NOT NULL, people INTEGER NOT NULL, updated_at TEXT);
-- Files that belong to nothing, waiting for the admin's decision.
CREATE TABLE IF NOT EXISTS stray_files (key TEXT PRIMARY KEY, user_id TEXT, size_bytes INTEGER NOT NULL, why TEXT NOT NULL, uploaded_at TEXT, found_at TEXT NOT NULL);

-- ---------- Prices and bills ----------
-- Millionths of a dollar for a million units, as steps [up to this many units in the month, free
-- ones included, price]. A new price is a new row with the day it starts; old days keep the old one.
CREATE TABLE IF NOT EXISTS service_prices (
  id TEXT PRIMARY KEY, metric TEXT NOT NULL, region TEXT NOT NULL DEFAULT '', currency TEXT NOT NULL DEFAULT 'USD',
  free_units INTEGER NOT NULL DEFAULT 0, tiers_json TEXT NOT NULL, round_to INTEGER NOT NULL DEFAULT 1,
  source TEXT, effective_from TEXT NOT NULL, checked_on TEXT, made_by TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_service_prices ON service_prices(metric, effective_from);
CREATE TABLE IF NOT EXISTS exchange_rates (currency TEXT NOT NULL, effective_from TEXT NOT NULL, inr_e4 INTEGER NOT NULL, source TEXT, PRIMARY KEY (currency, effective_from));

-- Invoices, credits, refunds and corrections as the provider states them. share_bps is the part
-- (of 10,000) that is for My Bike when a bill covers other projects too.
CREATE TABLE IF NOT EXISTS provider_bills (
  id TEXT PRIMARY KEY, service TEXT NOT NULL, kind TEXT NOT NULL, amount_minor INTEGER NOT NULL, tax_minor INTEGER NOT NULL DEFAULT 0, currency TEXT NOT NULL,
  period_from TEXT NOT NULL, period_to TEXT NOT NULL, share_bps INTEGER NOT NULL DEFAULT 10000, status TEXT NOT NULL, source TEXT NOT NULL,
  reference TEXT, note TEXT, created_at TEXT NOT NULL, updated_at TEXT NOT NULL
);
CREATE UNIQUE INDEX IF NOT EXISTS idx_provider_bills_ref ON provider_bills(service, reference) WHERE reference IS NOT NULL;
-- Charges that come back every month or year whatever is used.
CREATE TABLE IF NOT EXISTS fixed_costs (
  id TEXT PRIMARY KEY, service TEXT NOT NULL, name TEXT NOT NULL, amount_minor INTEGER NOT NULL, currency TEXT NOT NULL, every TEXT NOT NULL,
  share_bps INTEGER NOT NULL DEFAULT 10000, starts_on TEXT NOT NULL, ends_on TEXT, created_at TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS admin_alerts (id TEXT PRIMARY KEY, level TEXT NOT NULL, text TEXT NOT NULL, about_json TEXT NOT NULL DEFAULT '{}', created_at TEXT NOT NULL, seen_at TEXT);

-- ---------- Plans ----------
CREATE TABLE IF NOT EXISTS plans (
  id TEXT PRIMARY KEY CHECK (id IN ('basic', 'plus', 'premium')), name TEXT NOT NULL, description TEXT NOT NULL DEFAULT '',
  benefits_json TEXT NOT NULL DEFAULT '[]', available INTEGER NOT NULL DEFAULT 0, sort INTEGER NOT NULL, updated_at TEXT NOT NULL
);
INSERT OR IGNORE INTO plans (id, name, sort, updated_at) VALUES ('basic', 'Basic', 1, ''), ('plus', 'Plus', 2, ''), ('premium', 'Premium', 3, '');
-- Prices are only ever added, by the admin. None come with the app.
CREATE TABLE IF NOT EXISTS plan_prices (
  id TEXT PRIMARY KEY, plan_id TEXT NOT NULL REFERENCES plans(id), months INTEGER NOT NULL CHECK (months IN (1, 3, 6, 12)),
  amount_paise INTEGER NOT NULL CHECK (amount_paise > 0), kind TEXT NOT NULL DEFAULT 'normal' CHECK (kind IN ('normal', 'offer')),
  version INTEGER NOT NULL, starts_on TEXT NOT NULL, ends_on TEXT, withdrawn_at TEXT, created_at TEXT NOT NULL, created_by TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_plan_prices ON plan_prices(plan_id, months, created_at);

CREATE TABLE IF NOT EXISTS subscriptions (
  id TEXT PRIMARY KEY, user_id TEXT NOT NULL, plan_id TEXT NOT NULL, price_id TEXT, months INTEGER, amount_paise INTEGER,
  provider TEXT NOT NULL, mode TEXT NOT NULL, provider_id TEXT, session_id TEXT, status TEXT NOT NULL, autopay TEXT NOT NULL DEFAULT 'none',
  trial_days INTEGER NOT NULL DEFAULT 0, trial_ends_at TEXT, period_start TEXT, period_end TEXT, next_charge_at TEXT,
  credit_days INTEGER NOT NULL DEFAULT 0, starts_after TEXT, replaces TEXT, consent_at TEXT, consent_text TEXT, reminded_for TEXT, note TEXT, created_at TEXT NOT NULL, updated_at TEXT NOT NULL, checked_at TEXT,
  -- When the bank said yes; days given by the admin; and a number that rises with every change, so that an old answer never replaces a newer one.
  approved_at TEXT, extra_json TEXT NOT NULL DEFAULT '[]', v INTEGER NOT NULL DEFAULT 0
);
CREATE INDEX IF NOT EXISTS idx_subscriptions_user ON subscriptions(user_id, created_at);
CREATE INDEX IF NOT EXISTS idx_subscriptions_status ON subscriptions(status, next_charge_at);
CREATE UNIQUE INDEX IF NOT EXISTS idx_subscriptions_provider ON subscriptions(provider, provider_id) WHERE provider_id IS NOT NULL;
-- One trial for each person, ever.
CREATE TABLE IF NOT EXISTS trials (user_id TEXT PRIMARY KEY, subscription_id TEXT NOT NULL, started_at TEXT NOT NULL, allowed_again_at TEXT);
CREATE TABLE IF NOT EXISTS payments (
  id TEXT PRIMARY KEY, subscription_id TEXT NOT NULL, user_id TEXT NOT NULL, mode TEXT NOT NULL, kind TEXT NOT NULL, amount_paise INTEGER NOT NULL,
  status TEXT NOT NULL, failure TEXT, due_at TEXT, paid_at TEXT, fee_paise INTEGER, fee_tax_paise INTEGER, refunded_paise INTEGER NOT NULL DEFAULT 0,
  receipt_no INTEGER, created_at TEXT NOT NULL, updated_at TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_payments_user ON payments(user_id, created_at);
CREATE INDEX IF NOT EXISTS idx_payments_paid ON payments(paid_at);
CREATE UNIQUE INDEX IF NOT EXISTS idx_payments_receipt ON payments(receipt_no) WHERE receipt_no IS NOT NULL;
CREATE TABLE IF NOT EXISTS refunds (id TEXT PRIMARY KEY, payment_id TEXT NOT NULL, amount_paise INTEGER NOT NULL, status TEXT NOT NULL, note TEXT, created_at TEXT NOT NULL, updated_at TEXT NOT NULL);
-- What the payment company said, as it said it, for good.
CREATE TABLE IF NOT EXISTS payment_events (id TEXT PRIMARY KEY, type TEXT NOT NULL, subject TEXT, event_at TEXT, body_json TEXT NOT NULL, received_at TEXT NOT NULL);
CREATE TRIGGER IF NOT EXISTS payment_events_stay BEFORE UPDATE ON payment_events BEGIN SELECT RAISE(ABORT, 'Events stay as they are'); END;
CREATE TRIGGER IF NOT EXISTS payment_events_kept BEFORE DELETE ON payment_events BEGIN SELECT RAISE(ABORT, 'Events stay as they are'); END;

-- ---------- List prices on 23 December 2026, read from the providers' own pages ----------
INSERT OR IGNORE INTO service_prices (id, metric, region, currency, free_units, tiers_json, round_to, source, effective_from, checked_on, made_by) VALUES
  ('cf.worker.requests:any:2026-01-01', 'cf.worker.requests', '', 'USD', 10000000, '[[null, 300000]]', 1, 'https://developers.cloudflare.com/workers/platform/pricing/', '2026-01-01', '2026-12-23', 'list'),
  ('cf.worker.cpu_ms:any:2026-01-01', 'cf.worker.cpu_ms', '', 'USD', 30000000, '[[null, 20000]]', 1, 'https://developers.cloudflare.com/workers/platform/pricing/', '2026-01-01', '2026-12-23', 'list'),
  ('cf.do.requests:any:2026-01-01', 'cf.do.requests', '', 'USD', 1000000, '[[null, 150000]]', 1000000, 'https://developers.cloudflare.com/workers/platform/pricing/', '2026-01-01', '2026-12-23', 'list'),
  ('cf.do.gbs:any:2026-01-01', 'cf.do.gbs', '', 'USD', 400000, '[[null, 12500000]]', 1000000, 'https://developers.cloudflare.com/workers/platform/pricing/', '2026-01-01', '2026-12-23', 'list'),
  ('cf.sql.read:any:2026-01-01', 'cf.sql.read', '', 'USD', 25000000000, '[[null, 1000]]', 1000000, 'https://developers.cloudflare.com/workers/platform/pricing/', '2026-01-01', '2026-12-23', 'list'),
  ('cf.sql.written:any:2026-01-01', 'cf.sql.written', '', 'USD', 50000000, '[[null, 1000000]]', 1000000, 'https://developers.cloudflare.com/workers/platform/pricing/', '2026-01-01', '2026-12-23', 'list'),
  ('cf.do.storage:any:2026-01-01', 'cf.do.storage', '', 'USD', 150000, '[[null, 6666667]]', 1, 'https://developers.cloudflare.com/workers/platform/pricing/', '2026-01-01', '2026-12-23', 'list'),
  ('cf.d1.read:any:2026-01-01', 'cf.d1.read', '', 'USD', 25000000000, '[[null, 1000]]', 1, 'https://developers.cloudflare.com/workers/platform/pricing/', '2026-01-01', '2026-12-23', 'list'),
  ('cf.d1.written:any:2026-01-01', 'cf.d1.written', '', 'USD', 50000000, '[[null, 1000000]]', 1, 'https://developers.cloudflare.com/workers/platform/pricing/', '2026-01-01', '2026-12-23', 'list'),
  ('cf.d1.storage:any:2026-01-01', 'cf.d1.storage', '', 'USD', 150000, '[[null, 25000000]]', 1, 'https://developers.cloudflare.com/d1/platform/pricing/', '2026-01-01', '2026-12-23', 'list'),
  ('cf.r2.storage:any:2026-01-01', 'cf.r2.storage', '', 'USD', 300000, '[[null, 500000]]', 1, 'https://developers.cloudflare.com/r2/pricing/', '2026-01-01', '2026-12-23', 'list'),
  ('cf.r2.storage:any:2027-03-15', 'cf.r2.storage', '', 'USD', 300000, '[[null, 616667]]', 1, 'https://developers.cloudflare.com/r2/pricing/', '2027-03-15', '2026-12-23', 'list'),
  ('cf.r2.a:any:2026-01-01', 'cf.r2.a', '', 'USD', 1000000, '[[null, 4500000]]', 1, 'https://developers.cloudflare.com/r2/pricing/', '2026-01-01', '2026-12-23', 'list'),
  ('cf.r2.b:any:2026-01-01', 'cf.r2.b', '', 'USD', 10000000, '[[null, 360000]]', 1, 'https://developers.cloudflare.com/r2/pricing/', '2026-01-01', '2026-12-23', 'list'),
  ('cf.email:any:2026-01-01', 'cf.email', '', 'USD', 3000, '[[null, 350000000]]', 1, 'https://developers.cloudflare.com/email-service/platform/pricing/', '2026-01-01', '2026-12-23', 'list'),
  ('google.routes:IN:2026-01-01', 'google.routes', 'IN', 'USD', 7000, '[[5000000, 4500000000], [null, 1140000000]]', 1, 'https://developers.google.com/maps/billing-and-pricing/pricing-india', '2026-01-01', '2026-12-23', 'list'),
  ('google.routes:GLOBAL:2026-01-01', 'google.routes', 'GLOBAL', 'USD', 1000, '[[100000, 15000000000], [500000, 12000000000], [1000000, 9000000000], [5000000, 4500000000], [null, 1140000000]]', 1, 'https://developers.google.com/maps/billing-and-pricing/pricing', '2026-01-01', '2026-12-23', 'list'),
  ('google.places_text:IN:2026-01-01', 'google.places_text', 'IN', 'USD', 35000, '[[5000000, 9600000000], [null, 2400000000]]', 1, 'https://developers.google.com/maps/billing-and-pricing/pricing-india', '2026-01-01', '2026-12-23', 'list'),
  ('google.places_text:GLOBAL:2026-01-01', 'google.places_text', 'GLOBAL', 'USD', 5000, '[[100000, 32000000000], [500000, 25600000000], [1000000, 19200000000], [5000000, 9600000000], [null, 2400000000]]', 1, 'https://developers.google.com/maps/billing-and-pricing/pricing', '2026-01-01', '2026-12-23', 'list'),
  ('google.places_near:IN:2026-01-01', 'google.places_near', 'IN', 'USD', 35000, '[[5000000, 9600000000], [null, 2400000000]]', 1, 'https://developers.google.com/maps/billing-and-pricing/pricing-india', '2026-01-01', '2026-12-23', 'list'),
  ('google.places_near:GLOBAL:2026-01-01', 'google.places_near', 'GLOBAL', 'USD', 5000, '[[100000, 32000000000], [500000, 25600000000], [1000000, 19200000000], [5000000, 9600000000], [null, 2400000000]]', 1, 'https://developers.google.com/maps/billing-and-pricing/pricing', '2026-01-01', '2026-12-23', 'list'),
  ('google.geocode:IN:2026-01-01', 'google.geocode', 'IN', 'USD', 70000, '[[5000000, 1500000000], [null, 380000000]]', 1, 'https://developers.google.com/maps/billing-and-pricing/pricing-india', '2026-01-01', '2026-12-23', 'list'),
  ('google.geocode:GLOBAL:2026-01-01', 'google.geocode', 'GLOBAL', 'USD', 10000, '[[100000, 5000000000], [500000, 4000000000], [1000000, 3000000000], [5000000, 1500000000], [null, 380000000]]', 1, 'https://developers.google.com/maps/billing-and-pricing/pricing', '2026-01-01', '2026-12-23', 'list'),
  ('google.navigation:IN:2026-01-01', 'google.navigation', 'IN', 'USD', 7000, '[[5000000, 8000000000], [null, 2000000000]]', 1, 'https://developers.google.com/maps/billing-and-pricing/pricing-india', '2026-01-01', '2026-12-23', 'list'),
  ('google.navigation:GLOBAL:2026-01-01', 'google.navigation', 'GLOBAL', 'USD', 1000, '[[100000, 25000000000], [500000, 20000000000], [1000000, 15000000000], [5000000, 8000000000], [null, 2000000000]]', 1, 'https://developers.google.com/maps/billing-and-pricing/pricing', '2026-01-01', '2026-12-23', 'list'),
  ('claude.in:claude-opus-5-6:any:2026-01-01', 'claude.in:claude-opus-5-6', '', 'USD', 0, '[[null, 4000000]]', 1, 'https://platform.claude.com/docs/en/about-claude/pricing', '2026-01-01', '2026-12-23', 'list'),
  ('claude.out:claude-opus-5-6:any:2026-01-01', 'claude.out:claude-opus-5-6', '', 'USD', 0, '[[null, 20000000]]', 1, 'https://platform.claude.com/docs/en/about-claude/pricing', '2026-01-01', '2026-12-23', 'list'),
  ('claude.cache_write:claude-opus-5-6:any:2026-01-01', 'claude.cache_write:claude-opus-5-6', '', 'USD', 0, '[[null, 5000000]]', 1, 'https://platform.claude.com/docs/en/about-claude/pricing', '2026-01-01', '2026-12-23', 'list'),
  ('claude.cache_read:claude-opus-5-6:any:2026-01-01', 'claude.cache_read:claude-opus-5-6', '', 'USD', 0, '[[null, 200000]]', 1, 'https://platform.claude.com/docs/en/about-claude/pricing', '2026-01-01', '2026-12-23', 'list'),
  ('claude.in:claude-sonnet-5-6:any:2026-01-01', 'claude.in:claude-sonnet-5-6', '', 'USD', 0, '[[null, 2000000]]', 1, 'https://platform.claude.com/docs/en/about-claude/pricing', '2026-01-01', '2026-12-23', 'list'),
  ('claude.out:claude-sonnet-5-6:any:2026-01-01', 'claude.out:claude-sonnet-5-6', '', 'USD', 0, '[[null, 10000000]]', 1, 'https://platform.claude.com/docs/en/about-claude/pricing', '2026-01-01', '2026-12-23', 'list'),
  ('claude.cache_write:claude-sonnet-5-6:any:2026-01-01', 'claude.cache_write:claude-sonnet-5-6', '', 'USD', 0, '[[null, 2500000]]', 1, 'https://platform.claude.com/docs/en/about-claude/pricing', '2026-01-01', '2026-12-23', 'list'),
  ('claude.cache_read:claude-sonnet-5-6:any:2026-01-01', 'claude.cache_read:claude-sonnet-5-6', '', 'USD', 0, '[[null, 100000]]', 1, 'https://platform.claude.com/docs/en/about-claude/pricing', '2026-01-01', '2026-12-23', 'list'),
  ('claude.in:claude-haiku-5-5:any:2026-01-01', 'claude.in:claude-haiku-5-5', '', 'USD', 0, '[[null, 100000]]', 1, 'https://platform.claude.com/docs/en/about-claude/pricing', '2026-01-01', '2026-12-23', 'list'),
  ('claude.out:claude-haiku-5-5:any:2026-01-01', 'claude.out:claude-haiku-5-5', '', 'USD', 0, '[[null, 500000]]', 1, 'https://platform.claude.com/docs/en/about-claude/pricing', '2026-01-01', '2026-12-23', 'list'),
  ('claude.cache_write:claude-haiku-5-5:any:2026-01-01', 'claude.cache_write:claude-haiku-5-5', '', 'USD', 0, '[[null, 125000]]', 1, 'https://platform.claude.com/docs/en/about-claude/pricing', '2026-01-01', '2026-12-23', 'list'),
  ('claude.cache_read:claude-haiku-5-5:any:2026-01-01', 'claude.cache_read:claude-haiku-5-5', '', 'USD', 0, '[[null, 10000]]', 1, 'https://platform.claude.com/docs/en/about-claude/pricing', '2026-01-01', '2026-12-23', 'list'),
  ('claude.in:claude-haiku-5-5+100k:any:2026-01-01', 'claude.in:claude-haiku-5-5+100k', '', 'USD', 0, '[[null, 500000]]', 1, 'https://platform.claude.com/docs/en/about-claude/pricing', '2026-01-01', '2026-12-23', 'list'),
  ('claude.out:claude-haiku-5-5+100k:any:2026-01-01', 'claude.out:claude-haiku-5-5+100k', '', 'USD', 0, '[[null, 2500000]]', 1, 'https://platform.claude.com/docs/en/about-claude/pricing', '2026-01-01', '2026-12-23', 'list'),
  ('claude.cache_write:claude-haiku-5-5+100k:any:2026-01-01', 'claude.cache_write:claude-haiku-5-5+100k', '', 'USD', 0, '[[null, 625000]]', 1, 'https://platform.claude.com/docs/en/about-claude/pricing', '2026-01-01', '2026-12-23', 'list'),
  ('claude.cache_read:claude-haiku-5-5+100k:any:2026-01-01', 'claude.cache_read:claude-haiku-5-5+100k', '', 'USD', 0, '[[null, 50000]]', 1, 'https://platform.claude.com/docs/en/about-claude/pricing', '2026-01-01', '2026-12-23', 'list'),
  ('claude.in:claude-opus-5-5:any:2026-01-01', 'claude.in:claude-opus-5-5', '', 'USD', 0, '[[null, 4000000]]', 1, 'https://platform.claude.com/docs/en/about-claude/pricing', '2026-01-01', '2026-12-23', 'list'),
  ('claude.out:claude-opus-5-5:any:2026-01-01', 'claude.out:claude-opus-5-5', '', 'USD', 0, '[[null, 20000000]]', 1, 'https://platform.claude.com/docs/en/about-claude/pricing', '2026-01-01', '2026-12-23', 'list'),
  ('claude.cache_write:claude-opus-5-5:any:2026-01-01', 'claude.cache_write:claude-opus-5-5', '', 'USD', 0, '[[null, 5000000]]', 1, 'https://platform.claude.com/docs/en/about-claude/pricing', '2026-01-01', '2026-12-23', 'list'),
  ('claude.cache_read:claude-opus-5-5:any:2026-01-01', 'claude.cache_read:claude-opus-5-5', '', 'USD', 0, '[[null, 200000]]', 1, 'https://platform.claude.com/docs/en/about-claude/pricing', '2026-01-01', '2026-12-23', 'list'),
  ('claude.in:claude-sonnet-5-5:any:2026-01-01', 'claude.in:claude-sonnet-5-5', '', 'USD', 0, '[[null, 2000000]]', 1, 'https://platform.claude.com/docs/en/about-claude/pricing', '2026-01-01', '2026-12-23', 'list'),
  ('claude.out:claude-sonnet-5-5:any:2026-01-01', 'claude.out:claude-sonnet-5-5', '', 'USD', 0, '[[null, 10000000]]', 1, 'https://platform.claude.com/docs/en/about-claude/pricing', '2026-01-01', '2026-12-23', 'list'),
  ('claude.cache_write:claude-sonnet-5-5:any:2026-01-01', 'claude.cache_write:claude-sonnet-5-5', '', 'USD', 0, '[[null, 2500000]]', 1, 'https://platform.claude.com/docs/en/about-claude/pricing', '2026-01-01', '2026-12-23', 'list'),
  ('claude.cache_read:claude-sonnet-5-5:any:2026-01-01', 'claude.cache_read:claude-sonnet-5-5', '', 'USD', 0, '[[null, 100000]]', 1, 'https://platform.claude.com/docs/en/about-claude/pricing', '2026-01-01', '2026-12-23', 'list'),
  ('claude.in:claude-opus-5:any:2026-01-01', 'claude.in:claude-opus-5', '', 'USD', 0, '[[null, 5000000]]', 1, 'https://platform.claude.com/docs/en/about-claude/pricing', '2026-01-01', '2026-12-23', 'list'),
  ('claude.out:claude-opus-5:any:2026-01-01', 'claude.out:claude-opus-5', '', 'USD', 0, '[[null, 25000000]]', 1, 'https://platform.claude.com/docs/en/about-claude/pricing', '2026-01-01', '2026-12-23', 'list'),
  ('claude.cache_write:claude-opus-5:any:2026-01-01', 'claude.cache_write:claude-opus-5', '', 'USD', 0, '[[null, 6250000]]', 1, 'https://platform.claude.com/docs/en/about-claude/pricing', '2026-01-01', '2026-12-23', 'list'),
  ('claude.cache_read:claude-opus-5:any:2026-01-01', 'claude.cache_read:claude-opus-5', '', 'USD', 0, '[[null, 500000]]', 1, 'https://platform.claude.com/docs/en/about-claude/pricing', '2026-01-01', '2026-12-23', 'list'),
  ('claude.in:claude-opus-4-8:any:2026-01-01', 'claude.in:claude-opus-4-8', '', 'USD', 0, '[[null, 5000000]]', 1, 'https://platform.claude.com/docs/en/about-claude/pricing', '2026-01-01', '2026-12-23', 'list'),
  ('claude.out:claude-opus-4-8:any:2026-01-01', 'claude.out:claude-opus-4-8', '', 'USD', 0, '[[null, 25000000]]', 1, 'https://platform.claude.com/docs/en/about-claude/pricing', '2026-01-01', '2026-12-23', 'list'),
  ('claude.cache_write:claude-opus-4-8:any:2026-01-01', 'claude.cache_write:claude-opus-4-8', '', 'USD', 0, '[[null, 6250000]]', 1, 'https://platform.claude.com/docs/en/about-claude/pricing', '2026-01-01', '2026-12-23', 'list'),
  ('claude.cache_read:claude-opus-4-8:any:2026-01-01', 'claude.cache_read:claude-opus-4-8', '', 'USD', 0, '[[null, 500000]]', 1, 'https://platform.claude.com/docs/en/about-claude/pricing', '2026-01-01', '2026-12-23', 'list'),
  ('claude.in:claude-sonnet-5:any:2026-01-01', 'claude.in:claude-sonnet-5', '', 'USD', 0, '[[null, 2000000]]', 1, 'https://platform.claude.com/docs/en/about-claude/pricing', '2026-01-01', '2026-12-23', 'list'),
  ('claude.out:claude-sonnet-5:any:2026-01-01', 'claude.out:claude-sonnet-5', '', 'USD', 0, '[[null, 10000000]]', 1, 'https://platform.claude.com/docs/en/about-claude/pricing', '2026-01-01', '2026-12-23', 'list'),
  ('claude.cache_write:claude-sonnet-5:any:2026-01-01', 'claude.cache_write:claude-sonnet-5', '', 'USD', 0, '[[null, 2500000]]', 1, 'https://platform.claude.com/docs/en/about-claude/pricing', '2026-01-01', '2026-12-23', 'list'),
  ('claude.cache_read:claude-sonnet-5:any:2026-01-01', 'claude.cache_read:claude-sonnet-5', '', 'USD', 0, '[[null, 200000]]', 1, 'https://platform.claude.com/docs/en/about-claude/pricing', '2026-01-01', '2026-12-23', 'list');

INSERT OR REPLACE INTO app_config (key, value, updated_at) VALUES ('schema_version', '8', datetime('now'));
