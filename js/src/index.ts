/**
 * arabic-search: the same Arabic search normalization as the SQL functions,
 * for JavaScript and TypeScript (browser, Node, Deno, Bun, edge). No dependencies.
 *
 * Use normalizeArabic() on both the stored text and the user's query, for
 * example before passing them to Fuse.js, MiniSearch, or a SQL LIKE.
 */
import { CONTEXT, DELETE_CHARS, MAP_FROM, MAP_TO, RULES_VERSION, STOPWORD_EDGE_PUNCTUATION, STOPWORDS, STRIP_CHARS } from "./rules.generated.js";

export { RULES_VERSION, STOPWORDS };

const MAP = new Map<string, string>();
for (let i = 0; i < MAP_FROM.length; i++) MAP.set(MAP_FROM[i], MAP_TO[i]);
const DELETE = new Set<string>(DELETE_CHARS);
const STRIP = new Set<string>(STRIP_CHARS);
const STOP = new Set<string>(STOPWORDS);
const CONTEXT_RE = CONTEXT.map(([p, r]) => [new RegExp(p, "g"), r] as const);

function lowerAscii(s: string): string {
  return s.replace(/[A-Z]/g, (c) => c.toLowerCase());
}

/** Fold Arabic spelling variants so that equivalent words compare equal. */
export function normalizeArabic(input: string): string {
  let s = "";
  for (const ch of input.normalize("NFKC")) if (!DELETE.has(ch)) s += ch;
  for (const [re, rep] of CONTEXT_RE) s = s.replace(re, rep);
  let out = "";
  for (const ch of s) out += MAP.get(ch) ?? ch;
  out = out.replace(/ {2,}/g, " ").replace(/^ +| +$/g, "");
  return lowerAscii(out);
}

/** Remove harakat, Quranic marks and tatweel only. Letters stay as they are. */
export function stripTashkeel(input: string): string {
  let out = "";
  for (const ch of input) if (!STRIP.has(ch)) out += ch;
  return out;
}

function stopwordKey(word: string): string {
  let start = 0;
  let end = word.length;
  while (start < end && STOPWORD_EDGE_PUNCTUATION.includes(word[start])) start++;
  while (end > start && STOPWORD_EDGE_PUNCTUATION.includes(word[end - 1])) end--;
  return word.slice(start, end);
}

/** Normalized query words with common Arabic and Egyptian stopwords removed. */
export function searchTerms(query: string): string[] {
  return normalizeArabic(query)
    .split(" ")
    .filter((w) => w !== "" && !STOP.has(stopwordKey(w)));
}
