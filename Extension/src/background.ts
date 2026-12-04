// Service worker: the only part that talks to Clew. The content scripts send scans and
// bookmark clicks here; the popup pairs and reads the status.

import type { ArticleRequest, ArticleSaved, BookmarkRequest, ChromeArticle, ImportRequest, ListSource } from "./contract";
import { Gateway, GatewayError, type Pairing } from "./gateway";
import { LISTS_KEY, refreshLists as refresh, withOff } from "./lists";
import { saveIfOn } from "./articles";
import type { ArticleMatch } from "./content-article";
import { articleFor, emptyState, isOwnSite, mergeReading, pruneReading, toSend, trackedOrigins, type Reading, type ReadState } from "./reading";
import { siteOf, siteOrigins } from "./address";
import { isPlace, type Place } from "./resume";

/** The saved articles, as Clew last listed them, and what was read of them. */
const ARTICLES_KEY = "savedArticles";
const READING_KEY = "reading";

export interface Status {
  at: number;
  ok: boolean;
  /** The list the last import or click was for. */
  source?: ListSource;
  /** "unreachable" → "Open Clew"; "revoked" → pair again; "turnedOff" → Clew's Settings. */
  problem?: "unreachable" | "revoked" | "turnedOff" | "refused" | "badAnswer";
  added?: number;
  letGo?: number;
  listCount?: number;
  needsUpdate?: boolean;
}

export type Message =
  | { type: "watchLater"; scan: ImportRequest }
  | { type: "xBookmarks"; scan: ImportRequest }
  | { type: "bookmark"; click: BookmarkRequest }
  | { type: "pair"; code: string }
  | { type: "forget" }
  | { type: "status" }
  | { type: "lists" }
  | { type: "saveArticle"; article: ArticleRequest }
  | { type: "articleFor"; keys: string[] }
  | { type: "articleRead"; ref: string; round: number; state: ReadState; weights: number[]; fraction: number; place?: Place }
  | { type: "trackNow"; tabId: number };

/** What saving the page did, or why it did not. */
export type SaveAnswer = { ok: true; saved: ArticleSaved } | { ok: false; problem: Status["problem"] | "unpaired" };

export type StatusAnswer = { paired: boolean; status?: Status; listsOff?: ListSource[] };

const gateway = new Gateway((url, init) => fetch(url, init));

async function load(): Promise<{
  pairing?: Pairing;
  status?: Status;
  lastScan?: string;
  lastScanAt?: number;
  listsOff?: ListSource[];
  savedArticles?: ChromeArticle[];
  reading?: Record<string, Reading>;
}> {
  return (await chrome.storage.local.get(["pairing", "status", "lastScan", "lastScanAt", LISTS_KEY, ARTICLES_KEY, READING_KEY])) as never;
}

// MARK: Reading articles (SPEC "Articles": Progress, Read by reading, What stays in Chrome)

/** Changes to what is kept about reading happen one at a time: two tabs, the minute's
 * check and Clew's answers never write over each other (Gemini review). */
let keeping: Promise<unknown> = Promise.resolve();
function oneAtATime<T>(change: () => Promise<T>): Promise<T> {
  const next = keeping.then(change, change);
  keeping = next.catch(() => {});
  return next;
}

/** Asks Clew for the saved articles (and drops what was read of ones gone or in an
 * earlier round), then sends what Clew does not have yet. Nothing while Articles is off. */
let asked = 0;
async function refreshArticles(): Promise<void> {
  const { pairing, listsOff } = await load();
  if (!pairing || listsOff?.includes("extension.articles")) return;
  const question = ++asked;
  let articles: ChromeArticle[];
  try {
    articles = (await gateway.savedArticles(pairing)).response.articles;
  } catch (e) {
    if (e instanceof GatewayError && e.kind === "turnedOff") await noteTurnedOff("extension.articles");
    return;
  }
  await oneAtATime(async () => {
    const { reading, savedArticles, pairing: now, listsOff: off } = await load();
    // Only the latest answer, and not after unpairing or turning Articles off meanwhile
    // (an older list would drop a newer round's reading: Gemini review).
    if (question !== asked || now?.token !== pairing.token || off?.includes("extension.articles")) return;
    const update: Record<string, unknown> = { [READING_KEY]: pruneReading(reading ?? {}, articles) };
    // Only a real change wakes the pages (their clocks keep going otherwise).
    if (JSON.stringify(savedArticles) !== JSON.stringify(articles)) update[ARTICLES_KEY] = articles;
    await chrome.storage.local.set(update);
  });
  await sendReading();
}

