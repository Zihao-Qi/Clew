// Service worker: the only part that talks to Clew. The content scripts send scans and
// bookmark clicks here; the popup pairs and reads the status.

import type { ArticleRequest, ArticleSaved, BookmarkRequest, ImportRequest, ListSource } from "./contract";
import { Gateway, GatewayError, type Pairing } from "./gateway";
import { LISTS_KEY, refreshLists as refresh, withOff } from "./lists";
import { saveIfOn } from "./articles";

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
  | { type: "saveArticle"; article: ArticleRequest };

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
}> {
  return (await chrome.storage.local.get(["pairing", "status", "lastScan", "lastScanAt", LISTS_KEY])) as never;
}

/** Asks Clew which lists are on and keeps the answer for the content scripts (SPEC
 * "Collections", 2026-12-02; see lists.ts). */
function refreshLists(): Promise<void> {
  return refresh({
    pairing: async () => (await load()).pairing,
    lists: (pairing) => gateway.lists(pairing),
    store: (off) => chrome.storage.local.set({ [LISTS_KEY]: off }),
  });
}

/** Clew refused an import because the list is off: stop for it now, not at the next check. */
async function noteTurnedOff(source: ListSource): Promise<void> {
  const { listsOff } = await load();
  await chrome.storage.local.set({ [LISTS_KEY]: withOff(listsOff, source) });
}

// Once a minute while Chrome is open: a switch changed in Clew reaches the extension
// within a minute, either way. Made once (the service worker starts again often; making
// it each time would restart its minute), and asked at once when Chrome starts.
void chrome.alarms.get("lists").then(async (alarm) => {
  if (!alarm) await chrome.alarms.create("lists", { periodInMinutes: 1 });
});
chrome.alarms.onAlarm.addListener((alarm) => {
  if (alarm.name === "lists") void refreshLists();
});
chrome.runtime.onStartup.addListener(() => void refreshLists());
chrome.runtime.onInstalled.addListener(() => void refreshLists());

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
    await chrome.storage.local.set({ pairing: { ...pairing, port }, lastScan: key, lastScanAt: Date.now() });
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
    await chrome.storage.local.set({ pairing: { ...pairing, port } });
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
      await chrome.storage.local.clear();
      return { ok: true };
    case "status": {
      const { pairing, status, listsOff } = await load();
      return { paired: !!pairing, status, listsOff } satisfies StatusAnswer;
    }
    case "lists":
      await refreshLists();
      return { ok: true };
    case "saveArticle":
      return saveArticle(message.article);
  }
}

chrome.runtime.onMessage.addListener((message: Message, sender, reply) => {
  // Only this extension's own pages and content scripts.
  if (sender.id !== chrome.runtime.id) return false;
  handle(message).then(reply, () => reply(undefined));
  return true; // answers asynchronously
});
