-- Starting data. Run right after db/schema.sql: psql -d booking_api -v ON_ERROR_STOP=1 -f db/schema.sql -f db/seed.sql
INSERT INTO services (id, name, duration_minutes, price, active) VALUES
  ('s1', 'Haircut', 90, 150000, true),
  ('s2', 'Beard Trim', 30, 75000, true),
  ('s3', 'Hair Coloring', 120, 350000, true),
  ('s4', 'Scalp Treatment', 45, 120000, false);

INSERT INTO users (id, name, email, role) VALUES
  ('00000000-0000-4000-8000-000000000001', 'Olena Bondar', 'olena@example.com', 'admin'),
  ('00000000-0000-4000-8000-000000000002', 'Anna Kovalenko', 'anna@example.com', 'client'),
  ('00000000-0000-4000-8000-000000000003', 'Bohdan Melnyk', 'bohdan@example.com', 'client'),
  ('00000000-0000-4000-8000-000000000004', 'Clara Shevchenko', 'clara@example.com', 'client');

INSERT INTO bookings (client_id, service_id, start_time, end_time, status) VALUES
  ('00000000-0000-4000-8000-000000000003', 's4', '2026-12-01T13:00:00+00:00', '2026-12-01T13:45:00+00:00', 'completed'),
  ('00000000-0000-4000-8000-000000000002', 's1', '2027-03-15T08:00:00+00:00', '2027-03-15T09:30:00+00:00', 'confirmed'),
  ('00000000-0000-4000-8000-000000000003', 's2', '2027-03-15T16:00:00+00:00', '2027-03-15T16:30:00+00:00', 'pending'),
  ('00000000-0000-4000-8000-000000000002', 's3', '2027-03-16T10:00:00+00:00', '2027-03-16T12:00:00+00:00', 'pending');
