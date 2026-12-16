import type { Request, Response, NextFunction } from "express";
import { notFound } from "./not-found.js";

// Trailing slashes are a 404 (no strict routing; one rule for app routes and routers)
export function rejectTrailingSlash(
  req: Request,
  res: Response,
  next: NextFunction,
): void {
  if (req.path !== "/" && req.path.endsWith("/")) {
    notFound(req, res);
    return;
  }
  next();
}
