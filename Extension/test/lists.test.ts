import { describe, expect, test } from "bun:test";
import { ListGate, isOn, listNameKey, offFrom, refreshLists, withOff, type ListStorage } from "../src/lists";
import type { ListsResponse } from "../src/contract";
import type { Pairing } from "../src/gateway";

/** chrome.storage, by hand: `stored` is what get() finds; `change` plays an onChanged. */
function storage(stored: unknown) {
  let listener: ((v: unknown) => void) | undefined;
  let resolve: (v: unknown) => void = () => {};
  const read = new Promise((r) => (resolve = r));
  const s: ListStorage = { get: () => read, onChange: (l) => (listener = l) };
  return { s, load: async () => { resolve(stored); await read; await Promise.resolve(); }, change: (v: unknown) => listener?.(v) };
}

describe("switches", () => {
  test("a list is on until Clew says it is off", () => {
    expect(isOn(undefined, "extension.x")).toBe(true);
    expect(isOn([], "extension.x")).toBe(true);
    expect(isOn(["extension.youtube"], "extension.x")).toBe(true);
    expect(isOn(["extension.x"], "extension.x")).toBe(false);
  });

  test("Clew's answer is stored as the lists that are off", () => {
    expect(offFrom({ lists: [{ source: "extension.youtube", on: true }, { source: "extension.x", on: false }] })).toEqual([
      "extension.x",
    ]);
    expect(offFrom({ lists: [{ source: "extension.youtube", on: true }, { source: "extension.x", on: true }] })).toEqual([]);
  });

  test("an import refused as off adds that list, once", () => {
    expect(withOff(undefined, "extension.x")).toEqual(["extension.x"]);
    expect(withOff(["extension.youtube"], "extension.x")).toEqual(["extension.youtube", "extension.x"]);
    expect(withOff(["extension.x"], "extension.x")).toEqual(["extension.x"]);
  });
});

describe("a content script's gate", () => {
  test("stays shut until storage is read, then opens for a list that is on", async () => {
    const st = storage(undefined);
    const flips: boolean[] = [];
    const gate = new ListGate("extension.x", st.s, (on) => flips.push(on));
    expect(gate.on).toBe(false);
    await st.load();
    expect(gate.on).toBe(true);
    expect(flips).toEqual([true]);
  });

  test("never opens for a list Clew turned off", async () => {
    const st = storage(["extension.x"]);
    const flips: boolean[] = [];
    const gate = new ListGate("extension.x", st.s, (on) => flips.push(on));
    await st.load();
    expect(gate.on).toBe(false);
    expect(flips).toEqual([]);
  });

  test("a change heard before the first read finishes wins over that read", async () => {
    const st = storage([]);
    const gate = new ListGate("extension.x", st.s, () => {});
    st.change(["extension.x"]);
    await st.load();
    expect(gate.on).toBe(false);
  });

  test("a read that fails counts as all on", async () => {
    const gate = new ListGate("extension.x", { get: () => Promise.reject(new Error("gone")), onChange: () => {} }, () => {});
    await new Promise((r) => setTimeout(r, 0));
    expect(gate.on).toBe(true);
  });

  test("follows Clew both ways while the page is open, and only for its own list", async () => {
    const st = storage([]);
    const flips: boolean[] = [];
    const gate = new ListGate("extension.youtube", st.s, (on) => flips.push(on));
    await st.load();
    st.change(["extension.youtube"]);
    expect(gate.on).toBe(false);
    st.change(["extension.youtube", "extension.x"]);
    st.change(["extension.x"]);
    expect(gate.on).toBe(true);
    expect(flips).toEqual([true, false, true]);
  });
});

describe("the popup's names", () => {
  test("known lists are named; a list from a newer Clew is not called Watch Later", () => {
    expect(listNameKey("extension.x")).toBe("listX");
    expect(listNameKey("extension.youtube")).toBe("listWatchLater");
    expect(listNameKey("extension.articles")).toBe("listArticles");
    expect(listNameKey("extension.podcasts")).toBeUndefined();
  });
});

describe("refreshing from Clew", () => {
  const paired: Pairing = { clientId: "c1", token: "t1", secret: "s", port: 39271 };
  const answer: ListsResponse = { lists: [{ source: "extension.youtube", on: true }, { source: "extension.x", on: false }] };

  function deps(pairings: (Pairing | undefined)[], lists: () => Promise<{ response: ListsResponse }>) {
    const stored: unknown[] = [];
    let i = 0;
    return {
      stored,
      deps: {
        pairing: async () => pairings[Math.min(i++, pairings.length - 1)],
        lists,
        store: async (off: unknown) => void stored.push(off),
      },
    };
  }

  test("keeps the lists that are off", async () => {
    const d = deps([paired], async () => ({ response: answer }));
    await refreshLists(d.deps);
    expect(d.stored).toEqual([["extension.x"]]);
  });

  test("unpaired, or paired again, while asking: the answer is dropped", async () => {
    for (const after of [undefined, { ...paired, token: "t2" }, { ...paired, clientId: "c2" }]) {
      const d = deps([paired, after], async () => ({ response: answer }));
      await refreshLists(d.deps);
      expect(d.stored).toEqual([]);
    }
  });

  test("Clew not running or not paired: nothing changes", async () => {
    const down = deps([paired], () => Promise.reject(new Error("unreachable")));
    await refreshLists(down.deps);
    expect(down.stored).toEqual([]);
    let asked = false;
    const unpaired = deps([undefined], async () => ((asked = true), { response: answer }));
    await refreshLists(unpaired.deps);
    expect(asked).toBe(false);
    expect(unpaired.stored).toEqual([]);
  });
});
