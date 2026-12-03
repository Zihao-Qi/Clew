import { describe, expect, test } from "bun:test";
import type { ChromeArticle } from "../src/contract";
import {
  articleFor,
  mergeReading,
  partSize,
  pruneReading,
  ReadingClock,
  toSend,
  trackedOrigins,
  type PartView,
} from "../src/reading";

const words = (n: number) => Array.from({ length: n }, () => "word").join(" ");
/** A part fully on screen, one off it. */
const on = (height = 100): PartView => ({ height, shown: height, reach: height });
const off = (height = 100): PartView => ({ height, shown: 0, reach: 0 });
const WINDOW = 800;

describe("part sizes", () => {
  test("600 words a minute, at least a second", () => {
    expect(partSize(words(60)).needMs).toBe(6_000);
    expect(partSize("Hi").needMs).toBe(1_000);
    expect(partSize("Hi").weight).toBe(100);
  });

  test("text without spaces at 1,200 characters a minute", () => {
    const chinese = "这是一个没有空格的句子".repeat(12); // 132 characters, one "word"
    expect(partSize(chinese).needMs).toBe(6_600);
  });
});

describe("the reading clock", () => {
  test("reads the first unread part on screen, in its time", () => {
    const clock = new ReadingClock([partSize(words(20)), partSize(words(20))]); // 2 s each
    const views = [on(), on()];
    expect(clock.tick(1_000, views, WINDOW, true)).toBe(false);
    expect(clock.tick(1_000, views, WINDOW, true)).toBe(true);
    expect(clock.state().read).toEqual([0]);
    expect(clock.fraction()).toBeCloseTo(0.5);
    clock.tick(1_000, views, WINDOW, true);
    clock.tick(1_000, views, WINDOW, true);
    expect(clock.state().read).toEqual([0, 1]);
    expect(clock.fraction()).toBe(1);
  });

  test("the clock stops while the page is not in front", () => {
    const clock = new ReadingClock([partSize(words(20))]);
    clock.tick(1_500, [on()], WINDOW, false);
    clock.tick(1_500, [on()], WINDOW, false);
    expect(clock.fraction()).toBe(0);
    clock.tick(1_000, [on()], WINDOW, true);
    expect(clock.fraction()).toBe(0); // only 1 s of the 2 s counted
  });

  test("only what is on screen is read: jumping to the end reads only the end", () => {
    const clock = new ReadingClock([partSize(words(10)), partSize(words(10)), partSize(words(10))]);
    for (let s = 0; s < 10; s++) clock.tick(1_000, [off(), off(), on()], WINDOW, true);
    expect(clock.state().read).toEqual([2]);
    expect(clock.fraction()).toBeCloseTo(1 / 3);
  });

  test("half shown is on screen; less is not", () => {
    const clock = new ReadingClock([partSize(words(10))]);
    clock.tick(1_000, [{ height: 100, shown: 40, reach: 40 }], WINDOW, true);
    expect(clock.fraction()).toBe(0);
    clock.tick(1_000, [{ height: 100, shown: 50, reach: 50 }], WINDOW, true);
    expect(clock.fraction()).toBe(1);
  });

  test("a missed tick counts two seconds at most", () => {
    const clock = new ReadingClock([partSize(words(60))]); // 6 s
    clock.tick(60_000, [on()], WINDOW, true);
    expect(clock.fraction()).toBe(0);
  });

  test("a part taller than the window counts by the share of it shown", () => {
    const clock = new ReadingClock([partSize(words(100))]); // 10 s
    const tall = (reach: number): PartView => ({ height: 2_000, shown: WINDOW, reach });
    for (let s = 0; s < 10; s++) clock.tick(1_000, [tall(800)], WINDOW, true);
    expect(clock.fraction()).toBeCloseTo(0.4); // all its time, but only 40% of it shown
    clock.tick(1_000, [tall(2_000)], WINDOW, true);
    expect(clock.fraction()).toBe(1);
    expect(clock.state()).toEqual({ read: [0], partly: {} });
  });

  test("what was read before is kept", () => {
    const clock = new ReadingClock([partSize(words(10)), partSize(words(10))], { read: [0], partly: {} });
    expect(clock.fraction()).toBeCloseTo(0.5);
    clock.tick(1_000, [on(), on()], WINDOW, true);
    expect(clock.state().read).toEqual([0, 1]); // straight to the next unread part
  });
});

describe("what the background keeps", () => {
  const reading = (round: number, read: number[], fraction: number, sent?: number) => ({
    round,
    state: { read, partly: {} },
    fraction,
    sent,
  });

  test("two counts of a round add up; another round replaces or is dropped", () => {
    expect(mergeReading(reading(0, [0, 1], 0.4, 0.4), reading(0, [1, 2], 0.3))).toEqual(reading(0, [0, 1, 2], 0.4, 0.4));
    expect(mergeReading(reading(0, [0, 1], 0.4, 0.4), reading(1, [3], 0.1))).toEqual(reading(1, [3], 0.1));
    expect(mergeReading(reading(1, [3], 0.1), reading(0, [0, 1], 0.4))).toEqual(reading(1, [3], 0.1));
    const partly = mergeReading(
      { round: 0, state: { read: [], partly: { "2": 0.3 } }, fraction: 0.1 },
      { round: 0, state: { read: [2], partly: { "4": 0.5 } }, fraction: 0.2 },
    );
    expect(partly.state).toEqual({ read: [2], partly: { "4": 0.5 } });
  });

  const article = (ref: string, round = 0, read = false, keys = [ref]): ChromeArticle => ({ ref, keys, read, progress: 0, round });

  test("reading of deleted articles and of earlier rounds is dropped", () => {
    const kept = { a: reading(0, [0], 0.2), b: reading(0, [0], 0.2), c: reading(1, [0], 0.2) };
    expect(Object.keys(pruneReading(kept, [article("a"), article("b", 1), article("c", 1)]))).toEqual(["a", "c"]);
  });

  test("a new point of progress is sent; less is not", () => {
    const kept = { a: reading(0, [], 0.425, 0.42), b: reading(0, [], 0.43, 0.42), c: reading(0, [], 0.001) };
    expect(toSend(kept).map(([ref]) => ref)).toEqual(["b", "c"]);
  });

  test("a page is a saved, unread article by any of its keys", () => {
    const saved = [article("example.com/story", 0, false, ["example.com/story", "example.com/amp/story"]), article("example.com/old", 0, true)];
    expect(articleFor(["example.com/amp/story"], saved)?.ref).toBe("example.com/story");
    expect(articleFor(["example.com/old"], saved)).toBeUndefined();
    expect(articleFor(["example.com/other"], saved)).toBeUndefined();
  });

  test("only the sites the user allowed are tracked", () => {
    expect(trackedOrigins(["http://127.0.0.1/*", "https://x.com/*", "*://medium.com/*"], ["http://127.0.0.1/*", "https://x.com/*"])).toEqual([
      "*://medium.com/*",
    ]);
  });
});
