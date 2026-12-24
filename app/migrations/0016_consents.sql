-- That someone agreed, after their account is gone: for one year, under a number that names nobody.
CREATE TABLE IF NOT EXISTS consent_proofs (
  id TEXT PRIMARY KEY, mark TEXT NOT NULL, rows_json TEXT NOT NULL, closed_at TEXT NOT NULL, erase_at TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_consent_proofs_due ON consent_proofs (erase_at);
