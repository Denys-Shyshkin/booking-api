import {
  createServer,
  type IncomingMessage,
  type ServerResponse,
} from "node:http";
import { services } from "./services.js";
import { readJsonBody } from "./body.js";
import { createBooking } from "./bookings.js";
import { HttpError } from "./http-error.js";
import { getIdFromPathname } from "./url-helpers.js";
import { isCreateBookingInput, type Booking } from "./booking-model.js";
import { findBooking, listBookings, loadBookings } from "./booking-storage.js";

const PORT = Number(process.env.PORT ?? 3000);

function sendJson(res: ServerResponse, status: number, body: unknown): void {
  res.writeHead(status, { "Content-Type": "application/json; charset=utf-8" });
  res.end(JSON.stringify(body));
}

async function requestListener(
  req: IncomingMessage,
  res: ServerResponse,
): Promise<void> {
  console.log(req.method, req.url);

  const url = new URL(req.url ?? "/", "http://localhost");

  if (req.method === "GET" && url.pathname === "/health") {
    return sendJson(res, 200, {
      status: "ok",
      uptime: Math.round(process.uptime()),
    });
  }

  if (req.method === "GET" && url.pathname === "/services") {
    const activeServices = services.filter((service) => service.active);
    return sendJson(res, 200, activeServices);
  }

  if (req.method === "GET" && url.pathname.startsWith("/services/")) {
    const serviceId = getIdFromPathname(url.pathname, "/services/");

    if (!serviceId) {
      return sendJson(res, 404, { error: "Service not found" });
    }

    const service = services.find((s) => s.active && s.id === serviceId);

    if (!service) {
      return sendJson(res, 404, { error: "Service not found" });
    }

    return sendJson(res, 200, service);
  }

  if (req.method === "GET" && url.pathname === "/bookings") {
    const bookings = listBookings();
    return sendJson(res, 200, bookings);
  }

  if (req.method === "GET" && url.pathname.startsWith("/bookings/")) {
    const bookingId = getIdFromPathname(url.pathname, "/bookings/");

    if (!bookingId) {
      return sendJson(res, 404, { error: "Booking not found" });
    }

    const booking = findBooking(bookingId);

    if (!booking) {
      return sendJson(res, 404, { error: "Booking not found" });
    }

    return sendJson(res, 200, booking);
  }

  if (req.method === "POST" && url.pathname === "/bookings") {
    let data: unknown;

    try {
      data = await readJsonBody(req);
    } catch (err) {
      if (err instanceof HttpError) {
        if (err.closeConnection) {
          res.setHeader("Connection", "close");
        }
        return sendJson(res, err.status, { error: err.message });
      }

      throw err;
    }

    if (!isCreateBookingInput(data)) {
      return sendJson(res, 400, {
        error:
          "Body must be { serviceId: non-empty string, clientName: non-empty string (max 100), startTime: UTC ISO string ending in Z, e.g. 2027-01-15T10:00:00Z }",
      });
    }

    let booking: Booking;
    try {
      booking = await createBooking(data);
    } catch (err) {
      if (err instanceof HttpError) {
        return sendJson(res, err.status, { error: err.message });
      }

      throw err;
    }

    res.setHeader("Location", `/bookings/${booking.id}`);
    return sendJson(res, 201, booking);
  }

  sendJson(res, 404, { error: "Not found" });
}

const server = createServer((req, res) => {
  requestListener(req, res).catch((err: unknown) => {
    console.error("Failed request:", err);
    if (!res.headersSent) {
      sendJson(res, 500, { error: "Something went wrong" });
    }
  });
});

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
