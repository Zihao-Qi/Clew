// SPEC "Articles" (2026-12-02): what the popup sends when Save to Clew is pressed.
import { describe, expect, test } from "bun:test";
import { isSaveable, pageToSave, saveIfOn, saveMessageKey } from "../src/articles";

const url = "https://www.example.com/amp/post?id=3";

describe("what is saved", () => {
  test("the page's og:title and canonical address, with its own address", () => {
    expect(
      pageToSave({
        url,
        tabTitle: "Post | Example",
        page: { ogTitle: " A good post ", canonical: "https://example.com/post", loadedAt: url + "#intro" },
      }),
    ).toEqual({ address: url, canonical: "https://example.com/post", title: "A good post" });
  });

  test("without an og:title, the tab's title; without a canonical, none is sent", () => {
    expect(pageToSave({ url, tabTitle: "Post | Example", page: { loadedAt: url } })).toEqual({
      address: url,
      title: "Post | Example",
    });
  });

  test("a page whose address changed without loading again: its own address and tab title", () => {
    const moved = pageToSave({
      url: "https://example.com/next",
      tabTitle: "Next post",
      page: { ogTitle: "First post", canonical: "https://example.com/first", loadedAt: "https://example.com/first" },
    });
    expect(moved).toEqual({ address: "https://example.com/next", title: "Next post" });
  });

  test("a page that could not be read: its address and tab title", () => {
    expect(pageToSave({ url, tabTitle: "Post" })).toEqual({ address: url, title: "Post" });
  });

  test("a PDF by its file name, with no canonical", () => {
    const pdf = "https://example.com/papers/Deep%20Work.pdf";
    expect(pageToSave({ url: pdf, tabTitle: "Deep%20Work.pdf" })).toEqual({ address: pdf, title: "Deep Work.pdf" });
    expect(
      pageToSave({
        url: "https://example.com/view?id=9",
        tabTitle: "Chrome's PDF viewer",
        page: { contentType: "application/pdf", canonical: "https://example.com/x", ogTitle: "x" },
      }),
    ).toEqual({ address: "https://example.com/view?id=9", title: "view" });
  });

  // Not the raw address: it may hold a user name and password; Clew names it from the
  // clean one (GPT review 2026-12-03).
  test("no title at all: none, for Clew to name", () => {
    expect(pageToSave({ url: "https://u:p@example.com/x#y", tabTitle: "  ", page: { ogTitle: "" } })?.title).toBe("");
  });

  test("only http and https pages", () => {
    for (const other of ["chrome://settings", "file:///Users/me/a.html", "about:blank", "", undefined]) {
      expect(isSaveable(other)).toBe(false);
      expect(pageToSave({ url: other ?? "", tabTitle: "x" })).toBeUndefined();
    }
    expect(isSaveable("HTTP://example.com/a")).toBe(true);
  });
});

describe("the line after Save", () => {
  test("says what Clew did", () => {
    expect(saveMessageKey({ ok: true, saved: "added" })).toBe("savedToClew");
    expect(saveMessageKey({ ok: true, saved: "restored" })).toBe("savedToClew");
    expect(saveMessageKey({ ok: true, saved: "already" })).toBe("alreadyInClew");
    expect(saveMessageKey({ ok: true, saved: "alreadyRead" })).toBe("alreadyRead");
  });

  test("or why nothing was saved", () => {
    expect(saveMessageKey({ ok: false, problem: "unreachable" })).toBe("statusOpenClew");
    expect(saveMessageKey({ ok: false, problem: "revoked" })).toBe("statusRevoked");
    expect(saveMessageKey({ ok: false, problem: "unpaired" })).toBe("statusRevoked");
    expect(saveMessageKey({ ok: false, problem: "turnedOff" })).toBe("");
    expect(saveMessageKey({ ok: false, problem: "refused" })).toBe("saveFailed");
    expect(saveMessageKey(undefined)).toBe("saveFailed");
  });
});

describe("saving while Articles is off", () => {
  test("nothing is sent; another list off does not stop it", async () => {
    let sent = 0;
    const send = async () => ((sent += 1), { ok: true as const, saved: "added" as const });
    expect(await saveIfOn(["extension.articles"], send)).toEqual({ ok: false, problem: "turnedOff" });
    expect(sent).toBe(0);
    expect(await saveIfOn(["extension.x"], send)).toEqual({ ok: true, saved: "added" });
    expect(await saveIfOn(undefined, send)).toEqual({ ok: true, saved: "added" });
    expect(sent).toBe(2);
  });
});
