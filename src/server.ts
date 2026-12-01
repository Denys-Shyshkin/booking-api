import { createServer } from "node:http";

const server = createServer((req, res) => {
  console.log(req.method, req.url);
  res.end("Hello from booking-api");
});

server.listen(3000, () => console.log("Listening on http://localhost:3000"));