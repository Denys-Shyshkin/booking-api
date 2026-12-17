import express, { type Express } from "express";
import { logRequest } from "./middleware/logger.js";
import { rejectTrailingSlash } from "./middleware/trailing-slash.js";
import { healthRouter } from "./health/health.router.js";
import { servicesRouter } from "./services/services.router.js";
import { createBookingsRouter } from "./bookings/bookings.router.js";
import { notFound } from "./middleware/not-found.js";
import { errorHandler } from "./middleware/error-handler.js";
import type { BookingsService } from "./bookings/bookings.service.js";

type AppDependencies = {
  bookingsService: BookingsService;
};

export function createApp({ bookingsService }: AppDependencies): Express {
  const app = express();

  app.disable("x-powered-by");

  app.use(logRequest);
  app.use(rejectTrailingSlash);

  app.use("/health", healthRouter);

  app.use("/services", servicesRouter);
  app.use("/bookings", createBookingsRouter(bookingsService));

  app.use(notFound);

  app.use(errorHandler);

  return app;
}
