import { services } from "./services.js";
import { randomUUID } from "node:crypto";
import { readFile, writeFile, mkdir, rename } from "node:fs/promises";
import { dirname } from "node:path";
import { HttpError } from "./http-error.js";

const MS_IN_MIN = 60_000;

const BOOKINGS_FILE = process.env.BOOKINGS_FILE ?? "data/bookings.json";
const TEMP_BOOKINGS_FILE = `${BOOKINGS_FILE}.tmp`;
const BOOKINGS_FOLDER = dirname(BOOKINGS_FILE);

const BOOKING_STATUSES = [
  "pending",
  "confirmed",
  "cancelled",
  "completed",
] as const;

export type CreateBookingInput = {
  serviceId: string;
  clientName: string;
  startTime: string;
};

export type BookingStatus = (typeof BOOKING_STATUSES)[number];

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

function isBooking(value: unknown): value is Booking {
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

function isArray(value: unknown): value is Array<unknown> {
  return Array.isArray(value);
}

async function addBooking(booking: Booking): Promise<void> {
  await mkdir(BOOKINGS_FOLDER, { recursive: true });
  await writeFile(TEMP_BOOKINGS_FILE, JSON.stringify([...bookings, booking]));
  await rename(TEMP_BOOKINGS_FILE, BOOKINGS_FILE);
  bookings.push(booking);
}

let queue: Promise<void> = Promise.resolve();

function addBookingQueued(booking: Booking): Promise<void> {
  const run = queue.then(() => addBooking(booking));
  queue = run.catch(() => {});
  return run;
}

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

  await addBookingQueued(booking);

  return booking;
}

export function listBookings(): Booking[] {
  return [...bookings];
}

export function findBooking(bookingId: string): Booking | undefined {
  return bookings.find((b) => b.id === bookingId);
}

export async function loadBookings(): Promise<void> {
  let bookingsText: string;
  try {
    bookingsText = await readFile(BOOKINGS_FILE, "utf8");
  } catch (err) {
    if (err instanceof Error && "code" in err && err.code === "ENOENT") {
      console.log(`No bookings yet in ${BOOKINGS_FILE}`);
      return;
    }

    throw err;
  }

  let result: unknown;
  try {
    result = JSON.parse(bookingsText);
  } catch {
    throw new Error(`The content is not a valid JSON in ${BOOKINGS_FILE}`);
  }

  if (!isArray(result)) {
    throw new Error(`The content is not an array in ${BOOKINGS_FILE}`);
  }

  if (!result.every(isBooking)) {
    throw new Error(
      `The content is not an array of valid bookings in ${BOOKINGS_FILE}`,
    );
  }

  bookings.push(...result);

  console.log(`${result.length} bookings were loaded from ${BOOKINGS_FILE}`);
}
