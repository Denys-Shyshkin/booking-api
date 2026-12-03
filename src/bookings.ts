import { services } from "./services.js";
import { HttpError } from "./body.js";

export type CreateBookingInput = {
  serviceId: string;
  clientName: string;
  startTime: string;
};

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

export function validateBookingInput(
  data: CreateBookingInput,
): CreateBookingInput {
  const service = services.find((s) => s.active && s.id === data.serviceId);
  if (!service) {
    throw new HttpError(400, "Service doesn't exist");
  }

  const startTimeMs = new Date(data.startTime).getTime();
  if (Date.now() >= startTimeMs) {
    throw new HttpError(400, "Start time must be in the future");
  }

  const booking: CreateBookingInput = {
    serviceId: data.serviceId,
    clientName: data.clientName.trim(),
    startTime: data.startTime,
  };

  return booking;
}
