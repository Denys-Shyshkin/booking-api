export function isNonEmptyString(value: unknown): value is string {
  return typeof value === "string" && value.trim().length > 0;
}

export function isArray(value: unknown): value is Array<unknown> {
  return Array.isArray(value);
}
