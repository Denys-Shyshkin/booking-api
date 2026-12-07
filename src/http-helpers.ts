import type { ServerResponse } from "node:http";

export function sendJson(
  res: ServerResponse,
  status: number,
  body: unknown,
): void {
  res.writeHead(status, { "Content-Type": "application/json; charset=utf-8" });
  res.end(JSON.stringify(body));
}

export function getIdFromPathname(
  pathname: string,
  prefix: string,
): string | undefined {
  if (!prefix.endsWith("/")) {
    throw new Error(`Prefix must end with "/", got "${prefix}"`);
  }

  if (!pathname.startsWith(prefix)) {
    return;
  }

  const id = pathname.slice(prefix.length);

  if (id === "" || id.includes("/")) {
    return;
  }

  return id;
}
