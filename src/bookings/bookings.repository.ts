import { dirname } from "node:path";
import { isBooking, type Booking } from "./bookings.model.js";
import { mkdir, readFile, rename, writeFile } from "node:fs/promises";
import { isArray } from "../shared/guards.js";

export type BookingsRepository = {
  loadBookings: () => Promise<void>;
  saveBooking: (booking: Booking) => Promise<void>;
  findAllBookings: () => Booking[];
  findBookingById: (bookingId: string) => Booking | undefined;
};

export function createBookingsRepository(
  bookingsFile: string,
): BookingsRepository {
  const tempBookingsFile = `${bookingsFile}.tmp`;
  const bookingsFolder = dirname(bookingsFile);

  const bookings: Booking[] = [];

  async function addBooking(booking: Booking): Promise<void> {
    await mkdir(bookingsFolder, { recursive: true });
    await writeFile(tempBookingsFile, JSON.stringify([...bookings, booking]));
    await rename(tempBookingsFile, bookingsFile);
    bookings.push(booking);
  }

  let queue: Promise<void> = Promise.resolve();

  function saveBooking(booking: Booking): Promise<void> {
    const run = queue.then(() => addBooking(booking));
    queue = run.catch(() => {});
    return run;
  }

  function findAllBookings(): Booking[] {
    return [...bookings];
  }

  function findBookingById(bookingId: string): Booking | undefined {
    return bookings.find((b) => b.id === bookingId);
  }

  async function loadBookings(): Promise<void> {
    let bookingsText: string;
    try {
      bookingsText = await readFile(bookingsFile, "utf8");
    } catch (err) {
      if (err instanceof Error && "code" in err && err.code === "ENOENT") {
        console.log(`No bookings yet in ${bookingsFile}`);
        return;
      }

      throw err;
    }

    let result: unknown;
    try {
      result = JSON.parse(bookingsText);
    } catch {
      throw new Error(`The content is not a valid JSON in ${bookingsFile}`);
    }

    if (!isArray(result)) {
      throw new Error(`The content is not an array in ${bookingsFile}`);
    }

    if (!result.every(isBooking)) {
      throw new Error(
        `The content is not an array of valid bookings in ${bookingsFile}`,
      );
    }

    bookings.push(...result);

    console.log(`${result.length} bookings were loaded from ${bookingsFile}`);
  }

  return {
    loadBookings,
    saveBooking,
    findAllBookings,
    findBookingById,
  };
}
