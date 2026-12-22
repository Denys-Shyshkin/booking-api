-- GET /services - active services, sorted by id
SELECT id, name, duration_minutes, price, active FROM services WHERE active = true ORDER BY id;

-- GET /services/:id - active service with specific id
SELECT id, name, duration_minutes, price, active FROM services WHERE active = true AND id = 's1';
