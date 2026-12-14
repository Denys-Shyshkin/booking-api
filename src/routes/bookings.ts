import { readJsonBody } from "../body.js";
import { isCreateBookingInput, type Booking } from "../booking-model.js";
import { findBooking, listBookings } from "../booking-storage.js";
import { createBooking } from "../bookings.js";
import { HttpError } from "../http-error.js";
import { type Request, type Response, Router } from "express";
import { requireJson } from "../require-json.js";

export const bookingsRouter = Router();

bookingsRouter.get("/", getBookingsHandler);
bookingsRouter.get("/:id", getBookingHandler);
bookingsRouter.post("/", requireJson, postBookingHandler);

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
  let data: unknown;

  try {
    data = await readJsonBody(req);
  } catch (err) {
    if (err instanceof HttpError) {
      if (err.closeConnection) {
        res.setHeader("Connection", "close");
      }
      res.status(err.status).json({ error: err.message });
      return;
    }

    throw err;
  }

  if (!isCreateBookingInput(data)) {
    res.status(400).json({
      error:
        "Body must be { serviceId: non-empty string, clientName: non-empty string (max 100), startTime: UTC ISO string ending in Z, e.g. 2027-01-15T10:00:00Z }",
    });
    return;
  }

  let booking: Booking;
  try {
    booking = await createBooking(data);
  } catch (err) {
    if (err instanceof HttpError) {
      res.status(err.status).json({ error: err.message });
      return;
    }

    throw err;
  }

  res.setHeader("Location", `${req.baseUrl}/${booking.id}`);
  res.status(201).json(booking);
}
