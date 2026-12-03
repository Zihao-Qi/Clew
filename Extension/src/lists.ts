// The list switches (SPEC "Collections", 2026-12-02): Clew's Settings › General › Lists
// can turn a list off, and then the extension stops for it too. The background asks
// Clew once a minute and keeps the answer in storage; content scripts read that copy,
// so they decide at once on a page, without asking Clew each time.

import type { ListSource, ListsResponse } from "./contract";

/** chrome.storage.local key: the lists Clew said are off. */
export const LISTS_KEY = "listsOff";

/** On unless Clew said it is off: all on until the extension first hears. */
export function isOn(stored: unknown, source: ListSource): boolean {
  return !(Array.isArray(stored) && stored.includes(source));
}

/** What to store from Clew's answer. */
export function offFrom(response: ListsResponse): ListSource[] {
  return response.lists.filter((l) => !l.on).map((l) => l.source);
}

/** The stored copy with `source` added: an import Clew refused as turned off says so
 * before the next check. */
export function withOff(stored: unknown, source: ListSource): ListSource[] {
  const off = Array.isArray(stored) ? (stored.filter((s) => typeof s === "string") as ListSource[]) : [];
  return off.includes(source) ? off : [...off, source];
}

/** What a content script needs from chrome.storage, so it can be tested without Chrome. */
export interface ListStorage {
  get(): Promise<unknown>;
  onChange(listener: (stored: unknown) => void): void;
}

export function chromeListStorage(): ListStorage {
  return {
    get: async () => (await chrome.storage.local.get(LISTS_KEY))[LISTS_KEY],
    onChange: (listener) =>
      chrome.storage.onChanged.addListener((changes, area) => {
        if (area === "local" && LISTS_KEY in changes) listener(changes[LISTS_KEY]?.newValue);
      }),
  };
}

/** One list's switch, for a content script: `on` is false until storage has been read
 * (a few milliseconds), then follows Clew. `changed` runs each time it flips. */
export class ListGate {
  on = false;

  constructor(
    private readonly source: ListSource,
    storage: ListStorage,
    private readonly changed: (on: boolean) => void,
  ) {
    storage.onChange((stored) => this.set(stored));
    storage.get().then((stored) => this.set(stored), () => this.set(undefined));
  }

  private set(stored: unknown): void {
    const on = isOn(stored, this.source);
    const flipped = on !== this.on;
    this.on = on;
    if (flipped) this.changed(on);
  }
}
