// Resume (SPEC "Articles": Resume by default): a saved article not yet read opens where
// the reading stopped. The place is kept by part (the text's paragraphs, as counted),
// not by pixels, so a page that grew above the text, or a wider window, still lands
// near it ("a page laid out differently since may resume a little off").

/** Where the window's top was: in which part of the text, and how far into it. */
export interface Place {
  part: number;
  into: number;
}

/** A part's box as the page shows it now: its top relative to the window, its height. */
export interface PartBox {
  top: number;
  height: number;
}

/** The part at the window's top (the first whose bottom is below it) and how far into
 * it the top is. Past all the text: the end of the last part. No text: nowhere. */
export function placeOf(boxes: PartBox[]): Place | undefined {
  if (!boxes.length) return undefined;
  const part = boxes.findIndex((b) => b.top + b.height > 0);
  if (part < 0) return { part: boxes.length - 1, into: 1 };
  const box = boxes[part]!;
  const into = box.height > 0 ? Math.min(1, Math.max(0, -box.top / box.height)) : 0;
  return { part, into: Math.round(into * 1000) / 1000 };
}

/** How far the page scrolls to bring that place back to the window's top, or nothing
 * while the page has not grown that far (the part not there yet). Never past the end. */
export function scrollFor(place: Place, boxes: PartBox[], scrollY: number, maxScroll: number): number | undefined {
  const box = boxes[place.part];
  if (!box) return undefined;
  const y = scrollY + box.top + place.into * box.height;
  return Math.max(0, Math.min(maxScroll, Math.round(y)));
}

/** Pixels the window may be off without counting as elsewhere. */
export const NEAR = 40;

/** Worth going back to: a place past the text's start, on a page opened at its top (one
 * Chrome put back where it was, as on reload or Back, or already scrolled, is left
 * alone), and not when the address names its own place (`#…`). */
export function shouldResume(place: Place | undefined, hash: string, scrollY: number): place is Place {
  if (!place || hash.length > 1 || scrollY > NEAR) return false;
  return place.part > 0 || place.into > 0;
}

/** The reader went somewhere on this page: scrolled, clicked or typed (`input`), or the
 * window is away from where the page or Clew last put it (a scrollbar dragged, or
 * Chrome's own place on reload). Until then the top of a page just opened is not a place
 * to keep (it would replace the one to go back to: Gemini review). */
export function readerMoved(input: boolean, scrollY: number, putAt: number): boolean {
  return input || Math.abs(scrollY - putAt) > NEAR;
}

/** A place that moved: another part, or a twentieth of one. */
export function movedFrom(kept: Place | undefined, now: Place | undefined): boolean {
  if (!now) return false;
  return !kept || kept.part !== now.part || Math.abs(kept.into - now.into) >= 0.05;
}

/** A place as a page sent it: a part that can be, a share of it. */
export function isPlace(p: unknown): p is Place {
  if (typeof p !== "object" || p === null) return false;
  const { part, into } = p as Record<string, unknown>;
  return Number.isInteger(part) && (part as number) >= 0 && (part as number) < 100_000 &&
    typeof into === "number" && into >= 0 && into <= 1;
}
