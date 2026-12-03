// Counting reading (SPEC "Articles": Progress, Read by reading). Pure: the page script
// (content-article.ts) measures the page and the background keeps what was read; both
// use these rules, so they are tested here without a browser.

import type { ChromeArticle } from "./contract";

/** Words a minute, and characters a minute for text without spaces (Chinese, Japanese). */
const WORDS_A_MINUTE = 600;
const CHARACTERS_A_MINUTE = 1_200;

/** How long a part takes to read (ms, at least a second) and its share of the text. */
export interface PartSize {
  needMs: number;
  weight: number;
}

/** A part's text: its words at 600 a minute, or, without spaces, its characters at
 * 1,200 a minute. The weight is the same measure without the one-second floor. */
export function partSize(text: string): PartSize {
  const trimmed = text.trim();
  const words = trimmed ? trimmed.split(/\s+/).length : 0;
  const characters = trimmed.replace(/\s+/g, "").length;
  // Long runs without spaces: text written without them.
  const unspaced = words > 0 && characters / words > 12;
  const minutes = unspaced ? characters / CHARACTERS_A_MINUTE : words / WORDS_A_MINUTE;
  const weight = minutes * 60_000;
  return { needMs: Math.max(1_000, weight), weight };
}

/** Where a part is, as the page shows it now (px). */
export interface PartView {
  height: number;
  /** How much of it is inside the window. */
  shown: number;
  /** How far from its top the window reaches into it (for a part taller than the window). */
  reach: number;
}

/** What has been read of an article, kept across sittings. */
export interface ReadState {
  /** Parts read, by their place in the text. */
  read: number[];
  /** Parts taller than the window: the share of each read so far. */
  partly: Record<string, number>;
}

export const emptyState = (): ReadState => ({ read: [], partly: {} });

/** A missed tick (a sleeping computer, a busy page) counts as this much at most. */
const MAX_TICK_MS = 2_000;

/** Reads parts one after another (SPEC "Progress"): the clock runs only for the first
 * unread part on screen, and only while the page is in front. */
export class ReadingClock {
  private readonly read: Set<number>;
  private readonly partly: Map<number, number>;
  private readonly spent = new Map<number, number>();
  private readonly seen = new Map<number, number>();

  constructor(
    private sizes: PartSize[],
    state: ReadState = emptyState(),
  ) {
    this.read = new Set(state.read);
    this.partly = new Map(Object.entries(state.partly).map(([i, share]) => [Number(i), share]));
  }

  /** Text that loaded late: the parts measured again (the ones before keep their place). */
  resize(sizes: PartSize[]): void {
    this.sizes = sizes;
  }

  /** `dtMs` passed with the page as `views` show it; `inFront` when its tab is shown and
   * its window is in front. True when something more was read. */
  tick(dtMs: number, views: PartView[], windowHeight: number, inFront: boolean): boolean {
    if (!inFront || dtMs <= 0 || windowHeight <= 0) return false;
    const dt = Math.min(dtMs, MAX_TICK_MS);
    const i = views.findIndex((view, index) => index < this.sizes.length && !this.read.has(index) && onScreen(view, windowHeight));
    const view = views[i];
    const size = this.sizes[i];
    if (!view || !size) return false;
    const need = size.needMs;
    const spent = (this.spent.get(i) ?? 0) + dt;
    this.spent.set(i, spent);
    if (view.height <= windowHeight) {
      if (spent < need) return false;
      this.read.add(i);
      this.spent.delete(i);
      return true;
    }
    // Taller than the window: counted by the share of it shown so far, read in its time.
    const seen = Math.max(this.seen.get(i) ?? 0, Math.min(1, view.reach / view.height));
    this.seen.set(i, seen);
    const share = Math.min(seen, spent / need);
    if (share <= (this.partly.get(i) ?? 0)) return false;
    if (share >= 0.999) {
      this.read.add(i);
      this.partly.delete(i);
    } else {
      this.partly.set(i, share);
    }
    return true;
  }

  /** The share of the text read (0–1). */
  fraction(): number {
    const total = this.sizes.reduce((sum, size) => sum + size.weight, 0);
    if (total <= 0) return 0;
    let done = 0;
    this.sizes.forEach((size, i) => {
      if (this.read.has(i)) done += size.weight;
      else done += size.weight * (this.partly.get(i) ?? 0);
    });
    return Math.min(1, done / total);
  }

  state(): ReadState {
    return { read: [...this.read].sort((a, b) => a - b), partly: Object.fromEntries(this.partly) };
  }
}

/** On screen: half of it, or, for a part taller than the window, half the window. */
function onScreen(view: PartView, windowHeight: number): boolean {
  return view.shown > 0 && view.shown >= 0.5 * Math.min(view.height, windowHeight);
}

// MARK: What the background keeps

/** An article's reading as kept in Chrome until Clew has it. */
export interface Reading {
  round: number;
  state: ReadState;
  fraction: number;
  /** The share Clew last took. */
  sent?: number;
}

/** Two counts of the same round add up (another tab, another sitting); a later round
 * replaces an earlier one, and an earlier one is dropped. */
export function mergeReading(kept: Reading | undefined, next: Reading): Reading {
  if (!kept || next.round > kept.round) return { ...next, sent: undefined };
  if (next.round < kept.round) return kept;
  const partly: Record<string, number> = { ...kept.state.partly };
  for (const [i, share] of Object.entries(next.state.partly)) partly[i] = Math.max(partly[i] ?? 0, share);
  const read = [...new Set([...kept.state.read, ...next.state.read])].sort((a, b) => a - b);
  for (const i of read) delete partly[String(i)];
  return { round: kept.round, state: { read, partly }, fraction: Math.max(kept.fraction, next.fraction), sent: kept.sent };
}

/** Keeps only the reading of articles still saved and in their current round. */
export function pruneReading(reading: Record<string, Reading>, saved: ChromeArticle[]): Record<string, Reading> {
  const rounds = new Map(saved.map((a) => [a.ref, a.round]));
  return Object.fromEntries(Object.entries(reading).filter(([ref, r]) => rounds.get(ref) === r.round));
}

/** Reading Clew has not taken yet (a share at least one point more than it has). */
export function toSend(reading: Record<string, Reading>): [string, Reading][] {
  return Object.entries(reading).filter(([, r]) => Math.floor(r.fraction * 100) > Math.floor((r.sent ?? -0.01) * 100));
}

/** The saved, unread article a page is, by any of its keys. */
export function articleFor(keys: string[], saved: ChromeArticle[]): ChromeArticle | undefined {
  return saved.find((a) => !a.read && a.keys.some((k) => keys.includes(k)));
}

/** The extension's own sites (YouTube, X, Clew itself) are never tracked as articles:
 * what Chrome lists beyond them is what the user allowed. */
export function trackedOrigins(granted: string[], fixed: string[]): string[] {
  const own = new Set(fixed);
  return granted.filter((o) => !own.has(o));
}
