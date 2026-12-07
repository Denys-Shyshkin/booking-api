import type { IncomingMessage, ServerResponse } from "node:http";
import { sendJson } from "./http-helpers.js";
import { getHealthHandler } from "./routes/health.js";
import { getServiceHandler, getServicesHandler } from "./routes/services.js";
import {
  getBookingHandler,
  getBookingsHandler,
  postBookingHandler,
} from "./routes/bookings.js";

export async function router(
  req: IncomingMessage,
  res: ServerResponse,
): Promise<void> {
  console.log(req.method, req.url);

  const url = new URL(req.url ?? "/", "http://localhost");

  if (req.method === "GET" && url.pathname === "/health") {
    return getHealthHandler({ req, res, url });
  }

  if (req.method === "GET" && url.pathname === "/services") {
    return getServicesHandler({ req, res, url });
  }

  if (req.method === "GET" && url.pathname.startsWith("/services/")) {
    return getServiceHandler({ req, res, url });
  }

  if (req.method === "GET" && url.pathname === "/bookings") {
    return getBookingsHandler({ req, res, url });
  }

  if (req.method === "GET" && url.pathname.startsWith("/bookings/")) {
    return getBookingHandler({ req, res, url });
  }

  if (req.method === "POST" && url.pathname === "/bookings") {
    return postBookingHandler({ req, res, url });
  }

  sendJson(res, 404, { error: "Not found" });
}
