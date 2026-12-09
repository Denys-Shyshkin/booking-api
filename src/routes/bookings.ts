import { readJsonBody } from "../body.js";
import { isCreateBookingInput, type Booking } from "../booking-model.js";
import { findBooking, listBookings } from "../booking-storage.js";
import { createBooking } from "../bookings.js";
import { HttpError } from "../http-error.js";
import { sendJson } from "../http-helpers.js";
import type { Request, Response } from "express";

export function getBookingsHandler(req: Request, res: Response): void {
  const bookings = listBookings();
  return sendJson(res, 200, bookings);
}

export function getBookingHandler(
  req: Request<{ id: string }>,
  res: Response,
): void {
  const booking = findBooking(req.params.id);

  if (!booking) {
    return sendJson(res, 404, { error: "Booking not found" });
  }

  return sendJson(res, 200, booking);
}

export async function postBookingHandler(
  req: Request,
  res: Response,
): Promise<void> {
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
