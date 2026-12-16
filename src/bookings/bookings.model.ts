import { isNonEmptyString } from "../shared/guards.js";

const BOOKING_STATUSES = [
  "pending",
  "confirmed",
  "cancelled",
  "completed",
] as const;

type BookingStatus = (typeof BOOKING_STATUSES)[number];

export type CreateBookingInput = {
  serviceId: string;
  clientName: string;
  startTime: string;
};

export type Booking = {
  id: string;
  serviceId: string;
  clientName: string;
  startTime: string; // UTC ISO, e.g. "2027-01-15T10:00:00.000Z"
  endTime: string; // UTC ISO, computed by the server
  status: BookingStatus;
};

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

export function isBooking(value: unknown): value is Booking {
  if (typeof value !== "object" || value === null || Array.isArray(value)) {
    return false;
  }
  if (
    !("id" in value) ||
    !("serviceId" in value) ||
    !("clientName" in value) ||
    !("startTime" in value) ||
    !("endTime" in value) ||
    !("status" in value)
  ) {
    return false;
  }

  const { id, serviceId, clientName, startTime, endTime, status } = value;

  if (
    !isNonEmptyString(id) ||
    !isNonEmptyString(serviceId) ||
    !isNonEmptyString(clientName) ||
    !isNonEmptyString(startTime) ||
    !isNonEmptyString(endTime) ||
    !isNonEmptyString(status)
  ) {
    return false;
  }

  if (!(BOOKING_STATUSES as readonly string[]).includes(status)) {
    return false;
  }

  return true;
}
