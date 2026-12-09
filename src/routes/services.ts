import { sendJson } from "../http-helpers.js";
import { getActiveServiceById, getActiveServices } from "../services.js";
import type { Request, Response } from "express";

export function getServicesHandler(req: Request, res: Response): void {
  const activeServices = getActiveServices();
  return sendJson(res, 200, activeServices);
}

export function getServiceHandler(
  req: Request<{ id: string }>,
  res: Response,
): void {
  const service = getActiveServiceById(req.params.id);

  if (!service) {
    return sendJson(res, 404, { error: "Service not found" });
  }

  return sendJson(res, 200, service);
}
