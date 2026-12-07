import type { IncomingMessage, ServerResponse } from "node:http";

export type RouteProps = {
  req: IncomingMessage;
  res: ServerResponse;
  url: URL;
};
