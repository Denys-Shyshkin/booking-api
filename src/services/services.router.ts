import {
  getActiveServiceById,
  getActiveServices,
} from "./services.repository.js";
import { type Request, type Response, Router } from "express";

export const servicesRouter = Router();

servicesRouter.get("/", getServicesHandler);
servicesRouter.get("/:id", getServiceHandler);

function getServicesHandler(req: Request, res: Response): void {
  const activeServices = getActiveServices();
  res.json(activeServices);
}

function getServiceHandler(req: Request<{ id: string }>, res: Response): void {
  const service = getActiveServiceById(req.params.id);

  if (!service) {
    res.status(404).json({ error: "Service not found" });
    return;
  }

  res.json(service);
}
