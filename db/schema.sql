-- Recreates every table from scratch: all rows are deleted. Dev and test databases only.
DROP TABLE IF EXISTS bookings;
DROP TABLE IF EXISTS services;
DROP TABLE IF EXISTS users;

CREATE TABLE services (
  id text PRIMARY KEY,
  name text NOT NULL,
  duration_minutes integer NOT NULL,
  price integer NOT NULL, -- in kopiyky
  active boolean NOT NULL DEFAULT true
);

CREATE TABLE users (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name text NOT NULL CHECK (name <> ''),
  email text NOT NULL UNIQUE CHECK (email = lower(email)),
  role text NOT NULL DEFAULT 'client' CHECK (role IN ('client', 'admin')),
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE bookings (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  client_id uuid NOT NULL REFERENCES users (id),
  service_id text NOT NULL REFERENCES services (id),
  start_time timestamptz NOT NULL,
  end_time timestamptz NOT NULL,
  status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'confirmed', 'cancelled', 'completed')),
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT end_time_after_start_time CHECK (start_time < end_time)
);

CREATE INDEX bookings_client_id_idx ON bookings (client_id);
CREATE INDEX bookings_service_id_idx ON bookings (service_id);
