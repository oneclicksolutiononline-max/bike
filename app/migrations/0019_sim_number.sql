-- The number now comes from the SIM, with one tap in the app: no codes and no messages any more.
DROP TABLE IF EXISTS number_checks;
DROP INDEX IF EXISTS idx_proven_wa;
ALTER TABLE proven_numbers DROP COLUMN wa_user;
