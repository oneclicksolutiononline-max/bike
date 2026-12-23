-- An entry keeps the id its phone gave it, and a finished request the address it was for.
ALTER TABLE maintenance_bills ADD COLUMN client_id TEXT;
CREATE UNIQUE INDEX IF NOT EXISTS idx_bills_client_id ON maintenance_bills(client_id) WHERE client_id IS NOT NULL;
ALTER TABLE idempotency_keys ADD COLUMN path TEXT;
