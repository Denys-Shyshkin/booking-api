import { sendJson } from "../http-helpers.js";
import type { Request, Response } from "express";

export function getHealthHandler(req: Request, res: Response): void {
  return sendJson(res, 200, {
    status: "ok",
    uptime: Math.round(process.uptime()),
  });
}
