import { getIdFromPathname, sendJson } from "../http-helpers.js";
import { getActiveServiceById, getActiveServices } from "../services.js";
import type { RouteProps } from "./types.js";

export function getServicesHandler(props: RouteProps): void {
  const { res } = props;

  const activeServices = getActiveServices();
  return sendJson(res, 200, activeServices);
}

export function getServiceHandler(props: RouteProps): void {
  const { res, url } = props;

  const serviceId = getIdFromPathname(url.pathname, "/services/");

  if (!serviceId) {
    return sendJson(res, 404, { error: "Service not found" });
  }

  const service = getActiveServiceById(serviceId);

  if (!service) {
    return sendJson(res, 404, { error: "Service not found" });
  }

  return sendJson(res, 200, service);
}
