import { createServer } from "node:http";
import { loadBookings } from "./booking-storage.js";
import { router } from "./router.js";
import { sendJson } from "./http-helpers.js";
import express, {
  type NextFunction,
  type Request,
  type Response,
} from "express";

const PORT = Number(process.env.PORT ?? 3000);

const app = express();
app.disable("x-powered-by");

app.use(router);

app.use((err: unknown, req: Request, res: Response, next: NextFunction) => {
  console.error("Failed request:", err);

  if (res.headersSent) {
    next(err);
    return;
  }

  sendJson(res, 500, { error: "Something went wrong" });
});

const server = createServer(app);

try {
  await loadBookings();
} catch (err) {
  console.error("Failed to load bookings:", err);
  process.exit(1);
}

server.listen(PORT, () => console.log(`Listening on http://localhost:${PORT}`));

function shutdown(signal: string): void {
  console.log(`${signal} received, closing server...`);
  server.close(() => {
    console.log("Server closed");
    process.exit(0);
  });
}

process.on("SIGTERM", () => shutdown("SIGTERM"));
process.on("SIGINT", () => shutdown("SIGINT"));
