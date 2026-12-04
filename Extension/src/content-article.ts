// Counts reading on a saved article (SPEC "Articles": Progress, Read by reading). Runs
// only on sites the user allowed ("Track reading on …"). It asks the background whether
// this page is a saved, unread article, matched in Chrome by its keys; on any other page
// it does nothing, and Clew never hears of it.

import { articleKey } from "./address";
import type { ReadState } from "./reading";
import { partSize, ReadingClock, type PartView } from "./reading";
import { textParts, textRoot } from "./page-text";
import { movedFrom, NEAR, placeOf, readerMoved, scrollFor, shouldResume, type PartBox, type Place } from "./resume";

declare global {
  interface Window {
    __clewReading?: boolean;
  }
}

/** What the background answers for a saved, unread article. */
export interface ArticleMatch {
  ref: string;
  round: number;
  state: ReadState;
  /** Where the window's top last was. */
  place?: Place;
}

const TICK_MS = 500;
const RESUME_WAIT_MS = 10_000;
const NOTE_SHOWN_MS = 6_000;
const SELF_SCROLL_MS = 1_000;
const REPORT_EVERY_MS = 5_000;
const MEASURE_EVERY_MS = 5_000;

const loadedAt = location.href.split("#")[0];

/** The keys this page is matched by: its address, and its canonical one while it is
 * still the page that loaded (one whose address changed in place may show the last
 * page's), on the same site and not the home page. */
function pageKeys(): string[] {
  const own = articleKey(location.href);
  if (!own) return [];
  const keys = [own];
  const canonical = document.querySelector<HTMLLinkElement>('link[rel~="canonical"]')?.href;
  const key = canonical && location.href.split("#")[0] === loadedAt ? articleKey(canonical) : undefined;
  const site = (k: string) => k.split(/[/:?]/)[0];
  if (key && key !== own && site(key) === site(own) && /[/?]/.test(key)) keys.push(key);
  return keys;
}

class Session {
  private clock?: ReadingClock;
  private parts: Element[] = [];
  private last = performance.now();
  private lastReport = 0;
  private lastMeasure = 0;
  private changed = false;
  private readonly timer: number;
  private place?: Place;
  /** The place is kept only once going back to the last one is over (else the page's
   * top, before it moved, would replace it). */
  private placeOpen = false;

  /** The address this page was counted at. */
  private readonly at = location.href.split("#")[0];

  constructor(private readonly match: ArticleMatch) {
    this.place = match.place;
    this.measure();
    this.timer = window.setInterval(() => this.tick(), TICK_MS);
  }

  /** The text again, for text that loads late: parts added after the ones counted keep
   * their places. Text replaced in place (a page that changed without loading) is
   * counted afresh from what was kept (Gemini review). */
  private measure(): void {
    this.lastMeasure = performance.now();
    const root = textRoot(document);
    const parts = root ? textParts(root) : [];
    const same = parts.length === this.parts.length && parts.every((el, i) => el === this.parts[i]);
    if (same && this.clock) return;
    const grown = parts.length > this.parts.length && this.parts.every((el, i) => el === parts[i]);
    this.parts = parts;
    const sizes = parts.map((el) => partSize(el.textContent ?? ""));
    if (this.clock && grown) this.clock.resize(sizes);
    else this.clock = new ReadingClock(sizes, this.match.state);
  }

  private tick(): void {
    const now = performance.now();
    const dt = now - this.last;
    this.last = now;
    // Another page in its place, not yet noticed: neither its reading nor its place is
    // this article's (its text may be gone: Gemini review).
    if (location.href.split("#")[0] !== this.at) return;
    if (now - this.lastMeasure > MEASURE_EVERY_MS) this.measure();
    if (!this.clock) return;
    const windowHeight = window.innerHeight;
    const views: PartView[] = this.parts.map((el) => {
      const rect = el.getBoundingClientRect();
      const shown = Math.max(0, Math.min(rect.bottom, windowHeight) - Math.max(rect.top, 0));
      return { height: rect.height, shown, reach: Math.min(rect.bottom, windowHeight) - rect.top, from: Math.max(0, -rect.top) };
    });
    // The tab is shown and its window is the one in front.
    const inFront = document.visibilityState === "visible" && document.hasFocus();
    if (this.clock.tick(dt, views, windowHeight, inFront)) this.changed = true;
    // Only once the reader scrolled, clicked or typed here: the top of a page just opened
    // (or one a page scrolled itself) never replaces the place to go back to (Gemini review).
    if (this.placeOpen && inFront && input) {
      const place = placeOf(this.parts.map((el) => boxOf(el)));
      if (movedFrom(this.place, place)) {
        this.place = place;
        this.changed = true;
      }
    }
    if (this.changed && now - this.lastReport > REPORT_EVERY_MS) this.report();
  }

