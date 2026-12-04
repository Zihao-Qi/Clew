import { describe, expect, test } from "bun:test";
import { isPlace, movedFrom, placeOf, readerMoved, scrollFor, shouldResume } from "../src/resume";

const box = (top: number, height = 100) => ({ top, height });

describe("where the reading stopped", () => {
  test("the part at the window's top, and how far into it", () => {
    expect(placeOf([box(-300), box(-200), box(-100), box(0)])).toEqual({ part: 3, into: 0 });
    expect(placeOf([box(-250), box(-150), box(-50), box(50)])).toEqual({ part: 2, into: 0.5 });
    expect(placeOf([box(20), box(120)])).toEqual({ part: 0, into: 0 }); // above the text
    expect(placeOf([box(-300), box(-200)])).toEqual({ part: 1, into: 1 }); // past it
    expect(placeOf([])).toBeUndefined();
  });

  test("going back scrolls to that part, once the page has it, never past the end", () => {
    // Laid out differently now: the part moved, the place follows it.
    expect(scrollFor({ part: 2, into: 0.5 }, [box(400), box(500), box(600, 200)], 0, 5_000)).toBe(700);
    expect(scrollFor({ part: 1, into: 0 }, [box(-100), box(300)], 200, 5_000)).toBe(500);
    expect(scrollFor({ part: 2, into: 0 }, [box(400), box(500)], 0, 5_000)).toBeUndefined();
    expect(scrollFor({ part: 1, into: 1 }, [box(400), box(500)], 0, 450)).toBe(450);
  });

  test("only a page opened at its top, with no place of its own, goes back", () => {
    expect(shouldResume({ part: 3, into: 0 }, "", 0)).toBe(true);
    expect(shouldResume({ part: 0, into: 0.4 }, "", 0)).toBe(true);
    expect(shouldResume({ part: 0, into: 0 }, "", 0)).toBe(false); // the start
    expect(shouldResume(undefined, "", 0)).toBe(false);
    expect(shouldResume({ part: 3, into: 0 }, "#comments", 0)).toBe(false);
    expect(shouldResume({ part: 3, into: 0 }, "#", 0)).toBe(true); // an empty # names nothing
    expect(shouldResume({ part: 3, into: 0 }, "", 40)).toBe(true);
    expect(shouldResume({ part: 3, into: 0 }, "", 41)).toBe(false); // Chrome put it back, or scrolled
  });

  test("a new place is kept when it moved by a part or a twentieth of one", () => {
    expect(movedFrom(undefined, { part: 0, into: 0 })).toBe(true);
    expect(movedFrom({ part: 1, into: 0.5 }, { part: 2, into: 0.5 })).toBe(true);
    expect(movedFrom({ part: 1, into: 0.5 }, { part: 1, into: 0.55 })).toBe(true);
    expect(movedFrom({ part: 1, into: 0.5 }, { part: 1, into: 0.46 })).toBe(false);
    expect(movedFrom({ part: 1, into: 0.5 }, undefined)).toBe(false);
  });

  test("the reader went somewhere: an input, or the window away from where it was put", () => {
    expect(readerMoved(false, 0, 0)).toBe(false);
    expect(readerMoved(false, 1_240, 1_200)).toBe(false); // the page settling
    expect(readerMoved(true, 0, 0)).toBe(true);
    expect(readerMoved(false, 1_241, 1_200)).toBe(true); // a scrollbar dragged
    expect(readerMoved(false, 0, 1_200)).toBe(true);
  });

  test("a place from a page is a part and a share of it", () => {
    expect(isPlace({ part: 3, into: 0.5 })).toBe(true);
    expect([{ part: -1, into: 0 }, { part: 1.5, into: 0 }, { part: 1, into: 2 }, { part: 1, into: -0.1 }, { part: 1, into: NaN },
      { part: 100_000, into: 0 }, { part: "1", into: 0 }, null, 3].some(isPlace)).toBe(false);
  });
});
