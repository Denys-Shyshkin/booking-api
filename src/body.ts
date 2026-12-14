import type { IncomingMessage } from "node:http";
import { HttpError } from "./http-error.js";

const MAX_BODY_BYTES = 100 * 1024; // 100 KB

async function readBodyBuffer(req: IncomingMessage): Promise<Buffer> {
  const chunks: Buffer[] = [];
  let totalBytes = 0;

  for await (const chunk of req) {
    if (!Buffer.isBuffer(chunk)) {
      throw new Error(`Expected a Buffer chunk, got ${typeof chunk}`);
    }

    totalBytes += chunk.length;
    if (totalBytes > MAX_BODY_BYTES) {
      throw new HttpError(
        413,
        `Request body must be at most ${MAX_BODY_BYTES} bytes`,
        true,
      );
    }
    chunks.push(chunk);
  }

  return Buffer.concat(chunks);
}

export async function readJsonBody(req: IncomingMessage): Promise<unknown> {
  const body = await readBodyBuffer(req);

  let data: unknown;
  try {
    data = JSON.parse(body.toString("utf8"));
  } catch {
    throw new HttpError(400, "Request body must be valid JSON");
  }

  return data;
}
