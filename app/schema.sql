-- माझी बाईक (My Bike) - Cloudflare D1 Schema v2 (bike-db)
-- Fresh install schema matching migrations 0001 + 0002.
-- Distances stored in metres (INTEGER), fuel in millilitres (INTEGER), money in paise (INTEGER).

CREATE TABLE IF NOT EXISTS app_config (
  key TEXT PRIMARY KEY,
  value TEXT,
  updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS bikes (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  brand TEXT,
  model TEXT,
  reg_number TEXT,
  bike_type TEXT DEFAULT 'motorcycle',
  tank_capacity_ml INTEGER,
  initial_odo_m INTEGER NOT NULL DEFAULT 0,
  initial_fuel_ml INTEGER,
  expected_mileage_kmpl REAL,
  purchase_date TEXT,
  showroom TEXT,
  purchase_price_paise INTEGER,
  warranty_end_date TEXT,
  photo_key TEXT,
  distance_mode TEXT NOT NULL DEFAULT 'both',
  meter_working INTEGER NOT NULL DEFAULT 1,
  default_fuel_price_paise INTEGER,
  virtual_odo_base_m INTEGER,
  owner_id TEXT NOT NULL DEFAULT 'owner',
  parked_json TEXT,
  fuel_budget_paise INTEGER,
  is_active INTEGER NOT NULL DEFAULT 1,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS readings (
  id TEXT PRIMARY KEY,
  bike_id TEXT NOT NULL,
  odo_m INTEGER NOT NULL,
  reading_at TEXT NOT NULL,
  business_date TEXT NOT NULL,
  source TEXT NOT NULL DEFAULT 'manual',
  ocr_raw_value TEXT,
  photo_key TEXT,
  note TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  FOREIGN KEY (bike_id) REFERENCES bikes(id) ON DELETE CASCADE
);

CREATE INDEX IF NOT EXISTS idx_readings_bike_date ON readings(bike_id, business_date, reading_at);

CREATE TABLE IF NOT EXISTS rides (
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
  track_polyline TEXT,
  stats_json TEXT,
  rider_name TEXT,
  gap_m INTEGER,
  person_id TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  FOREIGN KEY (bike_id) REFERENCES bikes(id) ON DELETE CASCADE
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_rides_one_open ON rides(bike_id) WHERE status = 'open';
CREATE UNIQUE INDEX IF NOT EXISTS idx_rides_client_id ON rides(client_ride_id) WHERE client_ride_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_rides_bike_date ON rides(bike_id, business_date, start_at);
CREATE INDEX IF NOT EXISTS idx_rides_purpose ON rides(bike_id, ride_purpose, business_date);

CREATE TABLE IF NOT EXISTS fuel_logs (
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
  paid_by TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  FOREIGN KEY (bike_id) REFERENCES bikes(id) ON DELETE CASCADE
);

CREATE INDEX IF NOT EXISTS idx_fuel_bike_date ON fuel_logs(bike_id, business_date, odo_m);
CREATE UNIQUE INDEX IF NOT EXISTS idx_fuel_client_id ON fuel_logs(client_id) WHERE client_id IS NOT NULL;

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

CREATE TABLE IF NOT EXISTS rate_limits (
  bucket_key TEXT PRIMARY KEY,
  window_start TEXT NOT NULL,
  count INTEGER NOT NULL DEFAULT 0
);

CREATE TABLE IF NOT EXISTS vendors (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  normalized_name TEXT NOT NULL UNIQUE,
  vendor_type TEXT NOT NULL DEFAULT 'garage',
  phone TEXT,
  place TEXT,
  use_count INTEGER NOT NULL DEFAULT 1,
  last_used_at TEXT NOT NULL,
  created_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS items (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  normalized_name TEXT NOT NULL UNIQUE,
  category TEXT DEFAULT 'part',
  default_brand TEXT,
  last_rate_paise INTEGER,
  use_count INTEGER NOT NULL DEFAULT 1,
  last_used_at TEXT NOT NULL,
  created_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS maintenance_bills (
  id TEXT PRIMARY KEY,
  bike_id TEXT NOT NULL,
  vendor_id TEXT,
  vendor_name TEXT,
  business_date TEXT NOT NULL,
  odo_m INTEGER,
  bill_number TEXT,
  bill_photo_key TEXT,
  labour_paise INTEGER NOT NULL DEFAULT 0,
  other_charges_paise INTEGER NOT NULL DEFAULT 0,
  discount_paise INTEGER NOT NULL DEFAULT 0,
  parts_total_paise INTEGER NOT NULL DEFAULT 0,
  total_paise INTEGER NOT NULL DEFAULT 0,
  is_service INTEGER NOT NULL DEFAULT 0,
  service_schedule_id TEXT,
  payment_mode TEXT DEFAULT 'UPI',
  note TEXT,
  client_id TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  FOREIGN KEY (bike_id) REFERENCES bikes(id) ON DELETE CASCADE
);

CREATE INDEX IF NOT EXISTS idx_bills_bike_date ON maintenance_bills(bike_id, business_date);
CREATE UNIQUE INDEX IF NOT EXISTS idx_bills_client_id ON maintenance_bills(client_id) WHERE client_id IS NOT NULL;

CREATE TABLE IF NOT EXISTS maintenance_items (
  id TEXT PRIMARY KEY,
  bill_id TEXT NOT NULL,
  bike_id TEXT NOT NULL,
  item_id TEXT,
  item_name TEXT NOT NULL,
  brand TEXT,
  part_number TEXT,
  qty REAL NOT NULL DEFAULT 1,
  unit_rate_paise INTEGER NOT NULL DEFAULT 0,
  line_total_paise INTEGER NOT NULL DEFAULT 0,
  warranty_months INTEGER,
  warranty_end_date TEXT,
  business_date TEXT NOT NULL,
  odo_m INTEGER,
  created_at TEXT NOT NULL,
  FOREIGN KEY (bill_id) REFERENCES maintenance_bills(id) ON DELETE CASCADE
);

CREATE INDEX IF NOT EXISTS idx_m_items_bike ON maintenance_items(bike_id, business_date);

CREATE TABLE IF NOT EXISTS documents (
  id TEXT PRIMARY KEY,
  bike_id TEXT NOT NULL,
  doc_type TEXT NOT NULL,
  title TEXT NOT NULL,
  doc_number TEXT,
  vehicle_number_detected TEXT,
  issuer TEXT,
  issue_date TEXT,
  valid_from TEXT,
  expiry_date TEXT,
  expiry_status TEXT NOT NULL DEFAULT 'known',
  cost_paise INTEGER DEFAULT 0,
  file_key TEXT,
  back_file_key TEXT,
  file_mime TEXT,
  previous_doc_id TEXT,
  is_current INTEGER NOT NULL DEFAULT 1,
  note TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  FOREIGN KEY (bike_id) REFERENCES bikes(id) ON DELETE CASCADE
);

CREATE INDEX IF NOT EXISTS idx_docs_bike ON documents(bike_id, doc_type, is_current);

CREATE TABLE IF NOT EXISTS service_schedules (
  id TEXT PRIMARY KEY,
  bike_id TEXT NOT NULL,
  title TEXT NOT NULL,
  service_type TEXT DEFAULT 'regular',
  due_date TEXT,
  due_odo_m INTEGER,
  interval_days INTEGER,
  interval_km INTEGER,
  warn_days_before INTEGER NOT NULL DEFAULT 7,
  warn_km_before INTEGER NOT NULL DEFAULT 100,
  status TEXT NOT NULL DEFAULT 'active',
  snoozed_until TEXT,
  last_completed_date TEXT,
  last_completed_odo_m INTEGER,
  last_bill_id TEXT,
  note TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  FOREIGN KEY (bike_id) REFERENCES bikes(id) ON DELETE CASCADE
);

CREATE INDEX IF NOT EXISTS idx_svc_bike ON service_schedules(bike_id, status);

CREATE TABLE IF NOT EXISTS audit_logs (
  id TEXT PRIMARY KEY,
  entity_type TEXT NOT NULL,
  entity_id TEXT NOT NULL,
  action TEXT NOT NULL,
  old_json TEXT,
  new_json TEXT,
  reason TEXT,
  created_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS idempotency_keys (
  key TEXT PRIMARY KEY,
  response_json TEXT NOT NULL,
  status_code INTEGER NOT NULL,
  created_at TEXT NOT NULL,
  path TEXT
);

CREATE TABLE IF NOT EXISTS media_files (
  key TEXT PRIMARY KEY,
  bike_id TEXT,
  category TEXT NOT NULL,
  mime_type TEXT NOT NULL,
  size_bytes INTEGER NOT NULL,
  created_at TEXT NOT NULL
);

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

-- Where someone went during the day and with what. The way itself is taken off after 60 days.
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

-- ---------- People who use a vehicle again and again ----------
CREATE TABLE IF NOT EXISTS people (
  id TEXT PRIMARY KEY,
  bike_id TEXT NOT NULL,
  name TEXT NOT NULL,
  token TEXT,
  created_at TEXT NOT NULL,
  gone_at TEXT,
  FOREIGN KEY (bike_id) REFERENCES bikes(id) ON DELETE CASCADE
);
CREATE INDEX IF NOT EXISTS idx_people_bike ON people(bike_id);

CREATE TABLE IF NOT EXISTS people_money (
  id TEXT PRIMARY KEY,
  person_id TEXT NOT NULL,
  kind TEXT NOT NULL,
  amount_paise INTEGER NOT NULL,
  business_date TEXT NOT NULL,
  note TEXT,
  created_at TEXT NOT NULL,
  FOREIGN KEY (person_id) REFERENCES people(id) ON DELETE CASCADE
);
CREATE INDEX IF NOT EXISTS idx_people_money ON people_money(person_id, business_date);
CREATE INDEX IF NOT EXISTS idx_rides_person ON rides(person_id) WHERE person_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_fuel_paid_by ON fuel_logs(paid_by) WHERE paid_by IS NOT NULL;
