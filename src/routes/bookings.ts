import { readJsonBody } from "../body.js";
import { isCreateBookingInput, type Booking } from "../booking-model.js";
import { findBooking, listBookings } from "../booking-storage.js";
import { createBooking } from "../bookings.js";
import { HttpError } from "../http-error.js";
import { getIdFromPathname, sendJson } from "../http-helpers.js";
import type { RouteProps } from "./types.js";

export function getBookingsHandler(props: RouteProps): void {
  const { res } = props;

  const bookings = listBookings();
  return sendJson(res, 200, bookings);
}

export function getBookingHandler(props: RouteProps): void {
  const { res, url } = props;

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

export async function postBookingHandler(props: RouteProps): Promise<void> {
  const { req, res } = props;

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
