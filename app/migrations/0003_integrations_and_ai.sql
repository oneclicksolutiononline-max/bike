-- My Bike D1 Migration 0003: Encrypted API Integrations Vault & AI Assistant usage tracking
-- Raw API keys are NEVER stored in plaintext. Only AES-256-GCM ciphertext encrypted with
-- Worker secret CREDENTIALS_MASTER_KEY is persisted.

CREATE TABLE IF NOT EXISTS integrations (
  id TEXT PRIMARY KEY,
  encrypted_key_b64 TEXT,
  iv_b64 TEXT,
  masked_key TEXT,
  enabled INTEGER NOT NULL DEFAULT 1,
  model_id TEXT,
  monthly_limit INTEGER NOT NULL DEFAULT 500,
  used_this_month INTEGER NOT NULL DEFAULT 0,
  usage_month TEXT,
  status TEXT NOT NULL DEFAULT 'not_configured',
  last_tested_at TEXT,
  last_error TEXT,
  updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS ai_usage_logs (
  id TEXT PRIMARY KEY,
  month TEXT NOT NULL,
  feature TEXT NOT NULL,
  model_id TEXT,
  status TEXT NOT NULL,
  est_input_tokens INTEGER NOT NULL DEFAULT 0,
  est_output_tokens INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_ai_usage_month ON ai_usage_logs(month, feature);

INSERT OR REPLACE INTO app_config (key, value, updated_at)
VALUES ('schema_version', '3', datetime('now'));
