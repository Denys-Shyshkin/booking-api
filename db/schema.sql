-- Recreates every table from scratch: all rows are deleted. Dev and test databases only.
DROP TABLE IF EXISTS services;

CREATE TABLE services (
  id text PRIMARY KEY,
  name text NOT NULL,
  duration_minutes integer NOT NULL,
  price integer NOT NULL, -- in kopiyky
  active boolean NOT NULL DEFAULT true
);
