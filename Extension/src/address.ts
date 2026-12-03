// How a saved article's address is matched: the same rule as Clew's (Articles.swift),
// checked against the same cases (Contract/v1/article-keys.json). Chrome matches pages
// itself, so Clew is never told about pages that are not saved (SPEC "What stays in
// Chrome").

/** Tracking parameters that are never part of an article's address. */
function isTracking(name: string): boolean {
  const n = name.toLowerCase();
  return n.startsWith("utm_") || n === "fbclid" || n === "gclid";
}

/** Characters Chrome leaves as they are in an address and Clew writes encoded (its
 * URLComponents), so both keys read alike (Gemini review). */
const encodeAsClew = (s: string) =>
  s
    .replace(/[[\]{}|^`\\]/g, (c) => `%${c.charCodeAt(0).toString(16).toUpperCase().padStart(2, "0")}`)
    // A `%` that starts no escape is a `%` itself.
    .replace(/%(?![0-9A-Fa-f]{2})/g, "%25");

/** Clew refuses longer addresses. */
const MAX_ADDRESS = 2_048;

/** The key an address is matched by: its site (host without `www.`), port, path without
 * trailing `/` and query without tracking parameters; `http` and `https` alike. Nothing
 * for an address that is not http or https. */
export function articleKey(address: string): string | undefined {
  if (new TextEncoder().encode(address).length > MAX_ADDRESS) return undefined;
  let url: URL;
  try {
    url = new URL(address);
  } catch {
    return undefined;
  }
  if (url.protocol !== "http:" && url.protocol !== "https:") return undefined;
  const host = url.hostname.toLowerCase();
  if (!host) return undefined;
  const site = host.startsWith("www.") ? host.slice(4) : host;
  const port = url.port ? `:${url.port}` : "";
  const path = encodeAsClew(url.pathname.replace(/\/+$/, ""));
  const kept = url.search
    .replace(/^\?/, "")
    .split("&")
    .filter((part) => part !== "" && !isTracking(part.split("=")[0] ?? ""));
  const query = kept.length ? `?${encodeAsClew(kept.join("&"))}` : "";
  return site + port + path + query;
}

/** The site of an address, as "Track reading on …" names it: its host without `www.`. */
export function siteOf(address: string): string | undefined {
  try {
    const url = new URL(address);
    if (url.protocol !== "http:" && url.protocol !== "https:") return undefined;
    const host = url.hostname.toLowerCase();
    return host.startsWith("www.") ? host.slice(4) : host;
  } catch {
    return undefined;
  }
}

/** Chrome's match patterns for a site, with and without `www.` (SPEC "Tracking a site"). */
export function siteOrigins(site: string): string[] {
  return [`*://${site}/*`, `*://www.${site}/*`];
}
