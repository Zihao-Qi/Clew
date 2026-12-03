// Saving the page in front to Articles (SPEC "Articles", 2026-12-02). The popup reads a
// few facts from the page (readPage runs in the tab), and pageToSave decides what is
// sent; Clew applies the address rules again itself.

import type { SaveAnswer } from "./background";
import type { ArticleRequest, ListSource } from "./contract";

/** What the popup knows about the tab, and what readPage could read from it. */
export interface PageInfo {
  /** The tab's address and title, from Chrome. */
  url: string;
  tabTitle: string;
  /** From the page; absent when it could not be read (Chrome's PDF viewer, a page
   * Chrome keeps scripts out of). */
  page?: PageFacts;
}

export interface PageFacts {
  ogTitle?: string;
  canonical?: string;
  /** The address the document was loaded at: another one now means its address changed
   * without loading again, so its canonical and og:title may be the last page's. */
  loadedAt?: string;
  contentType?: string;
}

/** Runs in the tab (chrome.scripting): self-contained, reads only these four facts. */
export function readPage(): PageFacts {
  const meta = document.querySelector<HTMLMetaElement>('meta[property="og:title"]');
  const link = document.querySelector<HTMLLinkElement>('link[rel~="canonical"]');
  const nav = performance.getEntriesByType("navigation")[0] as PerformanceNavigationTiming | undefined;
  return { ogTitle: meta?.content, canonical: link?.href, loadedAt: nav?.name, contentType: document.contentType };
}

const withoutPlace = (address: string) => address.split("#")[0];

/** Only http and https pages can be saved. */
export function isSaveable(url: string | undefined): boolean {
  return !!url && /^https?:\/\//i.test(url);
}

/** What to send for the tab, or nothing for a page that cannot be saved. */
export function pageToSave(info: PageInfo): ArticleRequest | undefined {
  if (!isSaveable(info.url)) return undefined;
  const facts = info.page;
  // A page whose address changed in place: its own address and tab title only.
  const loadedHere = facts?.loadedAt === undefined || withoutPlace(facts.loadedAt) === withoutPlace(info.url);
  const trusted = facts && loadedHere ? facts : undefined;
  const pdf = facts ? facts.contentType === "application/pdf" : /\.pdf$/i.test(new URL(info.url).pathname);
  const title = (pdf ? fileName(info.url) : trusted?.ogTitle?.trim()) || info.tabTitle.trim() || info.url;
  const canonical = pdf ? undefined : trusted?.canonical || undefined;
  return canonical ? { address: info.url, canonical, title } : { address: info.url, title };
}

/** A PDF is saved by its file name. */
function fileName(url: string): string {
  const last = new URL(url).pathname.split("/").filter(Boolean).pop() ?? "";
  try {
    return decodeURIComponent(last);
  } catch {
    return last;
  }
}

/** The popup's line after Save: what Clew did, or why nothing was saved. Empty when the
 * line about lists that are off already says it. */
export function saveMessageKey(answer: SaveAnswer | undefined): string {
  if (!answer) return "saveFailed";
  if (answer.ok) {
    return { added: "savedToClew", restored: "savedToClew", already: "alreadyInClew", alreadyRead: "alreadyRead" }[answer.saved];
  }
  if (answer.problem === "unreachable") return "statusOpenClew";
  if (answer.problem === "revoked" || answer.problem === "unpaired") return "statusRevoked";
  if (answer.problem === "turnedOff") return "";
  return "saveFailed";
}

/** Sends the page unless Articles is off as last heard: a popup opened just before the
 * switch reached it must not save (Gemini review). */
export function saveIfOn(
  listsOff: ListSource[] | undefined,
  send: () => Promise<SaveAnswer>,
): Promise<SaveAnswer> {
  if (listsOff?.includes("extension.articles")) return Promise.resolve({ ok: false, problem: "turnedOff" });
  return send();
}
