import { describe, expect, test } from "bun:test";
import type { ChromeArticle } from "../src/contract";
import {
  articleFor,
  isOwnSite,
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
const on = (height = 100): PartView => ({ height, shown: height, reach: height, from: 0 });
const off = (height = 100): PartView => ({ height, shown: 0, reach: 0, from: 0 });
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
    // A short heading, and text mixing both, count by what they hold (Gemini review).
    expect(partSize("第一章").weight).toBe(150);
    expect(partSize("我们用 Swift 写 2 个 app").weight).toBe(550); // 5 characters, 3 words
    expect(partSize("第一，第二。").weight).toBe(200); // punctuation is not a word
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
    clock.tick(1_000, [{ height: 100, shown: 40, reach: 40, from: 0 }], WINDOW, true);
    expect(clock.fraction()).toBe(0);
    clock.tick(1_000, [{ height: 100, shown: 50, reach: 50, from: 0 }], WINDOW, true);
    expect(clock.fraction()).toBe(1);
  });

  test("a missed tick counts two seconds at most", () => {
    const clock = new ReadingClock([partSize(words(60))]); // 6 s
    clock.tick(60_000, [on()], WINDOW, true);
    expect(clock.fraction()).toBe(0);
  });

  const tall = (from: number): PartView => ({ height: 2_000, shown: WINDOW, reach: from + WINDOW, from });

  test("a part taller than the window counts by the share of it shown, from its top on", () => {
    const clock = new ReadingClock([partSize(words(100))]); // 10 s
    for (let s = 0; s < 10; s++) clock.tick(1_000, [tall(0)], WINDOW, true);
    expect(clock.fraction()).toBeCloseTo(0.4); // all its time, but only 40% of it shown
    clock.tick(1_000, [tall(1_200)], WINDOW, true); // a jump past what was shown
    expect(clock.fraction()).toBeCloseTo(0.4);
    clock.tick(1_000, [tall(800)], WINDOW, true);
    clock.tick(1_000, [tall(1_200)], WINDOW, true);
    expect(clock.fraction()).toBe(1);
    expect(clock.state()).toEqual({ read: [0], partly: {} });
  });

  test("jumping to the bottom of a tall part reads none of it, however long it stays", () => {
    const clock = new ReadingClock([partSize(words(100))]);
    for (let s = 0; s < 20; s++) clock.tick(1_000, [tall(1_200)], WINDOW, true);
    expect(clock.fraction()).toBe(0);
    // Then up to its top and down again quickly: only the time spent there counts.
    clock.tick(1_000, [tall(0)], WINDOW, true);
    clock.tick(500, [tall(800)], WINDOW, true);
    clock.tick(500, [tall(1_200)], WINDOW, true);
    expect(clock.fraction()).toBeCloseTo(0.2);
  });

  test("what was shown of a tall part stays shown when scrolling back up", () => {
    const clock = new ReadingClock([partSize(words(100))]); // 10 s
    clock.tick(1_000, [tall(0)], WINDOW, true);
    clock.tick(1_000, [tall(800)], WINDOW, true); // 80% shown
    for (let s = 0; s < 8; s++) clock.tick(1_000, [tall(0)], WINDOW, true);
    expect(clock.fraction()).toBeCloseTo(0.8);
  });

  test("a tall part read partly before goes on from there", () => {
    const clock = new ReadingClock([partSize(words(100))], { read: [], partly: { "0": 0.5 } });
    expect(clock.fraction()).toBeCloseTo(0.5);
    clock.tick(1_000, [tall(1_000)], WINDOW, true);
    expect(clock.fraction()).toBeCloseTo(0.6); // its 5 s before, and 1 s more
  });

  test("a part read partly before that now fits the window is read in the rest of its time", () => {
    const clock = new ReadingClock([partSize(words(100))], { read: [], partly: { "0": 0.5 } });
    for (let s = 0; s < 5; s++) clock.tick(1_000, [on()], WINDOW, true);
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
  const weights = [1, 1, 1, 1, 1, 1, 1, 1, 1, 1];
  const reading = (round: number, read: number[], fraction: number, sent?: number) => ({
    round,
    state: { read, partly: {} },
    weights,
    fraction,
    sent,
  });

  test("two counts of a round add up; another round replaces or is dropped", () => {
    expect(mergeReading(reading(0, [0, 1], 0.2, 0.2), reading(0, [1, 2], 0.2))).toEqual(reading(0, [0, 1, 2], 0.3, 0.2));
    expect(mergeReading(reading(0, [0, 1], 0.2, 0.2), reading(1, [3], 0.1))).toEqual(reading(1, [3], 0.1));
    expect(mergeReading(reading(1, [3], 0.1), reading(0, [0, 1], 0.2))).toEqual(reading(1, [3], 0.1));
    // Never less than either said (a page measured since with more text).
    expect(mergeReading(reading(0, [0], 0.5), reading(0, [0], 0.1)).fraction).toBe(0.5);
    const partly = mergeReading(
      { round: 0, state: { read: [], partly: { "2": 0.3, "5": 0.6 } }, weights, fraction: 0.09 },
      { round: 0, state: { read: [2], partly: { "4": 0.5, "5": 0.2 } }, weights, fraction: 0.17 },
    );
    expect(partly.state).toEqual({ read: [2], partly: { "4": 0.5, "5": 0.6 } });
    expect(partly.fraction).toBeCloseTo(0.21); // 1 + 0.5 + 0.6 of 10
    // What the page last said counts too.
    expect(mergeReading(reading(0, [0], 0.1), reading(0, [0], 0.5)).fraction).toBe(0.5);
    // A tab that loaded fewer parts neither shrinks the page nor drops parts read.
    const short = { round: 0, state: { read: [1], partly: {} }, weights: [1, 1], fraction: 0.5 };
    expect(mergeReading(reading(0, [0, 5, 6, 7, 8, 9], 0.6), short).fraction).toBeCloseTo(0.7);
  });

  test("the place the page said last is kept; a new round starts without one", () => {
    const at = (part: number) => ({ part, into: 0 });
    expect(mergeReading({ ...reading(0, [0], 0.1), place: at(3) }, { ...reading(0, [0], 0.1), place: at(1) }).place).toEqual(at(1));
    expect(mergeReading({ ...reading(0, [0], 0.1), place: at(3) }, reading(0, [1], 0.2)).place).toEqual(at(3));
    expect(mergeReading({ ...reading(0, [0], 0.1), place: at(3) }, reading(1, [], 0)).place).toBeUndefined();
  });

  const article = (ref: string, round = 0, read = false, keys = [ref]): ChromeArticle => ({ ref, keys, read, progress: 0, round });

  test("reading of deleted articles and of earlier rounds is dropped", () => {
    const kept = { a: reading(0, [0], 0.2), b: reading(0, [0], 0.2), c: reading(1, [0], 0.2) };
    expect(Object.keys(pruneReading(kept, [article("a"), article("b", 1), article("c", 1)]))).toEqual(["a", "c"]);
  });

  test("a new point of progress is sent; less is not", () => {
    const kept = { a: reading(0, [], 0.425, 0.42), b: reading(0, [], 0.43, 0.42), c: reading(0, [], 0.001), d: reading(0, [], 0.29, 0.28) };
    expect(toSend(kept).map(([ref]) => ref)).toEqual(["b", "c", "d"]);
  });

  test("a page is a saved, unread article by any of its keys", () => {
    const saved = [article("example.com/story", 0, false, ["example.com/story", "example.com/amp/story"]), article("example.com/old", 0, true)];
    expect(articleFor(["example.com/amp/story"], saved)?.ref).toBe("example.com/story");
    expect(articleFor(["example.com/old"], saved)).toBeUndefined();
    expect(articleFor(["example.com/other"], saved)).toBeUndefined();
  });

  test("only the sites the user allowed one by one are tracked, never the extension's own", () => {
    const granted = ["http://127.0.0.1/*", "https://x.com/*", "*://medium.com/*", "*://www.medium.com/*", "*://*/*", "https://*/*",
      "*://www.youtube.com/*", "*://x.com/*", "*://*.substack.com/*"];
    expect(trackedOrigins(granted)).toEqual(["*://medium.com/*", "*://www.medium.com/*"]);
    expect(["youtube.com", "www.youtube.com", "m.youtube.com", "music.youtube.com", "mobile.x.com", "x.com", "127.0.0.1", "127.0.0.1:39271",
      "localhost"].every(isOwnSite)).toBe(true);
    expect(["medium.com", "notyoutube.com", "box.com"].some(isOwnSite)).toBe(false);
    expect(trackedOrigins(["*://m.youtube.com/*", "*://127.0.0.1:39271/*"])).toEqual([]);
  });
});
