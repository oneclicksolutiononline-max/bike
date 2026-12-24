-- As in everyone's own database: where a bike was said to stand, and what its petrol may cost in a month.
ALTER TABLE bikes ADD COLUMN parked_json TEXT;
ALTER TABLE bikes ADD COLUMN fuel_budget_paise INTEGER;
