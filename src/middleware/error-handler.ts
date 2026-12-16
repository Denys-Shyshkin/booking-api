import type { Request, Response, NextFunction } from "express";
import { HttpError } from "../http-error.js";
import { bodyErrorMessage, isBodyParserError } from "./json-body.js";

export function errorHandler(
  err: unknown,
  req: Request,
  res: Response,
  next: NextFunction,
): void {
  if (isBodyParserError(err) && err.status < 500) {
    if (err.type === "entity.too.large") {
      res.set("Connection", "close");
    }
    res.status(err.status).json({ error: bodyErrorMessage(err.type) });
    return;
  }

  if (err instanceof HttpError && err.status < 500) {
    res.status(err.status).json({ error: err.message });
    return;
  }

  console.error("Failed request:", err);

  if (res.headersSent) {
    next(err);
    return;
  }

  res.status(500).json({ error: "Something went wrong" });
}
