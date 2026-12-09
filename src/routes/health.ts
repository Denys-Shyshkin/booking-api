import type { Request, Response } from "express";

export function getHealthHandler(req: Request, res: Response): void {
  res.json({
    status: "ok",
    uptime: Math.round(process.uptime()),
  });
}
