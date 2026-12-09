import { getActiveServiceById, getActiveServices } from "../services.js";
import type { Request, Response } from "express";

export function getServicesHandler(req: Request, res: Response): void {
  const activeServices = getActiveServices();
  res.json(activeServices);
}

export function getServiceHandler(
  req: Request<{ id: string }>,
  res: Response,
): void {
  const service = getActiveServiceById(req.params.id);

  if (!service) {
    res.status(404).json({ error: "Service not found" });
    return;
  }

  res.json(service);
}
