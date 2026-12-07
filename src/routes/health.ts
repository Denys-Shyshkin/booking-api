import { sendJson } from "../http-helpers.js";
import type { RouteProps } from "./types.js";

export function getHealthHandler(props: RouteProps): void {
  const { res } = props;

  return sendJson(res, 200, {
    status: "ok",
    uptime: Math.round(process.uptime()),
  });
}
