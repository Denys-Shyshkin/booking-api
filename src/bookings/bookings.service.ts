import { randomUUID } from "node:crypto";
import { type Booking, type CreateBookingInput } from "./bookings.model.js";
import {
  findBookingById,
  findAllBookings,
  saveBooking,
} from "./bookings.repository.js";
import { BusinessRuleError } from "../shared/business-rule-error.js";
import { getActiveServiceById } from "../services/services.service.js";

const MS_IN_MIN = 60_000;

export type BookingsService = {
  createBooking: (data: CreateBookingInput) => Promise<Booking>;
  getAllBookings: () => Booking[];
  getBookingById: (bookingId: string) => Booking | undefined;
};

export async function createBooking(
  data: CreateBookingInput,
): Promise<Booking> {
  const service = getActiveServiceById(data.serviceId);
  if (!service) {
    throw new BusinessRuleError("Service doesn't exist");
  }

  const startTimeDate = new Date(data.startTime);
  const startTimeMs = startTimeDate.getTime();
  if (Date.now() >= startTimeMs) {
    throw new BusinessRuleError("Start time must be in the future");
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

  await saveBooking(booking);

  return booking;
}

export function getAllBookings(): Booking[] {
  return findAllBookings();
}

export function getBookingById(bookingId: string): Booking | undefined {
  return findBookingById(bookingId);
}
