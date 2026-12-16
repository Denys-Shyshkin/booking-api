import type { Request, Response, NextFunction } from "express";
import { bodyErrorMessage, isBodyParserError } from "./json-body.js";
import { BusinessRuleError } from "../shared/business-rule-error.js";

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

  if (err instanceof BusinessRuleError) {
    res.status(400).json({ error: err.message });
    return;
  }

  console.error("Failed request:", err);

  if (res.headersSent) {
    next(err);
    return;
  }

  res.status(500).json({ error: "Something went wrong" });
}
