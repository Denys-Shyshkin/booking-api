-- Starting data. Run right after db/schema.sql: psql -d booking_api -v ON_ERROR_STOP=1 -f db/schema.sql -f db/seed.sql
INSERT INTO services (id, name, duration_minutes, price, active) VALUES
  ('s1', 'Haircut', 90, 150000, true),
  ('s2', 'Beard Trim', 30, 75000, true),
  ('s3', 'Hair Coloring', 120, 350000, true),
  ('s4', 'Scalp Treatment', 45, 120000, false);
