import type { Service } from "./services.model.js";
import { findServiceById, findAllServices } from "./services.repository.js";

export function getActiveServices(): Service[] {
  return findAllServices().filter((s) => s.active);
}

export function getActiveServiceById(serviceId: string): Service | undefined {
  const service = findServiceById(serviceId);

  if (!service || !service.active) {
    return;
  }

  return service;
}
