-- Mobile numbers, proven by a message from the person's own SIM.
CREATE TABLE IF NOT EXISTS number_checks (
  code TEXT PRIMARY KEY, user_id TEXT NOT NULL, created_at TEXT NOT NULL, expires_at TEXT NOT NULL, result TEXT, heard_at TEXT
);
CREATE INDEX IF NOT EXISTS idx_number_checks_user ON number_checks (user_id, created_at);
-- One number belongs to one account, and an account has one number.
CREATE TABLE IF NOT EXISTS proven_numbers (number TEXT PRIMARY KEY, user_id TEXT NOT NULL UNIQUE, proven_at TEXT NOT NULL);
