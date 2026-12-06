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
