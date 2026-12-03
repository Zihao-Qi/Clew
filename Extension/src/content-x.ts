// Runs on x.com. Two jobs, both light:
// - On the Bookmarks page, it reads the rows as you scroll (X keeps only the rows near
//   the screen) and sends the scan once the page settles.
// - Anywhere on x.com, a click on a post's bookmark button is sent at once: one click
//   listener, idle until you click.

import { ListGate, chromeListStorage } from "./lists";
import { BookmarkScan, applyClick, bookmarkClick, endRow, isBookmarks, readWindow } from "./x";

const SETTLE_MS = 1500;
const LOOK_MS = 250;
/** The end of the list must stay on screen, unchanged, this long (SPEC 2026-11-13). */
const END_STILL_MS = 3000;
/** ...and be seen this soon after the page loaded, so an old tab never says "whole". */
const VISIT_MS = 10 * 60_000;
const postBy = (handle: string) => chrome.i18n.getMessage("postBy", [handle]) || `Post by ${handle}`;

let scan: BookmarkScan | undefined;
let page = "";
let lookTimer: ReturnType<typeof setTimeout> | undefined;
/** When the route change to `routeHref` was first noticed (see look). */
let routeAt: number | undefined;
let routeHref: string | undefined;
let sendTimer: ReturnType<typeof setTimeout> | undefined;
let endTimer: ReturnType<typeof setTimeout> | undefined;
/** When this visit to Bookmarks began. */
let visitStart = 0;
/** When this page was loaded or routed to: its scans' `pageLoadedAt`. */
let pageAt = 0;
/** Since when the end has been on screen, and what the page held then. */
let endSince: number | undefined;
let endKey = "";

/** After the extension is reloaded, this copy in an open tab is cut off; it goes quiet. */
function orphaned(): boolean {
  return !chrome.runtime?.id;
}

function stop(): void {
  clearTimeout(lookTimer);
  clearTimeout(sendTimer);
  clearTimeout(endTimer);
  observer.disconnect();
  document.removeEventListener("click", onClick, true);
  removeEventListener("scroll", look);
}

/** What the page holds now, so a change during the 3 seconds restarts the wait. */
function pageKey(current: BookmarkScan): string {
  return `${document.querySelectorAll('[data-testid="cellInnerDiv"]').length}:${current.size}`;
}

/** The end of the list is on screen now, with a whole scan behind it. */
function endInView(current: BookmarkScan): boolean {
  if (!current.whole || Date.now() - visitStart > VISIT_MS) return false;
  const row = endRow(document, postBy);
  if (!row) return false;
  const box = row.getBoundingClientRect();
  return box.top < innerHeight && box.bottom > 0;
}

/** The end has been on screen, unchanged, for END_STILL_MS: checked again right now. */
function endHeld(current: BookmarkScan): boolean {
  return endSince !== undefined && Date.now() - endSince >= END_STILL_MS && endInView(current)
    && pageKey(current) === endKey;
}

function sendNow(current: BookmarkScan): void {
  send({ type: "xBookmarks", scan: current.request(endHeld(current)) });
}

function send(message: unknown): void {
  try {
    chrome.runtime.sendMessage(message).catch(() => {});
  } catch {
    stop();
  }
}

/** Reads the rows now on the page into the scan (at most every LOOK_MS), and sends the
 * scan once the page has been still for SETTLE_MS. */
function look(): void {
  // When the route changed, noted at once (the timer below may run a second late in a
  // background tab): a bookmark click after it is one this page may not show (Gemini
  // review 2026-12-02). The first route is the document's own load.
  if (location.href !== page && location.href !== routeHref) {
    routeAt = page === "" && routeHref === undefined ? Math.floor(performance.timeOrigin) : Date.now();
    routeHref = location.href;
  }
  if (lookTimer !== undefined) return;
  lookTimer = setTimeout(() => {
    lookTimer = undefined;
    if (orphaned()) return stop();
    // Which page this is, and since when, is followed even while off (only the address),
    // so turning X bookmarks on again dates the page rightly (Gemini review).
    if (location.href !== page) {
      page = location.href;
      // A new visit to Bookmarks starts a new scan, from the top.
      pageAt = routeHref === page ? routeAt ?? Date.now() : Date.now();
      scan = gate.on && isBookmarks(page) ? new BookmarkScan(pageAt) : undefined;
      // From when the page was opened, not when it was first looked at: a tab opened
      // while off and turned on later is an old visit (Gemini review).
      visitStart = pageAt;
      endSince = undefined;
    }
    // Always cleared: a route left and returned to before this ran must not leave its
    // time for a later visit (Gemini review).
    routeAt = undefined;
    routeHref = undefined;
    // X bookmarks turned off in Clew: Bookmarks is not read (SPEC 2026-12-02).
    if (!gate.on || !scan) return;
    scan.add(readWindow(document, postBy));
    const current = scan;
    // The end of the list: it must stay on screen and unchanged for END_STILL_MS, then
    // the scan is sent again as the whole list.
    if (endInView(current)) {
      const key = pageKey(current);
      if (endSince === undefined || key !== endKey) {
        endSince = Date.now();
        endKey = key;
        clearTimeout(endTimer);
        endTimer = setTimeout(() => {
          if (!orphaned() && scan === current && endHeld(current)) sendNow(current);
        }, END_STILL_MS + 50);
      }
    } else {
      endSince = undefined;
      clearTimeout(endTimer);
    }
    clearTimeout(sendTimer);
    sendTimer = setTimeout(() => sendNow(current), SETTLE_MS);
  }, LOOK_MS);
}

function onClick(event: MouseEvent): void {
  if (orphaned()) return stop();
  // Off: a bookmark click is not read either.
  if (!gate.on || !(event.target instanceof Element)) return;
  const click = bookmarkClick(event.target, postBy);
  if (!click) return;
  applyClick(scan, click);
  send({ type: "bookmark", click });
}

const observer = new MutationObserver(look);
observer.observe(document.body, { childList: true, subtree: true });
document.addEventListener("click", onClick, true);
// Scrolling away from the end (or back to it) is seen even when no row changes.
addEventListener("scroll", look, { passive: true });
// Starts once the stored switch is read. Turned off, the visit is dropped; turned on
// again, Bookmarks is read as a new visit (from the top, as the gap rule needs).
// Turned off, the scan is dropped; turned on again on the same page, a new scan starts
// with the page's own load time and visit (Gemini review: not the tab's first load, and
// an old tab's visit is not made new), and reads from the top only if it is at the top.
const gate = new ListGate("extension.x", chromeListStorage(), (on) => {
  if (on) {
    // The page as last followed; a navigation not yet seen is a new page in look().
    if (isBookmarks(page) && location.href === page) scan = new BookmarkScan(pageAt);
    return look();
  }
  scan = undefined;
  endSince = undefined;
  clearTimeout(sendTimer);
  clearTimeout(endTimer);
});
// The page is followed from the start, on or off (only its address while off).
look();
