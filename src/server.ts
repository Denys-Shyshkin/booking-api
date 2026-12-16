import { createServer } from "node:http";
import { loadBookings } from "./booking-storage.js";
import express from "express";
import { getHealthHandler } from "./routes/health.js";
import { servicesRouter } from "./routes/services.js";
import { bookingsRouter } from "./routes/bookings.js";
import { logRequest } from "./middleware/logger.js";
import { rejectTrailingSlash } from "./middleware/trailing-slash.js";
import { notFound } from "./middleware/not-found.js";
import { errorHandler } from "./middleware/error-handler.js";

const PORT = Number(process.env.PORT ?? 3000);

const app = express();
app.disable("x-powered-by");

app.use(logRequest);
app.use(rejectTrailingSlash);

app.get("/health", getHealthHandler);

app.use("/services", servicesRouter);
app.use("/bookings", bookingsRouter);

app.use(notFound);

app.use(errorHandler);

const server = createServer(app);

try {
  await loadBookings();
} catch (err) {
  console.error("Failed to load bookings:", err);
  process.exit(1);
}

server.listen(PORT, () => console.log(`Listening on http://localhost:${PORT}`));

function shutdown(signal: string): void {
  console.log(`${signal} received, closing server...`);
  server.close(() => {
    console.log("Server closed");
    process.exit(0);
  });
}

process.on("SIGTERM", () => shutdown("SIGTERM"));
process.on("SIGINT", () => shutdown("SIGINT"));