  /** Sends what was read to the background, which keeps it and passes it to Clew. */
  report(): void {
    if (!this.clock || !this.changed) return;
    this.changed = false;
    this.lastReport = performance.now();
    const { ref, round } = this.match;
    const clock = this.clock;
    void chrome.runtime
      .sendMessage({
        type: "articleRead",
        ref,
        round,
        state: clock.state(),
        weights: clock.weights(),
        fraction: clock.fraction(),
        ...(this.place ? { place: this.place } : {}),
      })
      .catch(() => {
        this.changed = true; // sent again with the next report
      });
  }

  stop(): void {
    this.report();
    window.clearInterval(this.timer);
  }

  /** Going back to the last place is over: from now on the place is where the window is. */
  openPlace(): void {
    this.measure(); // the text that loaded while waiting
    this.placeOpen = true;
  }

  /** The same article, in the same reading round. */
  isFor(match: ArticleMatch): boolean {
    return match.ref === this.match.ref && match.round === this.match.round;
  }
}

function boxOf(el: Element): PartBox {
  const rect = el.getBoundingClientRect();
  return { top: rect.top, height: rect.height };
}

/** Since this page was opened (or its address changed in place): the reader scrolled,
 * clicked or typed; and where the window was last put. */
let input = false;
let putAt = 0;
/** When this page was opened, or another took its place: a page scrolls itself then. */
let openedAt = performance.now();
const moved = () => readerMoved(input, window.scrollY, putAt);

/** Back where the reading stopped, once the page has grown that far (text that loads
 * late: up to 10 seconds); never once the reader went somewhere, nor once this page is
 * no longer counted (`alive`). Pictures above that load late are Chrome's to follow
 * (scroll anchoring keeps the text in place). */
async function resume(place: Place, alive: () => boolean): Promise<void> {
  const target = () => {
    const root = textRoot(document);
    const boxes = root ? textParts(root).map(boxOf) : [];
    const maxScroll = document.documentElement.scrollHeight - window.innerHeight;
    return scrollFor(place, boxes, window.scrollY, maxScroll);
  };
  const until = performance.now() + RESUME_WAIT_MS;
  for (;;) {
    if (!alive() || moved() || performance.now() > until) return;
    const y = target();
    if (y !== undefined) {
      if (y - window.scrollY <= NEAR) return;
      putAt = y;
      window.scrollTo({ top: y, behavior: "instant" });
      showNote();
      return;
    }
    await new Promise((done) => setTimeout(done, 250));
  }
}

const say = (key: string, fallback: string) => chrome.i18n.getMessage(key) || fallback;

/** "Back where you left off · Start over", at the top for a few seconds. In its own
 * shadow root, so the page's styles neither change it nor are changed. */
