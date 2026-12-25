-- Numbers are proven over WhatsApp. Someone who hides the number there still has one lasting name
-- for My Bike (business-scoped user id); then `number` is "wa:" and that name.
ALTER TABLE proven_numbers ADD COLUMN wa_user TEXT;
CREATE UNIQUE INDEX IF NOT EXISTS idx_proven_wa ON proven_numbers (wa_user);
