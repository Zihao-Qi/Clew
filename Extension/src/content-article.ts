// Counts reading on a saved article (SPEC "Articles": Progress, Read by reading). Runs
// only on sites the user allowed ("Track reading on …"). It asks the background whether
// this page is a saved, unread article, matched in Chrome by its keys; on any other page
// it does nothing, and Clew never hears of it.

import { articleKey } from "./address";
import type { ReadState } from "./reading";
import { partSize, ReadingClock, type PartView } from "./reading";
import { textParts, textRoot } from "./page-text";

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
}

const TICK_MS = 500;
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

  constructor(private readonly match: ArticleMatch) {
    this.measure();
    this.timer = window.setInterval(() => this.tick(), TICK_MS);
  }

  /** The text again, for text that loads late. Parts keep their place. */
  private measure(): void {
    this.lastMeasure = performance.now();
    const root = textRoot(document);
    const parts = root ? textParts(root) : [];
    if (parts.length === this.parts.length && this.clock) return;
    this.parts = parts;
    const sizes = parts.map((el) => partSize(el.textContent ?? ""));
    if (this.clock) this.clock.resize(sizes);
    else this.clock = new ReadingClock(sizes, this.match.state);
  }

  private tick(): void {
    const now = performance.now();
    const dt = now - this.last;
    this.last = now;
    if (now - this.lastMeasure > MEASURE_EVERY_MS) this.measure();
    if (!this.clock) return;
    const windowHeight = window.innerHeight;
    const views: PartView[] = this.parts.map((el) => {
      const rect = el.getBoundingClientRect();
      const shown = Math.max(0, Math.min(rect.bottom, windowHeight) - Math.max(rect.top, 0));
      return { height: rect.height, shown, reach: Math.min(rect.bottom, windowHeight) - rect.top };
    });
    // The tab is shown and its window is the one in front.
    const inFront = document.visibilityState === "visible" && document.hasFocus();
    if (this.clock.tick(dt, views, windowHeight, inFront)) this.changed = true;
    if (this.changed && now - this.lastReport > REPORT_EVERY_MS) this.report();
  }

  /** Sends what was read to the background, which keeps it and passes it to Clew. */
  report(): void {
    if (!this.clock || !this.changed) return;
    this.changed = false;
    this.lastReport = performance.now();
    const { ref, round } = this.match;
    void chrome.runtime
      .sendMessage({ type: "articleRead", ref, round, state: this.clock.state(), fraction: this.clock.fraction() })
      .catch(() => {});
  }

  stop(): void {
    this.report();
    window.clearInterval(this.timer);
  }

  get ref(): string {
    return this.match.ref;
  }
}

let session: Session | undefined;
let address = location.href.split("#")[0];

/** Starts counting when this page is a saved, unread article; stops when it is not. */
async function look(): Promise<void> {
  const match = (await chrome.runtime.sendMessage({ type: "articleFor", keys: pageKeys() }).catch(() => undefined)) as
    | ArticleMatch
    | undefined;
  if (session && (!match || match.ref !== session.ref)) {
    session.stop();
    session = undefined;
  }
  if (match && !session) session = new Session(match);
}

if (!window.__clewReading) {
  window.__clewReading = true;
  void look();
  // A page that changes its address without loading again is matched again.
  window.setInterval(() => {
    const now = location.href.split("#")[0];
    if (now === address) return;
    address = now;
    session?.stop();
    session = undefined;
    void look();
  }, 1_000);
  // Saved, read, "Not read" or deleted in Clew: the list changes, so look again (a new
  // round starts from what the background keeps for it).
  chrome.storage.onChanged.addListener((changes, area) => {
    if (area !== "local" || !("savedArticles" in changes)) return;
    session?.stop();
    session = undefined;
    void look();
  });
  // Leaving the page or its tab: what was read is sent now.
  document.addEventListener("visibilitychange", () => {
    if (document.visibilityState === "hidden") session?.report();
  });
  window.addEventListener("pagehide", () => session?.report());
}
