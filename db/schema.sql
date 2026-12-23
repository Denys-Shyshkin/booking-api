-- Recreates every table from scratch: all rows are deleted. Dev and test databases only.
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
