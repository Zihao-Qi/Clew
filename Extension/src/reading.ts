// Counting reading (SPEC "Articles": Progress, Read by reading). Pure: the page script
// (content-article.ts) measures the page and the background keeps what was read; both
// use these rules, so they are tested here without a browser.

import type { Place } from "./resume";
import type { ChromeArticle } from "./contract";

/** Words a minute, and characters a minute for text without spaces (Chinese, Japanese). */
const WORDS_A_MINUTE = 600;
const CHARACTERS_A_MINUTE = 1_200;

/** How long a part takes to read (ms, at least a second) and its share of the text. */
export interface PartSize {
  needMs: number;
  weight: number;
}

/** Characters of scripts written without spaces (Chinese, Japanese). */
const UNSPACED = /[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}]/gu;

/** A part's text: its characters written without spaces at 1,200 a minute, and its
 * other words at 600 a minute (so a short heading or mixed text counts by what it holds:
 * Gemini review). The weight is the same measure without the one-second floor. */
export function partSize(text: string): PartSize {
  const characters = (text.match(UNSPACED) ?? []).length;
  // Words hold a letter or a digit: punctuation between characters is not a word.
  const words = text.replace(UNSPACED, " ").split(/\s+/).filter((w) => /[\p{L}\p{N}]/u.test(w)).length;
  const weight = (characters / CHARACTERS_A_MINUTE + words / WORDS_A_MINUTE) * 60_000;
  return { needMs: Math.max(1_000, weight), weight };
}

/** Where a part is, as the page shows it now (px). */
export interface PartView {
  height: number;
  /** How much of it is inside the window. */
  shown: number;
  /** How far from its top the window reaches into it (for a part taller than the window). */
  reach: number;
  /** How far from its top the window starts showing it (0 when its top is shown). */
  from: number;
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
    // A part read partly in an earlier sitting goes on from there (Gemini review).
    const before = this.partly.get(i) ?? 0;
    const tall = view.height > windowHeight;
    const seenBefore = this.seen.get(i) ?? before;
    // A tall part shown below what was seen of it is not being read: no time counts
    // (time waited at its bottom would read it at once later: Gemini review).
    if (tall && view.from > seenBefore * view.height + 1) return false;
    const spent = (this.spent.get(i) ?? before * need) + dt;
    this.spent.set(i, spent);
    if (!tall) {
      if (spent < need) return false;
      this.read.add(i);
      this.spent.delete(i);
      this.partly.delete(i);
      return true;
    }
    // Taller than the window: counted by the share of it shown so far, from its top on
    // (a jump to its bottom does not show what is above: Gemini review), read in its time.
    const seen = Math.max(seenBefore, Math.min(1, view.reach / view.height));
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
    return shareRead(this.sizes.map((s) => s.weight), this.state());
  }

  /** Each part's share of the text, for the background to add up two tabs' reading. */
  weights(): number[] {
    return this.sizes.map((s) => s.weight);
  }

  state(): ReadState {
    return { read: [...this.read].sort((a, b) => a - b), partly: Object.fromEntries(this.partly) };
  }
}

/** The share of the text `state` has read, parts weighing `weights`. */
export function shareRead(weights: number[], state: ReadState): number {
  const total = weights.reduce((sum, w) => sum + w, 0);
  if (total <= 0) return 0;
  const read = new Set(state.read);
  let done = 0;
  weights.forEach((w, i) => {
    done += read.has(i) ? w : w * (state.partly[String(i)] ?? 0);
  });
  return Math.min(1, done / total);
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
  /** Each part's share of the text, as the page last measured it. */
  weights: number[];
  fraction: number;
  /** The share Clew last took. */
  sent?: number;
  /** Where the window's top last was, to open there again. */
  place?: Place;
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
  const state = { read, partly };
  // The page as measured with the most parts (a tab that loaded less knows fewer: Gemini review).
  const weights = next.weights.length >= kept.weights.length ? next.weights : kept.weights;
  // What both read together, never less than either said (Gemini review).
  const fraction = Math.max(kept.fraction, next.fraction, shareRead(weights, state));
  // Where the page that spoke last was (another tab, or this one later).
  const place = next.place ?? kept.place;
  return { round: kept.round, state, weights, fraction, sent: kept.sent, ...(place ? { place } : {}) };
}

/** Keeps only the reading of articles still saved and in their current round. */
export function pruneReading(reading: Record<string, Reading>, saved: ChromeArticle[]): Record<string, Reading> {
  const rounds = new Map(saved.map((a) => [a.ref, a.round]));
  return Object.fromEntries(Object.entries(reading).filter(([ref, r]) => rounds.get(ref) === r.round));
}

/** Reading Clew has not taken yet (a share at least one point more than it has). */
export function toSend(reading: Record<string, Reading>): [string, Reading][] {
  const points = (share: number) => Math.floor(share * 100 + 1e-6); // 0.29 is 29 points, not 28
  return Object.entries(reading).filter(([, r]) => points(r.fraction) > (r.sent === undefined ? -1 : points(r.sent)));
}

/** The saved, unread article a page is, by any of its keys. */
export function articleFor(keys: string[], saved: ChromeArticle[]): ChromeArticle | undefined {
  return saved.find((a) => !a.read && a.keys.some((k) => keys.includes(k)));
}

/** The extension's own sites: never tracked as articles. */
export const OWN_SITES = ["youtube.com", "x.com", "127.0.0.1", "localhost"];

/** One of them, any of its subdomains (m.youtube.com), on any port. */
export function isOwnSite(site: string): boolean {
  const host = site.toLowerCase().replace(/:\d+$/, "");
  return OWN_SITES.some((own) => host === own || host.endsWith(`.${own}`));
}

/** The sites asked for one at a time from the popup (`*://medium.com/*`), and only
 * those: never a pattern for many sites (one allowed in Chrome's settings, as "On all
 * sites"), never the extension's own sites (Gemini review). */
export function trackedOrigins(granted: string[]): string[] {
  return granted.filter((o) => {
    const host = /^\*:\/\/([^/*]+)\/\*$/.exec(o)?.[1];
    return !!host && !isOwnSite(host);
  });
}
