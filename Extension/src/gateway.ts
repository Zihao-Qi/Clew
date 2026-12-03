// Talks to Clew's Gateway on 127.0.0.1 (ARCHITECTURE §6). Before sending its token,
// the extension asks Clew to prove itself: `hello` must return HMAC(secret, nonce).
// A process squatting on the port cannot, so it never sees the token.

import {
  isArticleProgressResponse,
  isArticleResponse,
  isBookmarkResponse,
  isFailure,
  isHello,
  isImportResponse,
  isListsResponse,
  isSavedArticlesResponse,
  isPairResponse,
  PORTS,
  type ArticleProgressRequest,
  type ArticleProgressResponse,
  type ArticleRequest,
  type ArticleResponse,
  type BookmarkRequest,
  type BookmarkResponse,
  type ImportRequest,
  type ImportResponse,
  type ListsResponse,
  type PairResponse,
  type SavedArticlesResponse,
} from "./contract";

export interface Pairing {
  clientId: string;
  token: string;
  secret: string;
  /** Where Clew answered last time; tried first. */
  port: number;
}

export type Fetch = (url: string, init?: RequestInit) => Promise<Response>;

export class GatewayError extends Error {
  constructor(
    readonly kind: "unreachable" | "revoked" | "turnedOff" | "refused" | "badAnswer",
    message: string,
    readonly status?: number,
  ) {
    super(message);
  }
}

const PROBE_TIMEOUT_MS = 1500;
/** Never follow redirects: a squatter could bounce `hello` to the real Clew, get its
 * proof, and then receive the token on its own port. */
const NO_REDIRECTS = { redirect: "error" } as const;

export function base64url(bytes: Uint8Array): string {
  let s = "";
  for (const b of bytes) s += String.fromCharCode(b);
  return btoa(s).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

export function fromBase64url(s: string): Uint8Array<ArrayBuffer> {
  const b = atob(s.replace(/-/g, "+").replace(/_/g, "/") + "===".slice((s.length + 3) % 4));
  return Uint8Array.from(b, (c) => c.charCodeAt(0));
}

export function newNonce(): string {
  return base64url(crypto.getRandomValues(new Uint8Array(16)));
}

export async function hmac(secret: string, message: string): Promise<string> {
  const key = await crypto.subtle.importKey("raw", fromBase64url(secret), { name: "HMAC", hash: "SHA-256" }, false, [
    "sign",
  ]);
  return base64url(new Uint8Array(await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(message))));
}

export class Gateway {
  constructor(private readonly fetchFn: Fetch) {}

  /** The port of a Clew that proved itself to `pairing`, or (unpaired) any Clew. */
  async find(pairing?: Pairing): Promise<number> {
    const order = pairing ? [pairing.port, ...PORTS.filter((p) => p !== pairing.port)] : [...PORTS];
    let unknownToClew = false;
    for (const port of order) {
      const nonce = newNonce();
      const query = `nonce=${nonce}` + (pairing ? `&client=${encodeURIComponent(pairing.clientId)}` : "");
      let hello: unknown;
      try {
        const r = await this.fetchFn(`http://127.0.0.1:${port}/v1/hello?${query}`, {
          ...NO_REDIRECTS,
          signal: AbortSignal.timeout(PROBE_TIMEOUT_MS),
        });
        if (!r.ok) continue;
        hello = await r.json();
      } catch {
        continue;
      }
      if (!isHello(hello)) continue;
      if (!pairing) return port;
      if (hello.proof !== undefined && hello.proof === (await hmac(pairing.secret, nonce))) return port;
      // No proof: a Clew that no longer knows us (removed in Settings), or something
      // pretending to be Clew. Keep looking; never send the token here.
      if (hello.proof === undefined) unknownToClew = true;
    }
    if (unknownToClew) throw new GatewayError("revoked", "Clew doesn't know this browser anymore");
    throw new GatewayError("unreachable", "Clew isn't running");
  }

