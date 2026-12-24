-- As in everyone's own database: where a bike was said to stand, and what its petrol may cost in a month.
ALTER TABLE bikes ADD COLUMN parked_json TEXT;
ALTER TABLE bikes ADD COLUMN fuel_budget_paise INTEGER;

-- Journeys of the day, with the bike or without.
CREATE TABLE IF NOT EXISTS journeys (
  id TEXT PRIMARY KEY,
  owner_id TEXT NOT NULL DEFAULT 'owner',
  client_id TEXT,
  bike_id TEXT,
  ride_id TEXT,
  business_date TEXT NOT NULL,
  start_at TEXT NOT NULL,
  end_at TEXT NOT NULL,
  start_place TEXT,
  end_place TEXT,
  start_lat REAL,
  start_lng REAL,
  end_lat REAL,
  end_lng REAL,
  distance_m INTEGER NOT NULL,
  moving_sec INTEGER,
  track_polyline TEXT,
  mode TEXT NOT NULL DEFAULT 'ask',
  fare_paise INTEGER,
  note TEXT,
  thinned_at TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_journeys_date ON journeys(business_date, start_at);
CREATE UNIQUE INDEX IF NOT EXISTS idx_journeys_client_id ON journeys(client_id) WHERE client_id IS NOT NULL;
