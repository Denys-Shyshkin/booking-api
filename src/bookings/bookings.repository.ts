import { dirname } from "node:path";
import { isBooking, type Booking } from "./bookings.model.js";
import { mkdir, readFile, rename, writeFile } from "node:fs/promises";
import { isArray } from "../shared/guards.js";
import { config } from "../config.js";

const TEMP_BOOKINGS_FILE = `${config.bookingsFile}.tmp`;
const BOOKINGS_FOLDER = dirname(config.bookingsFile);

const bookings: Booking[] = [];

async function addBooking(booking: Booking): Promise<void> {
  await mkdir(BOOKINGS_FOLDER, { recursive: true });
  await writeFile(TEMP_BOOKINGS_FILE, JSON.stringify([...bookings, booking]));
  await rename(TEMP_BOOKINGS_FILE, config.bookingsFile);
  bookings.push(booking);
}

let queue: Promise<void> = Promise.resolve();

export function saveBooking(booking: Booking): Promise<void> {
  const run = queue.then(() => addBooking(booking));
  queue = run.catch(() => {});
  return run;
}

export function findAllBookings(): Booking[] {
  return [...bookings];
}

export function findBookingById(bookingId: string): Booking | undefined {
  return bookings.find((b) => b.id === bookingId);
}

export async function loadBookings(): Promise<void> {
  let bookingsText: string;
  try {
    bookingsText = await readFile(config.bookingsFile, "utf8");
  } catch (err) {
    if (err instanceof Error && "code" in err && err.code === "ENOENT") {
      console.log(`No bookings yet in ${config.bookingsFile}`);
      return;
    }

    throw err;
  }

  let result: unknown;
  try {
    result = JSON.parse(bookingsText);
  } catch {
    throw new Error(
      `The content is not a valid JSON in ${config.bookingsFile}`,
    );
  }

  if (!isArray(result)) {
    throw new Error(`The content is not an array in ${config.bookingsFile}`);
  }

  if (!result.every(isBooking)) {
    throw new Error(
      `The content is not an array of valid bookings in ${config.bookingsFile}`,
    );
  }

  bookings.push(...result);

  console.log(
    `${result.length} bookings were loaded from ${config.bookingsFile}`,
  );
}
