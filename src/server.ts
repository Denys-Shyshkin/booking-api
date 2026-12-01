import { createServer, type ServerResponse } from "node:http";
import { services } from "./services.js";

const PORT = Number(process.env.PORT ?? 3000);

function sendJson(res: ServerResponse, status: number, body: unknown): void {
  res.writeHead(status, { "Content-Type": "application/json; charset=utf-8" });
  res.end(JSON.stringify(body));
}

const server = createServer((req, res) => {
  console.log(req.method, req.url);

  const url = new URL(req.url ?? "/", "http://localhost");

  if (req.method === "GET" && url.pathname === "/") {
    return sendJson(res, 200, { message: "Hello from booking-api" });
  }

  if (req.method === "GET" && url.pathname === "/hello") {
    const name = url.searchParams.get("name") ?? "stranger";
    return sendJson(res, 200, { message: `Hello, ${name}` });
  }

  if (req.method === "GET" && url.pathname === "/services") {
    const activeServices = services.filter((service) => service.active);
    return sendJson(res, 200, activeServices);
  }

  if (req.method === "GET" && url.pathname.startsWith("/services/")) {
    const segments = url.pathname.split("/");
    const serviceId = segments[2];

    if (!serviceId || segments.length > 3) {
      return sendJson(res, 404, { error: "Service not found" });
    }

    const service = services.find((s) => s.active && s.id === serviceId);

    if (!service) {
      return sendJson(res, 404, { error: "Service not found" });
    }

    return sendJson(res, 200, service);
  }

  sendJson(res, 404, { error: "Not found" });
});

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
