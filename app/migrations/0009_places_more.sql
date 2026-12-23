-- List prices of a nearby search that also asks for opening hours, rating and phone number
-- (Google's "Nearby Search Enterprise"), read on 2026-12-23. Adding them twice changes nothing.
INSERT OR IGNORE INTO service_prices (id, metric, region, currency, free_units, tiers_json, round_to, source, effective_from, checked_on, made_by) VALUES
  ('google.places_more:IN:2026-01-01', 'google.places_more', 'IN', 'USD', 7000, '[[5000000, 10500000000], [null, 2630000000]]', 1, 'https://developers.google.com/maps/billing-and-pricing/pricing-india', '2026-01-01', '2026-12-23', 'list'),
  ('google.places_more:GLOBAL:2026-01-01', 'google.places_more', 'GLOBAL', 'USD', 1000, '[[100000, 35000000000], [500000, 28000000000], [1000000, 21000000000], [5000000, 10500000000], [null, 2630000000]]', 1, 'https://developers.google.com/maps/billing-and-pricing/pricing', '2026-01-01', '2026-12-23', 'list');
