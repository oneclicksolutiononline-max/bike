-- What people write to My Bike, and where the app stopped working.
CREATE TABLE IF NOT EXISTS reports (
  id TEXT PRIMARY KEY, user_id TEXT, kind TEXT NOT NULL, text TEXT NOT NULL, photos_json TEXT NOT NULL DEFAULT '[]', email TEXT,
  app_version TEXT, device TEXT, created_at TEXT NOT NULL, seen_at TEXT, answer TEXT, answered_at TEXT, closed_at TEXT
);
CREATE INDEX IF NOT EXISTS idx_reports_open ON reports (closed_at, created_at);
CREATE INDEX IF NOT EXISTS idx_reports_user ON reports (user_id);
-- One row for each fault in each version. It says what broke, never whose phone it was.
CREATE TABLE IF NOT EXISTS app_errors (
  id TEXT PRIMARY KEY, version TEXT NOT NULL, kind TEXT NOT NULL, error TEXT NOT NULL, stack TEXT, device TEXT, android TEXT,
  first_at TEXT NOT NULL, last_at TEXT NOT NULL, n INTEGER NOT NULL DEFAULT 1, closed_at TEXT
);
CREATE INDEX IF NOT EXISTS idx_app_errors_open ON app_errors (closed_at, last_at);
