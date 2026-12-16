function readPort(): number {
  const raw = process.env.PORT;
  if (raw === undefined) {
    return 3000;
  }

  if (!/^\d+$/.test(raw)) {
    throw new Error(`PORT must be a whole number, got "${raw}"`);
  }

  const port = Number(raw);
  if (port < 1 || port > 65535) {
    throw new Error(`PORT must be from 1 to 65535, got ${port}`);
  }

  return port;
}

function readBookingsFile(): string {
  const raw = process.env.BOOKINGS_FILE;
  if (raw === undefined) {
    return "data/bookings.json";
  }

  if (!raw.trim()) {
    throw new Error(`BOOKINGS_FILE must not be empty or blank`);
  }

  return raw;
}

export const config = {
  port: readPort(),
  bookingsFile: readBookingsFile(),
};
