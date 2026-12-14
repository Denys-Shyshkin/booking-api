import { createServer } from "node:http";
import { loadBookings } from "./booking-storage.js";
import express, {
  type NextFunction,
  type Request,
  type Response,
} from "express";
import { getHealthHandler } from "./routes/health.js";
import { servicesRouter } from "./routes/services.js";
import { bookingsRouter } from "./routes/bookings.js";
import { isBodyParserError } from "./guards.js";
import { MAX_BODY_BYTES } from "./constants.js";
import { HttpError } from "./http-error.js";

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

app.use("/services", servicesRouter);
app.use("/bookings", bookingsRouter);

app.use((req, res) => {
  res.status(404).json({ error: "Not found" });
});

app.use((err: unknown, req: Request, res: Response, next: NextFunction) => {
  if (isBodyParserError(err) && err.status < 500) {
    if (err.type === "entity.too.large") {
      res.set("Connection", "close");
    }
    res.status(err.status).json({ error: bodyErrorMessage(err.type) });
    return;
  }

  if (err instanceof HttpError && err.status < 500) {
    res.status(err.status).json({ error: err.message });
    return;
  }

  console.error("Failed request:", err);

  if (res.headersSent) {
    next(err);
    return;
  }

  res.status(500).json({ error: "Something went wrong" });
});

function bodyErrorMessage(type: string): string {
  switch (type) {
    case "entity.parse.failed":
      return "Request body must be valid JSON";
    case "entity.too.large":
      return `Request body must be at most ${MAX_BODY_BYTES} bytes`;
    default:
      return "Invalid request body";
  }
}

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
