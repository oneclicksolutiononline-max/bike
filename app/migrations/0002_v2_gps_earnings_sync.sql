-- My Bike D1 Migration 0002: v2 GPS rides, nullable odometer, paid ride jobs, expenses, saved places, trace backups, conflicts
-- Backward-compatible: preserves ALL existing IDs, foreign keys, indexes, one-open-ride constraint, links, and timestamps.
-- Never inserts dummy odometer readings. Safe to run on populated v1 bike-db after private D1 backup.

PRAGMA foreign_keys = OFF;

-- 1. Extend bikes with distance mode, meter status, default fuel price, and owner scoping.
ALTER TABLE bikes ADD COLUMN distance_mode TEXT NOT NULL DEFAULT 'both';
ALTER TABLE bikes ADD COLUMN meter_working INTEGER NOT NULL DEFAULT 1;
ALTER TABLE bikes ADD COLUMN default_fuel_price_paise INTEGER;
ALTER TABLE bikes ADD COLUMN virtual_odo_base_m INTEGER;
ALTER TABLE bikes ADD COLUMN owner_id TEXT NOT NULL DEFAULT 'owner';

-- 2. Recreate rides table so start_reading_id and start_odo_m are nullable for GPS-only rides.
-- All existing v1 rows are copied verbatim with distance_source = 'odo' and odo_distance_m = distance_m.
CREATE TABLE rides_v2 (
  id TEXT PRIMARY KEY,
  bike_id TEXT NOT NULL,
  owner_id TEXT NOT NULL DEFAULT 'owner',
  client_ride_id TEXT,
  business_date TEXT NOT NULL,
  ride_purpose TEXT NOT NULL DEFAULT 'personal',
  distance_mode TEXT NOT NULL DEFAULT 'odo_only',
  start_reading_id TEXT,
  start_odo_m INTEGER,
  start_at TEXT NOT NULL,
  start_place TEXT,
  end_reading_id TEXT,
  end_odo_m INTEGER,
  end_at TEXT,
  end_time_known INTEGER NOT NULL DEFAULT 0,
  end_place TEXT,
  distance_m INTEGER,
  gps_distance_m INTEGER,
  odo_distance_m INTEGER,
  distance_source TEXT NOT NULL DEFAULT 'odo',
  track_quality TEXT,
  planned_distance_m INTEGER,
  planned_duration_sec INTEGER,
  planned_polyline TEXT,
  start_lat REAL,
  start_lng REAL,
  end_lat REAL,
  end_lng REAL,
  elapsed_sec INTEGER,
  moving_sec INTEGER,
  idle_sec INTEGER,
  paused_sec INTEGER,
  gap_count INTEGER NOT NULL DEFAULT 0,
  track_state TEXT,
  mileage_used_kmpl REAL,
  fuel_price_used_paise INTEGER,
  mileage_basis TEXT,
  est_fuel_ml INTEGER,
  est_fuel_cost_paise INTEGER,
  gross_receipts_paise INTEGER NOT NULL DEFAULT 0,
  deductions_paise INTEGER NOT NULL DEFAULT 0,
  direct_expenses_paise INTEGER NOT NULL DEFAULT 0,
  net_earnings_paise INTEGER,
  status TEXT NOT NULL DEFAULT 'open',
  close_method TEXT,
  stops_json TEXT NOT NULL DEFAULT '[]',
  note TEXT,
  is_corrected INTEGER NOT NULL DEFAULT 0,
  correction_note TEXT,
  version INTEGER NOT NULL DEFAULT 1,
  trace_deleted_at TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  FOREIGN KEY (bike_id) REFERENCES bikes(id) ON DELETE CASCADE
);

INSERT INTO rides_v2 (
  id, bike_id, business_date, start_reading_id, start_odo_m, start_at, start_place,
  end_reading_id, end_odo_m, end_at, end_time_known, end_place,
  distance_m, odo_distance_m, distance_source, distance_mode,
  status, close_method, stops_json, note, is_corrected, correction_note,
  created_at, updated_at
)
SELECT
  id, bike_id, business_date, start_reading_id, start_odo_m, start_at, start_place,
  end_reading_id, end_odo_m, end_at, end_time_known, end_place,
  distance_m, distance_m, 'odo', 'odo_only',
  status, close_method, stops_json, note, is_corrected, correction_note,
  created_at, updated_at
FROM rides;

DROP TABLE rides;
ALTER TABLE rides_v2 RENAME TO rides;

