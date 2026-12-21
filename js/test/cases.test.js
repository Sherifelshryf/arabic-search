import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { normalizeArabic, stripTashkeel, searchTerms } from "../dist/index.js";

const cases = JSON.parse(readFileSync(new URL("../../tests/cases.json", import.meta.url), "utf8"));

test("normalizeArabic matches the shared cases", () => {
  for (const [input, want, why] of cases.normalize) assert.equal(normalizeArabic(input), want, why);
});
test("stripTashkeel matches the shared cases", () => {
  for (const [input, want] of cases.strip_tashkeel) assert.equal(stripTashkeel(input), want);
});
test("searchTerms matches the shared cases", () => {
  for (const [input, want] of cases.search_terms) assert.deepEqual(searchTerms(input), want);
});
