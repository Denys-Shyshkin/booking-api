import { services } from "./services.js";
import { randomUUID } from "node:crypto";
import { HttpError } from "./http-error.js";
import { type Booking, type CreateBookingInput } from "./booking-model.js";
import { saveBooking } from "./booking-storage.js";

const MS_IN_MIN = 60_000;

export async function createBooking(
  data: CreateBookingInput,
): Promise<Booking> {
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

  await saveBooking(booking);

  return booking;
}