CREATE UNIQUE INDEX IF NOT EXISTS idx_rides_one_open ON rides(bike_id) WHERE status = 'open';
CREATE UNIQUE INDEX IF NOT EXISTS idx_rides_client_id ON rides(client_ride_id) WHERE client_ride_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_rides_bike_date ON rides(bike_id, business_date, start_at);
CREATE INDEX IF NOT EXISTS idx_rides_purpose ON rides(bike_id, ride_purpose, business_date);

-- 3. Recreate fuel_logs so odo_m is nullable for GPS-only refuels while preserving every v1 record.
CREATE TABLE fuel_logs_v2 (
  id TEXT PRIMARY KEY,
  bike_id TEXT NOT NULL,
  owner_id TEXT NOT NULL DEFAULT 'owner',
  ride_id TEXT,
  reading_id TEXT,
  odo_m INTEGER,
  gps_total_m INTEGER,
  distance_basis TEXT NOT NULL DEFAULT 'odo',
  est_cycle_coverage TEXT,
  business_date TEXT NOT NULL,
  filled_at TEXT NOT NULL,
  pump_name TEXT,
  place TEXT,
  qty_ml INTEGER NOT NULL,
  rate_paise INTEGER NOT NULL,
  computed_amount_paise INTEGER NOT NULL,
  amount_paise INTEGER NOT NULL,
  amount_diff_reason TEXT,
  is_full_tank INTEGER NOT NULL DEFAULT 0,
  payment_mode TEXT DEFAULT 'UPI',
  meter_photo_key TEXT,
  pump_photo_key TEXT,
  receipt_photo_key TEXT,
  note TEXT,
  client_id TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  FOREIGN KEY (bike_id) REFERENCES bikes(id) ON DELETE CASCADE
);

INSERT INTO fuel_logs_v2 (
  id, bike_id, ride_id, reading_id, odo_m, distance_basis,
  business_date, filled_at, pump_name, place, qty_ml, rate_paise,
  computed_amount_paise, amount_paise, amount_diff_reason, is_full_tank,
  payment_mode, meter_photo_key, pump_photo_key, receipt_photo_key,
  note, created_at, updated_at
)
SELECT
  id, bike_id, ride_id, reading_id, odo_m, 'odo',
  business_date, filled_at, pump_name, place, qty_ml, rate_paise,
  computed_amount_paise, amount_paise, amount_diff_reason, is_full_tank,
  payment_mode, meter_photo_key, pump_photo_key, receipt_photo_key,
  note, created_at, updated_at
FROM fuel_logs;

DROP TABLE fuel_logs;
ALTER TABLE fuel_logs_v2 RENAME TO fuel_logs;

CREATE INDEX IF NOT EXISTS idx_fuel_bike_date ON fuel_logs(bike_id, business_date, odo_m);
CREATE UNIQUE INDEX IF NOT EXISTS idx_fuel_client_id ON fuel_logs(client_id) WHERE client_id IS NOT NULL;

-- 4. Paid ride jobs (Rapido / other work legs within a continuous ride).
CREATE TABLE IF NOT EXISTS ride_jobs (
  id TEXT PRIMARY KEY,
  ride_id TEXT NOT NULL,
  bike_id TEXT NOT NULL,
  owner_id TEXT NOT NULL DEFAULT 'owner',
  client_id TEXT,
  platform TEXT NOT NULL DEFAULT 'rapido',
  business_date TEXT NOT NULL,
  gross_fare_paise INTEGER NOT NULL DEFAULT 0,
  is_net_payout INTEGER NOT NULL DEFAULT 0,
  tips_paise INTEGER NOT NULL DEFAULT 0,
  incentive_paise INTEGER NOT NULL DEFAULT 0,
  deductions_paise INTEGER NOT NULL DEFAULT 0,
  tolls_paise INTEGER NOT NULL DEFAULT 0,
  parking_paise INTEGER NOT NULL DEFAULT 0,
  other_cost_paise INTEGER NOT NULL DEFAULT 0,
  cash_received_paise INTEGER NOT NULL DEFAULT 0,
  pickup_m INTEGER NOT NULL DEFAULT 0,
  paid_m INTEGER NOT NULL DEFAULT 0,
  empty_return_m INTEGER NOT NULL DEFAULT 0,
  wait_sec INTEGER NOT NULL DEFAULT 0,
  duration_sec INTEGER NOT NULL DEFAULT 0,
  mileage_used_kmpl REAL,
  fuel_price_used_paise INTEGER,
  est_fuel_ml INTEGER,
  est_fuel_cost_paise INTEGER,
  net_receipts_paise INTEGER NOT NULL DEFAULT 0,
  net_earnings_paise INTEGER,
  payment_mode TEXT DEFAULT 'UPI',
  screenshot_key TEXT,
  started_at TEXT,
  ended_at TEXT,
  note TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  FOREIGN KEY (ride_id) REFERENCES rides(id) ON DELETE CASCADE,
  FOREIGN KEY (bike_id) REFERENCES bikes(id) ON DELETE CASCADE
);

