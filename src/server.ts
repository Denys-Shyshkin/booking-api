import { createServer } from "node:http";
import { loadBookings } from "./booking-storage.js";
import express, {
  type NextFunction,
  type Request,
  type Response,
} from "express";
import { getHealthHandler } from "./routes/health.js";
import { getServiceHandler, getServicesHandler } from "./routes/services.js";
import {
  getBookingHandler,
  getBookingsHandler,
  postBookingHandler,
} from "./routes/bookings.js";

const PORT = Number(process.env.PORT ?? 3000);

const app = express();
app.disable("x-powered-by");

app.use((req, res, next) => {
  console.log(req.method, req.url);
  next();
});

// Trailing slashes are a 404 (no strict routing; one rule for app routes and routers)
app.use((req, res, next) => {
  if (req.path !== "/" && req.path.endsWith("/")) {
    res.status(404).json({ error: "Not found" });
    return;
  }
  next();
});

app.get("/health", getHealthHandler);
app.get("/services", getServicesHandler);
app.get("/services/:id", getServiceHandler);
app.get("/bookings", getBookingsHandler);
app.get("/bookings/:id", getBookingHandler);

app.post("/bookings", postBookingHandler);

app.use((req, res) => {
  res.status(404).json({ error: "Not found" });
});

app.use((err: unknown, req: Request, res: Response, next: NextFunction) => {
  console.error("Failed request:", err);

  if (res.headersSent) {
    next(err);
    return;
  }

  res.status(500).json({ error: "Something went wrong" });
});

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
