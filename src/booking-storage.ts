import { dirname } from "node:path";
import { isBooking, type Booking } from "./booking-model.js";
import { mkdir, readFile, rename, writeFile } from "node:fs/promises";
import { isArray } from "./guards.js";

const BOOKINGS_FILE = process.env.BOOKINGS_FILE ?? "data/bookings.json";
const TEMP_BOOKINGS_FILE = `${BOOKINGS_FILE}.tmp`;
const BOOKINGS_FOLDER = dirname(BOOKINGS_FILE);

const bookings: Booking[] = [];

async function addBooking(booking: Booking): Promise<void> {
  await mkdir(BOOKINGS_FOLDER, { recursive: true });
  await writeFile(TEMP_BOOKINGS_FILE, JSON.stringify([...bookings, booking]));
  await rename(TEMP_BOOKINGS_FILE, BOOKINGS_FILE);
  bookings.push(booking);
}

let queue: Promise<void> = Promise.resolve();

export function saveBooking(booking: Booking): Promise<void> {
  const run = queue.then(() => addBooking(booking));
  queue = run.catch(() => {});
  return run;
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
