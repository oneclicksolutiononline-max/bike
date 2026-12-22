-- Speeds and stops measured by the phone for each trip.
ALTER TABLE rides ADD COLUMN stats_json TEXT;

INSERT OR REPLACE INTO app_config (key, value, updated_at)
VALUES ('schema_version', '6', datetime('now'));
