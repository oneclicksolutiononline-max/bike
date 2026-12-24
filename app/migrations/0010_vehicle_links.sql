-- Whose records a link for lending a vehicle belongs to. Only a hash of the link is kept here;
-- everything about the trip is in that person's own database.
CREATE TABLE IF NOT EXISTS vehicle_links (
  hash TEXT PRIMARY KEY,
  user_id TEXT NOT NULL,
  created_at TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_vehicle_links_user ON vehicle_links(user_id);

-- As in everyone's own database: who rode a lent vehicle, and what of the way had no positions.
ALTER TABLE rides ADD COLUMN rider_name TEXT;
ALTER TABLE rides ADD COLUMN gap_m INTEGER;
