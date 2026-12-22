-- My Bike D1 Migration 0004: income entries and the recorded route of each trip.

-- Money earned with the bike that is not tied to a recorded paid job.
CREATE TABLE IF NOT EXISTS income_entries (
  id TEXT PRIMARY KEY,
  bike_id TEXT NOT NULL,
  owner_id TEXT NOT NULL DEFAULT 'owner',
  client_id TEXT,
  ride_id TEXT,
  source TEXT NOT NULL,
  amount_paise INTEGER NOT NULL,
  business_date TEXT NOT NULL,
  received_at TEXT NOT NULL,
  payment_mode TEXT DEFAULT 'UPI',
  photo_key TEXT,
  note TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  FOREIGN KEY (bike_id) REFERENCES bikes(id) ON DELETE CASCADE
);

CREATE INDEX IF NOT EXISTS idx_income_bike_date ON income_entries(bike_id, business_date);
CREATE UNIQUE INDEX IF NOT EXISTS idx_income_client_id ON income_entries(client_id) WHERE client_id IS NOT NULL;

-- Simplified path of the trip (encoded polyline, one per recorded segment,
-- separated by spaces) so the map survives a reinstall or a new phone.
ALTER TABLE rides ADD COLUMN track_polyline TEXT;

INSERT OR REPLACE INTO app_config (key, value, updated_at)
VALUES ('schema_version', '4', datetime('now'));
