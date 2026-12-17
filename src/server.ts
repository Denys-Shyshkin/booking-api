import { createServer } from "node:http";
import { createBookingsRepository } from "./bookings/bookings.repository.js";
import { createApp } from "./app.js";
import { config } from "./config.js";
import { createBookingsService } from "./bookings/bookings.service.js";

const bookingsRepository = createBookingsRepository(config.bookingsFile);
const bookingsService = createBookingsService(bookingsRepository);

const app = createApp({ bookingsService });
const server = createServer(app);

try {
  await bookingsRepository.loadBookings();
} catch (err) {
  console.error("Failed to load bookings:", err);
  process.exit(1);
}

server.listen(config.port, () =>
  console.log(`Listening on http://localhost:${config.port}`),
);

function shutdown(signal: string): void {
  console.log(`${signal} received, closing server...`);
  server.close(() => {
    console.log("Server closed");
    process.exit(0);
  });
}

process.on("SIGTERM", () => shutdown("SIGTERM"));
process.on("SIGINT", () => shutdown("SIGINT"));