/** Sends the reading Clew has not taken yet; kept for later when Clew is not there. */
let sending = false;
async function sendReading(): Promise<void> {
  if (sending) return;
  sending = true;
  try {
    const { pairing, listsOff, reading } = await load();
    if (!pairing || listsOff?.includes("extension.articles")) return;
    let refresh = false;
    for (const [ref, r] of toSend(reading ?? {})) {
      let result: string;
      try {
        ({ result } = (await gateway.articleProgress(pairing, { ref, round: r.round, fraction: r.fraction })).response);
      } catch (e) {
        if (e instanceof GatewayError && e.kind === "turnedOff") await noteTurnedOff("extension.articles");
        return; // Clew is not there: kept, and sent with the next minute's check
      }
      await oneAtATime(async () => {
        const now = (await load()).reading ?? {};
        const kept = now[ref];
        // Only the round this answer is about (a newer one may have started meanwhile).
        if (!kept || kept.round !== r.round) return;
        if (result === "stale" || result === "gone") delete now[ref];
        else now[ref] = { ...kept, sent: Math.max(kept.sent ?? 0, r.fraction) };
        await chrome.storage.local.set({ [READING_KEY]: now });
      });
      if (result !== "counted") refresh = true;
    }
    // Read (or gone) in Clew: the list again, so its pages stop counting.
    if (refresh) await refreshArticlesList();
  } finally {
    sending = false;
  }
}

async function refreshArticlesList(): Promise<void> {
  const { pairing } = await load();
  if (!pairing) return;
  const question = ++asked;
  try {
    const articles = (await gateway.savedArticles(pairing)).response.articles;
    await oneAtATime(async () => {
      const { pairing: now, listsOff } = await load();
      if (question !== asked || now?.token !== pairing.token || listsOff?.includes("extension.articles")) return;
      await chrome.storage.local.set({ [ARTICLES_KEY]: articles });
    });
  } catch {
    // The next minute's check
  }
}

/** A page asking whether it is a saved, unread article: by its keys, matched here. */
async function matchArticle(keys: string[]): Promise<ArticleMatch | undefined> {
  const { savedArticles, reading, listsOff } = await load();
  if (listsOff?.includes("extension.articles")) return undefined;
  const article = articleFor(keys, savedArticles ?? []);
  if (!article) return undefined;
  const kept = reading?.[article.ref];
  if (kept?.round !== article.round) return { ref: article.ref, round: article.round, state: emptyState() };
  return { ref: article.ref, round: article.round, state: kept.state, ...(kept.place ? { place: kept.place } : {}) };
}

async function noteReading(ref: string, round: number, state: ReadState, weights: number[], fraction: number, place?: Place): Promise<void> {
  const kept = await oneAtATime(async () => {
    const { reading, savedArticles, listsOff } = await load();
    // Only for an article still saved, in its current round, while Articles is on.
    if (listsOff?.includes("extension.articles")) return false;
    if (!savedArticles?.some((a) => a.ref === ref && a.round === round && !a.read)) return false;
    const all = reading ?? {};
    all[ref] = mergeReading(all[ref], { round, state, weights, fraction, ...(isPlace(place) ? { place } : {}) });
    await chrome.storage.local.set({ [READING_KEY]: all });
    return true;
  });
  if (kept) await sendReading();
}

/** The page script runs on the sites the user allowed, and nowhere else; one change at
 * a time (two at once would register it twice: Gemini review). */
