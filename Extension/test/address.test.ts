import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { articleKey, siteOf, siteOrigins } from "../src/address";

const cases = JSON.parse(readFileSync(new URL("../../Contract/v1/article-keys.json", import.meta.url), "utf8")).keys as {
  address: string;
  key: string | null;
}[];

describe("article keys", () => {
  test("match Clew's for every shared case", () => {
    expect(cases.length).toBeGreaterThanOrEqual(10);
    for (const c of cases) expect([c.address, articleKey(c.address) ?? null]).toEqual([c.address, c.key]);
  });

  test("a site is its host without www., another subdomain another site", () => {
    expect(siteOf("https://www.Medium.com/p/1")).toBe("medium.com");
    expect(siteOf("https://foo.substack.com/p/1")).toBe("foo.substack.com");
    expect(siteOf("file:///x")).toBeUndefined();
    expect(siteOrigins("medium.com")).toEqual(["*://medium.com/*", "*://www.medium.com/*"]);
  });
});
