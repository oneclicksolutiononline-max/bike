-- As in everyone's own database: people who use a vehicle again and again, each with their own account.
ALTER TABLE rides ADD COLUMN person_id TEXT;
ALTER TABLE fuel_logs ADD COLUMN paid_by TEXT;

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