let tracking: Promise<unknown> = Promise.resolve();
function syncTracking(): Promise<unknown> {
  tracking = tracking.then(registerTracking, registerTracking);
  return tracking;
}
async function registerTracking(): Promise<void> {
  const { origins = [] } = await chrome.permissions.getAll();
  const sites = trackedOrigins(origins);
  const registered = await chrome.scripting.getRegisteredContentScripts({ ids: ["articles"] });
  if (registered.length) await chrome.scripting.unregisterContentScripts({ ids: ["articles"] });
  if (sites.length) {
    await chrome.scripting.registerContentScripts([
      { id: "articles", matches: sites, js: ["content-article.js"], runAt: "document_idle", persistAcrossSessions: true },
    ]);
  }
}
chrome.permissions.onAdded.addListener(() => void syncTracking());
chrome.permissions.onRemoved.addListener(() => void syncTracking());

/** Asks Clew which lists are on and keeps the answer for the content scripts (SPEC
 * "Collections", 2026-12-02; see lists.ts). */
/** Where Clew answered, kept for next time, unless it was unpaired meanwhile (a reply
 * after Unpair brought the pairing back: Gemini review). */
function keepPort(pairing: Pairing, port: number, more: Record<string, unknown> = {}): Promise<void> {
  return oneAtATime(async () => {
    if ((await load()).pairing?.token !== pairing.token) return;
    await chrome.storage.local.set({ pairing: { ...pairing, port }, ...more });
  });
}

/** Bumped by each list check and when Clew refuses something because a list is off: a
 * list answer asked for before either is older than it, and is dropped (Gemini review). */
let offNoted = 0;

function refreshLists(): Promise<void> {
  // Each check takes its own number: only the latest one's answer is kept (Gemini review).
  const noted = ++offNoted;
  return refresh({
    pairing: async () => (await load()).pairing,
    lists: (pairing) => gateway.lists(pairing),
    // In order with the rest of what is kept: not after unpairing, nor over a newer "off".
    store: (off) =>
      oneAtATime(async () => {
        if (noted !== offNoted || !(await load()).pairing) return;
        await chrome.storage.local.set({ [LISTS_KEY]: off });
      }),
  });
}

/** Clew refused an import because the list is off: stop for it now, not at the next check. */
async function noteTurnedOff(source: ListSource): Promise<void> {
  offNoted++;
  await oneAtATime(async () => {
    const { listsOff, pairing } = await load();
    if (!pairing) return;
    await chrome.storage.local.set({ [LISTS_KEY]: withOff(listsOff, source) });
  });
}

// Once a minute while Chrome is open: a switch changed in Clew reaches the extension
// within a minute, either way. Made once (the service worker starts again often; making
// it each time would restart its minute), and asked at once when Chrome starts.
void chrome.alarms.get("lists").then(async (alarm) => {
  if (!alarm) await chrome.alarms.create("lists", { periodInMinutes: 1 });
});
chrome.alarms.onAlarm.addListener((alarm) => {
  if (alarm.name === "lists") void refreshLists().then(refreshArticles);
});
chrome.runtime.onStartup.addListener(() => void refreshLists().then(refreshArticles));
chrome.runtime.onInstalled.addListener(() => {
  void refreshLists().then(refreshArticles);
  void syncTracking();
});

/** The same scan again within a minute is not sent twice (the list re-renders often). */
const RESEND_AFTER_MS = 60_000;

async function sendScan(scan: ImportRequest): Promise<Status | undefined> {
  const { pairing, lastScan, lastScanAt } = await load();
  if (!pairing) return undefined;
  const key = JSON.stringify(scan);
  if (key === lastScan && Date.now() - (lastScanAt ?? 0) < RESEND_AFTER_MS) return undefined;
  let status: Status;
  try {
    const { response, port } = await gateway.importList(pairing, scan);
    status = {
      at: Date.now(),
      ok: true,
      source: scan.source,
      added: response.result.added,
      letGo: response.result.letGo,
      listCount: response.listCount,
      needsUpdate: response.needsUpdate,
    };
    await keepPort(pairing, port, { lastScan: key, lastScanAt: Date.now() });
  } catch (e) {
    const problem = e instanceof GatewayError ? e.kind : "unreachable";
    status = { at: Date.now(), ok: false, source: scan.source, problem };
    if (problem === "turnedOff") await noteTurnedOff(scan.source);
  }
  await chrome.storage.local.set({ status });
  return status;
}

