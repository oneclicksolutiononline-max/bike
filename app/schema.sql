-- माझी बाईक (Majhi Bike) - Cloudflare D1 Schema (bike-db)
-- Distances stored in meters (INTEGER), fuel in millilitres (INTEGER), money in paise (INTEGER).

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
  business_date TEXT NOT NULL,
  start_reading_id TEXT NOT NULL,
  start_odo_m INTEGER NOT NULL,
  start_at TEXT NOT NULL,
  start_place TEXT,
  end_reading_id TEXT,
  end_odo_m INTEGER,
  end_at TEXT,
  end_time_known INTEGER NOT NULL DEFAULT 0,
  end_place TEXT,
  distance_m INTEGER,
  status TEXT NOT NULL DEFAULT 'open',
  close_method TEXT,
  stops_json TEXT NOT NULL DEFAULT '[]',
  note TEXT,
  is_corrected INTEGER NOT NULL DEFAULT 0,
  correction_note TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  FOREIGN KEY (bike_id) REFERENCES bikes(id) ON DELETE CASCADE
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_rides_one_open ON rides(bike_id) WHERE status = 'open';
CREATE INDEX IF NOT EXISTS idx_rides_bike_date ON rides(bike_id, business_date, start_at);

CREATE TABLE IF NOT EXISTS fuel_logs (
  id TEXT PRIMARY KEY,
  bike_id TEXT NOT NULL,
  ride_id TEXT,
  reading_id TEXT,
  odo_m INTEGER NOT NULL,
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
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  FOREIGN KEY (bike_id) REFERENCES bikes(id) ON DELETE CASCADE
);

CREATE INDEX IF NOT EXISTS idx_fuel_bike_date ON fuel_logs(bike_id, business_date, odo_m);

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
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  FOREIGN KEY (bike_id) REFERENCES bikes(id) ON DELETE CASCADE
);

CREATE INDEX IF NOT EXISTS idx_bills_bike_date ON maintenance_bills(bike_id, business_date);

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
  created_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS media_files (
  key TEXT PRIMARY KEY,
  bike_id TEXT,
  category TEXT NOT NULL,
  mime_type TEXT NOT NULL,
  size_bytes INTEGER NOT NULL,
  created_at TEXT NOT NULL
);