CREATE INDEX IF NOT EXISTS idx_ride_jobs_ride ON ride_jobs(ride_id);
CREATE INDEX IF NOT EXISTS idx_ride_jobs_bike_date ON ride_jobs(bike_id, business_date);
CREATE UNIQUE INDEX IF NOT EXISTS idx_ride_jobs_client_id ON ride_jobs(client_id) WHERE client_id IS NOT NULL;

-- 5. Direct ride expenses (tolls, parking, snacks, puncture, etc.).
CREATE TABLE IF NOT EXISTS ride_expenses (
  id TEXT PRIMARY KEY,
  ride_id TEXT,
  bike_id TEXT NOT NULL,
  owner_id TEXT NOT NULL DEFAULT 'owner',
  client_id TEXT,
  category TEXT NOT NULL DEFAULT 'other',
  amount_paise INTEGER NOT NULL,
  business_date TEXT NOT NULL,
  payment_mode TEXT DEFAULT 'UPI',
  receipt_photo_key TEXT,
  note TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  FOREIGN KEY (bike_id) REFERENCES bikes(id) ON DELETE CASCADE
);

CREATE INDEX IF NOT EXISTS idx_ride_exp_ride ON ride_expenses(ride_id);
CREATE INDEX IF NOT EXISTS idx_ride_exp_bike_date ON ride_expenses(bike_id, business_date);
CREATE UNIQUE INDEX IF NOT EXISTS idx_ride_exp_client_id ON ride_expenses(client_id) WHERE client_id IS NOT NULL;

-- 6. User-saved places for route planning (no hard-coded real addresses).
CREATE TABLE IF NOT EXISTS saved_places (
  id TEXT PRIMARY KEY,
  owner_id TEXT NOT NULL DEFAULT 'owner',
  label TEXT NOT NULL,
  lat REAL NOT NULL,
  lng REAL NOT NULL,
  place_id TEXT,
  kind TEXT NOT NULL DEFAULT 'saved',
  use_count INTEGER NOT NULL DEFAULT 1,
  last_used_at TEXT NOT NULL,
  created_at TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_saved_places_owner ON saved_places(owner_id, use_count DESC);

-- 7. Opt-in private encrypted route trace chunks stored in R2 (separate from financial records).
CREATE TABLE IF NOT EXISTS route_traces (
  id TEXT PRIMARY KEY,
  ride_id TEXT NOT NULL,
  bike_id TEXT NOT NULL,
  owner_id TEXT NOT NULL DEFAULT 'owner',
  chunk_index INTEGER NOT NULL DEFAULT 0,
  object_key TEXT NOT NULL,
  point_count INTEGER NOT NULL DEFAULT 0,
  byte_size INTEGER NOT NULL DEFAULT 0,
  encryption_algo TEXT NOT NULL DEFAULT 'AES-256-GCM',
  checksum_sha256 TEXT,
  created_at TEXT NOT NULL,
  FOREIGN KEY (ride_id) REFERENCES rides(id) ON DELETE CASCADE
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_route_traces_chunk ON route_traces(ride_id, chunk_index);

-- 8. Conflict log for multi-device edits.
CREATE TABLE IF NOT EXISTS sync_conflicts (
  id TEXT PRIMARY KEY,
  owner_id TEXT NOT NULL DEFAULT 'owner',
  entity_type TEXT NOT NULL,
  entity_id TEXT NOT NULL,
  server_version INTEGER,
  client_version INTEGER,
  server_json TEXT,
  client_json TEXT,
  resolved INTEGER NOT NULL DEFAULT 0,
  resolution TEXT,
  created_at TEXT NOT NULL,
  resolved_at TEXT
);

CREATE INDEX IF NOT EXISTS idx_conflicts_open ON sync_conflicts(owner_id, resolved);

-- 9. Lightweight API rate limiting buckets (route planner, OCR, etc.).
CREATE TABLE IF NOT EXISTS rate_limits (
  bucket_key TEXT PRIMARY KEY,
  window_start TEXT NOT NULL,
  count INTEGER NOT NULL DEFAULT 0
);

-- 10. Record schema version.
INSERT OR REPLACE INTO app_config (key, value, updated_at)
VALUES ('schema_version', '2', datetime('now'));

PRAGMA foreign_keys = ON;
