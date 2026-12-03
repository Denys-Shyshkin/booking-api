import { services } from "./services.js";
import { HttpError } from "./body.js";
import { randomUUID } from "node:crypto";

const MS_IN_MIN = 60_000;

export type CreateBookingInput = {
  serviceId: string;
  clientName: string;
  startTime: string;
};

export type BookingStatus = "pending" | "confirmed" | "cancelled" | "completed";

export type Booking = {
  id: string;
  serviceId: string;
  clientName: string;
  startTime: string; // UTC ISO, e.g. "2027-01-15T10:00:00.000Z"
  endTime: string; // UTC ISO, computed by the server
  status: BookingStatus;
};

const bookings: Booking[] = [];

function isNonEmptyString(value: unknown): value is string {
  return typeof value === "string" && value.trim().length > 0;
}

export function isCreateBookingInput(
  value: unknown,
): value is CreateBookingInput {
  if (typeof value !== "object" || value === null || Array.isArray(value)) {
    return false;
  }
  if (
    !("serviceId" in value) ||
    !("clientName" in value) ||
    !("startTime" in value)
  ) {
    return false;
  }

  const { serviceId, clientName, startTime } = value;

  if (!isNonEmptyString(serviceId)) {
    return false;
  }

  if (!isNonEmptyString(clientName) || clientName.length > 100) {
    return false;
  }

  if (
    !isNonEmptyString(startTime) ||
    !startTime.endsWith("Z") ||
    Number.isNaN(new Date(startTime).getTime())
  ) {
    return false;
  }

  return true;
}

export function createBooking(data: CreateBookingInput): Booking {
  const service = services.find((s) => s.active && s.id === data.serviceId);
  if (!service) {
    throw new HttpError(400, "Service doesn't exist");
  }

  const startTimeDate = new Date(data.startTime);
  const startTimeMs = startTimeDate.getTime();
  if (Date.now() >= startTimeMs) {
    throw new HttpError(400, "Start time must be in the future");
  }

  const endTimeMs = startTimeMs + service.durationMinutes * MS_IN_MIN;

  const booking: Booking = {
    id: randomUUID(),
    serviceId: data.serviceId,
    clientName: data.clientName.trim(),
    startTime: startTimeDate.toISOString(),
    endTime: new Date(endTimeMs).toISOString(),
    status: "pending",
  };

  bookings.push(booking);

  return booking;
}

export function listBookings(): Booking[] {
  return [...bookings];
}

export function findBooking(bookingId: string): Booking | undefined {
  return bookings.find((b) => b.id === bookingId);
}
