import { isCreateBookingInput } from "../booking-model.js";
import { findBooking, listBookings } from "../booking-storage.js";
import { createBooking } from "../bookings.js";
import express, { type Request, type Response, Router } from "express";
import { requireJson } from "../require-json.js";
import { MAX_BODY_BYTES } from "../constants.js";

export const bookingsRouter = Router();

bookingsRouter.get("/", getBookingsHandler);
bookingsRouter.get("/:id", getBookingHandler);
bookingsRouter.post(
  "/",
  requireJson,
  express.json({ limit: MAX_BODY_BYTES }),
  postBookingHandler,
);

function getBookingsHandler(req: Request, res: Response): void {
  const bookings = listBookings();
  res.json(bookings);
}

function getBookingHandler(req: Request<{ id: string }>, res: Response): void {
  const booking = findBooking(req.params.id);

  if (!booking) {
    res.status(404).json({ error: "Booking not found" });
    return;
  }

  res.json(booking);
}

async function postBookingHandler(req: Request, res: Response): Promise<void> {
  const data: unknown = req.body;

  if (!isCreateBookingInput(data)) {
    res.status(400).json({
      error:
        "Body must be { serviceId: non-empty string, clientName: non-empty string (max 100), startTime: UTC ISO string ending in Z, e.g. 2027-01-15T10:00:00Z }",
    });
    return;
  }

  const booking = await createBooking(data);

  res.setHeader("Location", `${req.baseUrl}/${booking.id}`);
  res.status(201).json(booking);
}
