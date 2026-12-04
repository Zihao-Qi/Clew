import { expect, test } from "bun:test";
import { asPairingCode } from "../src/pairing-code";

test("a pairing code is shown as Clew shows it while typed", () => {
  expect(asPairingCode("123")).toBe("123");
  expect(asPairingCode("1234")).toBe("123 4");
  expect(asPairingCode("123456")).toBe("123 456");
  expect(asPairingCode("12-34 56789")).toBe("123 456"); // pasted: digits only, six at most
  expect(asPairingCode("")).toBe("");
});