function showNote(): void {
  const host = document.createElement("div");
  host.style.cssText = "all: initial; position: fixed; top: 12px; left: 0; right: 0; z-index: 2147483647; display: flex; justify-content: center; pointer-events: none;";
  const shadow = host.attachShadow({ mode: "closed" });
  const style = document.createElement("style");
  style.textContent = `
    .note { pointer-events: auto; font: 13px/1.4 -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif;
      color: #1d1d1f; background: rgba(255,255,255,0.96); border: 1px solid rgba(0,0,0,0.12);
      border-radius: 999px; padding: 6px 14px; box-shadow: 0 2px 10px rgba(0,0,0,0.12);
      transition: opacity 0.3s; }
    button { all: unset; cursor: pointer; color: #0a66d8; }
    button:hover, button:focus-visible { text-decoration: underline; }
    @media (prefers-color-scheme: dark) {
      .note { color: #f5f5f7; background: rgba(40,40,42,0.96); border-color: rgba(255,255,255,0.16); }
      button { color: #4ea1ff; }
    }`;
  const note = document.createElement("div");
  note.className = "note";
  note.setAttribute("role", "status");
  const back = document.createElement("span");
  back.textContent = `${say("resumedHere", "Back where you left off")} · `;
  const over = document.createElement("button");
  over.type = "button";
  over.textContent = say("startOver", "Start over");
  over.setAttribute("aria-label", say("startOverLabel", "Start over from the top of the article"));
  const close = () => host.remove();
  over.addEventListener("click", () => {
    // Back to the top; what was read stays read.
    putAt = 0;
    window.scrollTo({ top: 0, behavior: "instant" });
    close();
  });
  note.append(back, over);
  shadow.append(style, note);
  document.documentElement.append(host);
  window.setTimeout(() => {
    note.style.opacity = "0";
    window.setTimeout(close, 300);
  }, NOTE_SHOWN_MS);
}

let session: Session | undefined;
/** The address that has had its chance to resume: once per page opened. */
let resumedAt: string | undefined;
let address = location.href.split("#")[0];

let asked = 0;

/** Starts counting when this page is a saved, unread article, and stops when it no
 * longer is (read, deleted, "Not read", Articles off); an unchanged answer leaves the
 * count going. Only the latest question's answer is used (Gemini review). */
async function look(): Promise<void> {
  const question = ++asked;
  const here = location.href.split("#")[0]; // the page asked about (it may move on meanwhile)
  const match = (await chrome.runtime.sendMessage({ type: "articleFor", keys: pageKeys() }).catch(() => undefined)) as
    | ArticleMatch
    | undefined;
  if (question !== asked) return;
  // Another page took its place meanwhile: the address check looks again for that one.
  if (location.href.split("#")[0] !== here) return;
  if (session && match && session.isFor(match)) return;
  session?.stop();
  session = match ? new Session(match) : undefined;
  if (!session) return;
  const started = session;
  if (resumedAt !== here) {
    resumedAt = here;
    putAt = window.scrollY;
    // Not once this page is no longer counted, nor once another page is in its place
    // (before the address check below notices: Gemini review).
    const alive = () => session === started && location.href.split("#")[0] === here;
    if (shouldResume(match!.place, location.hash, window.scrollY) && !moved()) await resume(match!.place, alive);
  }
  started.openPlace();
}

if (!window.__clewReading) {
  window.__clewReading = true;
  for (const e of ["wheel", "touchstart", "keydown", "mousedown"] as const) {
    window.addEventListener(e, () => (input = true), { passive: true, capture: true });
  }
  void look();
  // A page that changes its address without loading again is matched again.
  const addressChanged = () => {
    const now = location.href.split("#")[0];
    if (now === address) return;
    address = now;
    session?.stop();
    session = undefined;
    // Another page opened in place: it may go back to its own place (also an article
    // left and opened again).
    resumedAt = undefined;
    input = false;
    openedAt = performance.now();
    void look();
  };
  // Often, so a click or key on the new page is not taken for one on the last.
  window.setInterval(addressChanged, 250);
  window.addEventListener("popstate", addressChanged);
  // The scrollbar dragged sends none of those inputs: a scroll away from where the page
  // was put counts too, once the page is past scrolling itself (Gemini review).
  window.addEventListener(
    "scroll",
    () => {
      if (performance.now() - openedAt > SELF_SCROLL_MS && readerMoved(false, window.scrollY, putAt)) input = true;
    },
    { passive: true },
  );
  // Saved, read, "Not read" or deleted in Clew: the list changes, so look again (a new
  // round starts from what the background keeps for it).
  chrome.storage.onChanged.addListener((changes, area) => {
    if (area === "local" && ("savedArticles" in changes || "listsOff" in changes)) void look();
  });
  // Leaving the page or its tab: what was read is sent now.
  document.addEventListener("visibilitychange", () => {
    if (document.visibilityState === "hidden") session?.report();
  });
  window.addEventListener("pagehide", () => session?.report());
}
