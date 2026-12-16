import { getActiveServiceById } from "./services.js";
import { randomUUID } from "node:crypto";
import { type Booking, type CreateBookingInput } from "./booking-model.js";
import { saveBooking } from "./booking-storage.js";
import { BusinessRuleError } from "./business-rule-error.js";

const MS_IN_MIN = 60_000;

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