/** A bookmark click is sent at once; it is never deduplicated like scans. */
async function sendBookmark(click: BookmarkRequest): Promise<Status | undefined> {
  const { pairing } = await load();
  if (!pairing) return undefined;
  let status: Status;
  try {
    const { response, port } = await gateway.bookmark(pairing, click);
    status = { at: Date.now(), ok: true, source: click.source, added: response.result.added, listCount: response.listCount };
    await keepPort(pairing, port);
  } catch (e) {
    status = { at: Date.now(), ok: false, source: click.source, problem: e instanceof GatewayError ? e.kind : "unreachable" };
    if (status.problem === "turnedOff") await noteTurnedOff(click.source);
  }
  await chrome.storage.local.set({ status });
  return status;
}

/** Saves a page to Articles (SPEC "Articles"): only when the user pressed Save. */
async function saveArticle(article: ArticleRequest): Promise<SaveAnswer> {
  const { pairing, listsOff } = await load();
  if (!pairing) return { ok: false, problem: "unpaired" };
  return saveIfOn(listsOff, async () => {
    try {
      const { response } = await gateway.saveArticle(pairing, article);
      await refreshArticles(); // its page can count at once
      return { ok: true, saved: response.saved };
    } catch (e) {
      const problem = e instanceof GatewayError ? e.kind : "unreachable";
      if (problem === "turnedOff") await noteTurnedOff("extension.articles");
      return { ok: false, problem };
    }
  });
}

async function handle(message: Message): Promise<unknown> {
  switch (message.type) {
    case "watchLater":
    case "xBookmarks":
      return sendScan(message.scan);
    case "bookmark":
      return sendBookmark(message.click);
    case "pair": {
      try {
        const pairing = await gateway.pair(message.code, "Chrome");
        await chrome.storage.local.set({ pairing });
        await chrome.storage.local.remove(["status", "lastScan", "lastScanAt"]);
        await refreshLists();
        return { ok: true };
      } catch (e) {
        if (e instanceof GatewayError && e.kind === "refused") return { ok: false, problem: "code", status: e.status };
        return { ok: false, problem: e instanceof GatewayError ? e.kind : "unreachable" };
      }
    }
    case "forget":
      await oneAtATime(() => chrome.storage.local.clear());
      return { ok: true };
    case "status": {
      const { pairing, status, listsOff } = await load();
      return { paired: !!pairing, status, listsOff } satisfies StatusAnswer;
    }
    case "lists":
      await refreshLists();
      await refreshArticles();
      return { ok: true };
    case "saveArticle":
      return saveArticle(message.article);
    case "articleFor":
      return matchArticle(message.keys);
    case "articleRead":
      await noteReading(message.ref, message.round, message.state, message.weights, message.fraction, message.place);
      return { ok: true };
    case "trackNow": {
      // Just allowed from the popup: count on this page now, without loading it again;
      // only if the tab is still on that site (it may have moved on: Gemini review).
      await syncTracking();
      const tab = await chrome.tabs.get(message.tabId).catch(() => undefined);
      const site = tab?.url ? siteOf(tab.url) : undefined;
      if (!site || isOwnSite(site) || !(await chrome.permissions.contains({ origins: siteOrigins(site) }))) return { ok: false };
      await chrome.scripting.executeScript({ target: { tabId: message.tabId }, files: ["content-article.js"] }).catch(() => {});
      return { ok: true };
    }
  }
}

chrome.runtime.onMessage.addListener((message: Message, sender, reply) => {
  // Only this extension's own pages and content scripts.
  if (sender.id !== chrome.runtime.id) return false;
  handle(message).then(reply, () => reply(undefined));
  return true; // answers asynchronously
});