  async pair(code: string, name: string): Promise<Pairing> {
    const port = await this.find();
    const r = await this.fetchFn(`http://127.0.0.1:${port}/v1/pair`, {
      ...NO_REDIRECTS,
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ code, name }),
    });
    const body: unknown = await r.json().catch(() => undefined);
    if (!r.ok) throw new GatewayError("refused", isFailure(body) ? body.error : `HTTP ${r.status}`, r.status);
    if (!isPairResponse(body)) throw new GatewayError("badAnswer", "unexpected answer");
    const paired: PairResponse = body;
    return { clientId: paired.clientId, token: paired.token, secret: paired.secret, port };
  }

  /** Sends a scan. Returns the answer and the port Clew was found on. */
  async importList(pairing: Pairing, request: ImportRequest): Promise<{ response: ImportResponse; port: number }> {
    const { body, port } = await this.post(pairing, "/v1/import", request);
    if (!isImportResponse(body)) throw new GatewayError("badAnswer", "unexpected answer");
    return { response: body, port };
  }

  /** Tells Clew a post was bookmarked or unbookmarked. */
  async bookmark(pairing: Pairing, request: BookmarkRequest): Promise<{ response: BookmarkResponse; port: number }> {
    const { body, port } = await this.post(pairing, "/v1/bookmark", request);
    if (!isBookmarkResponse(body)) throw new GatewayError("badAnswer", "unexpected answer");
    return { response: body, port };
  }

  /** Saves a page to Articles. */
  async saveArticle(pairing: Pairing, request: ArticleRequest): Promise<{ response: ArticleResponse; port: number }> {
    const { body, port } = await this.post(pairing, "/v1/articles", request);
    if (!isArticleResponse(body)) throw new GatewayError("badAnswer", "unexpected answer");
    return { response: body, port };
  }

  /** The saved articles, so pages are matched in Chrome (SPEC "What stays in Chrome"). */
  async savedArticles(pairing: Pairing): Promise<{ response: SavedArticlesResponse; port: number }> {
    const { body, port } = await this.send(pairing, "/v1/articles");
    if (!isSavedArticlesResponse(body)) throw new GatewayError("badAnswer", "unexpected answer");
    return { response: body, port };
  }

  /** How much of a saved article has been read. */
  async articleProgress(
    pairing: Pairing,
    request: ArticleProgressRequest,
  ): Promise<{ response: ArticleProgressResponse; port: number }> {
    const { body, port } = await this.post(pairing, "/v1/articles/progress", request);
    if (!isArticleProgressResponse(body)) throw new GatewayError("badAnswer", "unexpected answer");
    return { response: body, port };
  }

  /** Which lists are on in Clew's Settings (the extension stops for one that is off). */
  async lists(pairing: Pairing): Promise<{ response: ListsResponse; port: number }> {
    const { body, port } = await this.send(pairing, "/v1/lists");
    if (!isListsResponse(body)) throw new GatewayError("badAnswer", "unexpected answer");
    return { response: body, port };
  }

  private post(pairing: Pairing, path: string, request: unknown): Promise<{ body: unknown; port: number }> {
    return this.send(pairing, path, request);
  }

  /** GET without a body, POST with one; always with the token, to a Clew that proved itself. */
  private async send(pairing: Pairing, path: string, request?: unknown): Promise<{ body: unknown; port: number }> {
    const port = await this.find(pairing);
    const auth = { Authorization: `Bearer ${pairing.token}` };
    const r = await this.fetchFn(`http://127.0.0.1:${port}${path}`, {
      ...NO_REDIRECTS,
      ...(request === undefined
        ? { method: "GET", headers: auth }
        : { method: "POST", headers: { "Content-Type": "application/json", ...auth }, body: JSON.stringify(request) }),
    });
    const body: unknown = await r.json().catch(() => undefined);
    if (r.status === 401) throw new GatewayError("revoked", "Clew doesn't know this browser anymore", 401);
    // The user turned this list off in Clew's Settings.
    if (r.status === 409) throw new GatewayError("turnedOff", "list turned off in Clew", 409);
    if (!r.ok) throw new GatewayError("refused", isFailure(body) ? body.error : `HTTP ${r.status}`, r.status);
    return { body, port };
  }
}
