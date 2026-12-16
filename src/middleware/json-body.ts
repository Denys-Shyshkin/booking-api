import express from "express";

const MAX_BODY_BYTES = 100 * 1024; // 100 KB

export const parseJsonBody = express.json({ limit: MAX_BODY_BYTES });

type BodyParserError = { status: number; type: string };

export function isBodyParserError(err: unknown): err is BodyParserError {
  return (
    typeof err === "object" &&
    err !== null &&
    "status" in err &&
    typeof err.status === "number" &&
    "type" in err &&
    typeof err.type === "string"
  );
}

export function bodyErrorMessage(type: string): string {
  switch (type) {
    case "entity.parse.failed":
      return "Request body must be valid JSON";
    case "entity.too.large":
      return `Request body must be at most ${MAX_BODY_BYTES} bytes`;
    default:
      return "Invalid request body";
  }
}
