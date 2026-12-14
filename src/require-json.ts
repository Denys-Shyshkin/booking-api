import type { Request, Response, NextFunction } from "express";

export function requireJson(
  req: Request,
  res: Response,
  next: NextFunction,
): void {
  // req.is returns "null" when there's no body
  if (req.is("application/json") === false) {
    res.set("Connection", "close");
    res.status(415).json({ error: "Content-Type must be application/json" });
    return;
  }
  next();
}
