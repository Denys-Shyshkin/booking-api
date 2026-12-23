-- GET /services - active services, sorted by id
SELECT id, name, duration_minutes, price, active FROM services WHERE active = true ORDER BY id;

-- GET /services/:id - active service with specific id
SELECT id, name, duration_minutes, price, active FROM services WHERE active = true AND id = 's1';

-- All bookings, sorted by start time
SELECT b.id, b.start_time, b.end_time, b.status, u.name AS client_name, s.name AS service_name 
FROM bookings b
JOIN users u ON u.id = b.client_id
JOIN services s ON s.id = b.service_id
ORDER BY b.start_time;

-- Bookings that start on 15 March 2027, Kyiv time, sorted by start time
SELECT b.id, b.start_time, b.end_time, b.status, u.name AS client_name, s.name AS service_name 
FROM bookings b
JOIN users u ON u.id = b.client_id
JOIN services s ON s.id = b.service_id
WHERE b.start_time >= '2027-03-15T00:00:00+02:00'
  AND b.start_time < '2027-03-16T00:00:00+02:00'
ORDER BY b.start_time;
