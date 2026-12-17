import { isCreateBookingInput } from "./bookings.model.js";
import type { BookingsService } from "./bookings.service.js";
import { type Request, type Response, Router } from "express";
import { requireJson } from "../middleware/require-json.js";
import { parseJsonBody } from "../middleware/json-body.js";

export function createBookingsRouter(bookingsService: BookingsService): Router {
  const bookingsRouter = Router();

  bookingsRouter.get("/", getBookingsHandler);
  bookingsRouter.get("/:id", getBookingHandler);
  bookingsRouter.post("/", requireJson, parseJsonBody, postBookingHandler);

  function getBookingsHandler(req: Request, res: Response): void {
    const bookings = bookingsService.getAllBookings();
    res.json(bookings);
  }

  function getBookingHandler(
    req: Request<{ id: string }>,
    res: Response,
  ): void {
    const booking = bookingsService.getBookingById(req.params.id);

    if (!booking) {
      res.status(404).json({ error: "Booking not found" });
      return;
    }

    res.json(booking);
  }

  async function postBookingHandler(
    req: Request,
    res: Response,
  ): Promise<void> {
    const data: unknown = req.body;

    if (!isCreateBookingInput(data)) {
      res.status(400).json({
        error:
          "Body must be { serviceId: non-empty string, clientName: non-empty string (max 100), startTime: UTC ISO string ending in Z, e.g. 2027-01-15T10:00:00Z }",
      });
      return;
    }

    const booking = await bookingsService.createBooking(data);

    res.setHeader("Location", `${req.baseUrl}/${booking.id}`);
    res.status(201).json(booking);
  }

  return bookingsRouter;
}
