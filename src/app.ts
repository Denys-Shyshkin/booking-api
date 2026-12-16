import express, { type Express } from "express";
import { logRequest } from "./middleware/logger.js";
import { rejectTrailingSlash } from "./middleware/trailing-slash.js";
import { getHealthHandler } from "./routes/health.js";
import { servicesRouter } from "./routes/services.js";
import { bookingsRouter } from "./routes/bookings.js";
import { notFound } from "./middleware/not-found.js";
import { errorHandler } from "./middleware/error-handler.js";

export function createApp(): Express {
  const app = express();

  app.disable("x-powered-by");

  app.use(logRequest);
  app.use(rejectTrailingSlash);

  app.get("/health", getHealthHandler);

  app.use("/services", servicesRouter);
  app.use("/bookings", bookingsRouter);

  app.use(notFound);

  app.use(errorHandler);

  return app;
}
