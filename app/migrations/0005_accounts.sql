-- My Bike D1 Migration 0005: accounts.
-- D1 now holds only accounts, sign-in codes and rate limits. Each person's
-- bikes, trips and money live in a database of their own (the UserData
-- Durable Object), so one account can never read another's rows.

CREATE TABLE IF NOT EXISTS users (
  id TEXT PRIMARY KEY,
  email TEXT NOT NULL UNIQUE,
  google_sub TEXT UNIQUE,
  first_name TEXT,
  surname TEXT,
  birth_date TEXT,
  country TEXT,
  phone TEXT,
  photo_key TEXT,
  extra_json TEXT NOT NULL DEFAULT '{}',
  -- 1 for the account that owns the data recorded before accounts existed.
  legacy INTEGER NOT NULL DEFAULT 0,
  email_proven INTEGER NOT NULL DEFAULT 0,
  session_version INTEGER NOT NULL DEFAULT 1,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  last_login_at TEXT
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_users_one_legacy ON users(legacy) WHERE legacy = 1;

CREATE TABLE IF NOT EXISTS login_codes (
  email TEXT NOT NULL,
  purpose TEXT NOT NULL,
  code_hash TEXT NOT NULL,
  tries INTEGER NOT NULL DEFAULT 0,
  expires_at INTEGER NOT NULL,
  PRIMARY KEY (email, purpose)
);

INSERT OR REPLACE INTO app_config (key, value, updated_at)
VALUES ('schema_version', '5', datetime('now'));
