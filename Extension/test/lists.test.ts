import { describe, expect, test } from "bun:test";
import { ListGate, isOn, offFrom, withOff, type ListStorage } from "../src/lists";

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
