#!/usr/bin/env python3
"""Generate the SQL install script and the TypeScript/Python rule tables
from rules/rules.json, so every language uses exactly the same rules.

Run from anywhere:  python3 -I scripts/generate.py
"""
import json
import pathlib
import re
import unicodedata

ROOT = pathlib.Path(__file__).resolve().parent.parent
RULES = json.loads((ROOT / "rules" / "rules.json").read_text(encoding="utf-8"))
VERSION = RULES["version"]
# Match only normalized punctuation at the edges of a stopword.
# Quotes and hyphens are query syntax, not part of this set.
STOPWORD_EDGE_PUNCTUATION = ",.;:!?()[]{}"


def ch(hexcode: str) -> str:
    return chr(int(hexcode, 16))


def expand(ranges):
    out = []
    for lo, hi in ranges:
        out.extend(chr(c) for c in range(int(lo, 16), int(hi, 16) + 1))
    return out


MAP = {}
for rule in RULES["map"]:
    for src in rule["from"]:
        MAP[ch(src)] = ch(rule["to"])

STRIP = expand(RULES["tashkeel"]) + expand(RULES["tatweel"])


def unu(text: str) -> str:
    """Expand \\uXXXX in a rules.json pattern into the real character."""
    return re.sub(r"\\u([0-9A-Fa-f]{4})", lambda m: chr(int(m.group(1), 16)), text)


CONTEXT = [(unu(r["pattern"]), unu(r["replace"])) for r in RULES.get("context", [])]
DELETE = STRIP + expand(RULES["delete"])
assert not set(MAP) & set(DELETE), "a character is both mapped and deleted"


def py_normalize(text: str) -> str:
    """Reference implementation used only to normalize the stopword list."""
    s = unicodedata.normalize("NFKC", text)
    dele = set(DELETE)
    s = "".join(c for c in s if c not in dele)
    for pat, rep in CONTEXT:
        s = re.sub(pat, rep, s)
    s = "".join(MAP.get(c, c) for c in s)
    while "  " in s:
        s = s.replace("  ", " ")
    s = s.strip(" ")
    return "".join(c.lower() if "A" <= c <= "Z" else c for c in s)


STOPWORDS = []
for w in RULES["stopwords"]:
    n = py_normalize(w)
    if n and n not in STOPWORDS:
        STOPWORDS.append(n)


# ---------- SQL ----------
def sql_u(s: str) -> str:
    """A U&'' literal that spells every non-ASCII-letter char as an escape."""
    parts = []
    for c in s:
        if c.isascii() and (c.isalnum() or c in " "):
            parts.append(c)
        else:
            parts.append("\\%04X" % ord(c))
    return "U&'" + "".join(parts) + "'"


map_from = "".join(MAP.keys())
map_to = "".join(MAP.values())
sql_delete = sql_u("".join(DELETE))
sql_from = sql_u(map_from)
sql_to = sql_u(map_to)

inner = "pg_catalog.translate(pg_catalog.normalize(input, 'NFKC'), " + sql_delete + ", '')"
for pat, rep in CONTEXT:
    inner = "pg_catalog.regexp_replace(" + inner + ", " + sql_u(pat) + ", " + sql_u(rep) + ", 'g')"
sql_core = inner
sql_strip = sql_u("".join(STRIP))
sql_stop = "ARRAY[" + ", ".join(sql_u(w) for w in STOPWORDS) + "]::text[]"

SQL = f"""-- arabic-search {VERSION}
-- Arabic-aware search for any PostgreSQL 13+ database (UTF8 encoding).
-- Plain SQL: no extension to compile, nothing to pay for. Works on self-hosted
-- Postgres and on hosted Postgres (Supabase, Neon, RDS and others).
--
-- GENERATED from rules/rules.json by scripts/generate.py. Do not edit by hand.
-- License: MIT.
--
-- Install:   psql -d yourdb -f arabic_search.sql
-- Functions are created in the first schema on your search_path (usually public).
-- Functions that call each other remember that search_path (SET search_path
-- FROM CURRENT), because PostgreSQL 17+ builds indexes with a restricted one.

-- 1. arabic_normalize(text): the one function everything else builds on.
--    NFKC (fixes PDF presentation forms and lam-alef ligatures), removes
--    tashkeel, tatweel and invisible marks, unifies hamza spellings that
--    depend on the next letter (مسئول = مسؤول, شيء = شئ), folds hamza/alef
--    forms, alef maqsura, teh marbuta, Farsi letters and Arabic digits, collapses spaces
--    and lower-cases ASCII letters. Same output as the JS and Python helpers.
CREATE OR REPLACE FUNCTION arabic_normalize(input text)
RETURNS text
LANGUAGE sql IMMUTABLE STRICT PARALLEL SAFE
AS $fn$
  SELECT pg_catalog.lower(
           pg_catalog.btrim(
             pg_catalog.regexp_replace(
               pg_catalog.translate(
                 {sql_core},
                 {sql_from},
                 {sql_to}),
               ' {{2,}}', ' ', 'g'),
             ' ')
           COLLATE "C")
$fn$;

-- 2. arabic_strip_tashkeel(text): only removes harakat/Quranic marks and
--    tatweel. Letters are left as they are. Handy for display or light matching.
CREATE OR REPLACE FUNCTION arabic_strip_tashkeel(input text)
RETURNS text
LANGUAGE sql IMMUTABLE STRICT PARALLEL SAFE
AS $fn$
  SELECT pg_catalog.translate(input, {sql_strip}, '')
$fn$;

-- 3. arabic_search_terms(text): normalized query words with common Arabic
--    (and Egyptian) stopwords removed, so "مطاعم في القاهرة" does not require
--    every result to contain "في".
CREATE OR REPLACE FUNCTION arabic_search_terms(query text)
RETURNS text[]
LANGUAGE sql IMMUTABLE STRICT PARALLEL SAFE
SET search_path FROM CURRENT
AS $fn$
  SELECT coalesce(pg_catalog.array_agg(w ORDER BY n), '{{}}'::text[])
  FROM pg_catalog.unnest(pg_catalog.string_to_array(arabic_normalize(query), ' '))
       WITH ORDINALITY AS t(w, n)
  WHERE w <> ''
    AND NOT (pg_catalog.btrim(w, {sql_u(STOPWORD_EDGE_PUNCTUATION)}) = ANY ({sql_stop}))
$fn$;

-- 4. arabic_tsvector(text [, config]): what you index for full-text search.
--    Default config is Postgres's built-in 'arabic' stemmer; pass 'simple'
--    for mixed Arabic/English text without stemming.
CREATE OR REPLACE FUNCTION arabic_tsvector(doc text, config regconfig DEFAULT 'pg_catalog.arabic')
RETURNS tsvector
LANGUAGE sql IMMUTABLE STRICT PARALLEL SAFE
SET search_path FROM CURRENT
AS $fn$
  SELECT pg_catalog.to_tsvector(config, arabic_normalize(doc))
$fn$;

-- 5. arabic_tsquery(text [, config]): turns what a user typed into a query.
--    Supports web-search syntax: "exact phrase", or, -exclude.
--    Preserve words inside quotes. Return NULL if only unquoted stopwords remain.
CREATE OR REPLACE FUNCTION arabic_tsquery(query text, config regconfig DEFAULT 'pg_catalog.arabic')
RETURNS tsquery
LANGUAGE sql IMMUTABLE STRICT PARALLEL SAFE
SET search_path FROM CURRENT
AS $fn$
  -- An odd number of earlier quotes means the current token is in a phrase.
  -- Keep quote-bearing tokens intact for websearch_to_tsquery to parse.
  WITH tokens AS (
    SELECT w, n,
           pg_catalog.sum(pg_catalog.length(w) - pg_catalog.length(pg_catalog.replace(w, '"', '')))
             OVER (ORDER BY n ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING) AS earlier_quotes
    FROM pg_catalog.unnest(pg_catalog.string_to_array(arabic_normalize(query), ' '))
         WITH ORDINALITY AS t(w, n)
    WHERE w <> ''
  )
  SELECT pg_catalog.websearch_to_tsquery(config, pg_catalog.string_agg(w, ' ' ORDER BY n))
  FROM tokens
  WHERE coalesce(earlier_quotes, 0) % 2 = 1
     OR pg_catalog.strpos(w, '"') > 0
     OR NOT (pg_catalog.btrim(w, {sql_u(STOPWORD_EDGE_PUNCTUATION)}) = ANY ({sql_stop}))
$fn$;

-- 6. arabic_prefix_tsquery(text [, config]): for search-as-you-type. Every
--    word becomes a prefix match, so "المدر" finds "المدرسة".
--    Returns NULL when nothing is left to search for.
CREATE OR REPLACE FUNCTION arabic_prefix_tsquery(query text, config regconfig DEFAULT 'pg_catalog.arabic')
RETURNS tsquery
LANGUAGE sql IMMUTABLE STRICT PARALLEL SAFE
SET search_path FROM CURRENT
AS $fn$
  -- Each typed word w becomes (w:* | w-without-"al"-prefix:*), because the
  -- stemmer drops the article from whole words but not from short fragments.
  SELECT pg_catalog.to_tsquery(config,
           pg_catalog.string_agg(
             '(' || pg_catalog.quote_literal(w) || ':* | '
                 || pg_catalog.quote_literal(
                      CASE WHEN pg_catalog.length(bare) >= 2 THEN bare ELSE w END)
                 || ':*)',
             ' & ' ORDER BY n))
  FROM (
    SELECT w, n,
           pg_catalog.regexp_replace(w, {sql_u('^(و|ف|ب|ك)?(ال|لل)')}, '') AS bare
    FROM (
      SELECT pg_catalog.regexp_replace(w, '[!-/:-@\\[-`{{-~]', '', 'g') AS w, n
      FROM pg_catalog.unnest(arabic_search_terms(query)) WITH ORDINALITY AS t(w, n)
    ) a
    WHERE w <> ''
  ) s
  HAVING pg_catalog.count(*) > 0
$fn$;
"""

(ROOT / "sql" / "arabic_search.sql").write_text(SQL, encoding="utf-8")

UNINSTALL = """-- Removes everything arabic_search.sql created. Drop any index that uses
-- these functions first, or add CASCADE to the lines below.
DROP FUNCTION IF EXISTS arabic_prefix_tsquery(text, regconfig);
DROP FUNCTION IF EXISTS arabic_tsquery(text, regconfig);
DROP FUNCTION IF EXISTS arabic_tsvector(text, regconfig);
DROP FUNCTION IF EXISTS arabic_search_terms(text);
DROP FUNCTION IF EXISTS arabic_strip_tashkeel(text);
DROP FUNCTION IF EXISTS arabic_normalize(text);
"""
(ROOT / "sql" / "uninstall.sql").write_text(UNINSTALL, encoding="utf-8")


# ---------- TypeScript ----------
def js_str(s: str) -> str:
    return '"' + "".join("\\u%04X" % ord(c) if not (c.isascii() and c.isalnum()) else c for c in s) + '"'


ts = [
    "// GENERATED from rules/rules.json by scripts/generate.py. Do not edit by hand.",
    f'export const RULES_VERSION = "{VERSION}";',
    f"export const MAP_FROM = {js_str(map_from)};",
    f"export const MAP_TO = {js_str(map_to)};",
    f"export const DELETE_CHARS = {js_str(''.join(DELETE))};",
    f"export const STRIP_CHARS = {js_str(''.join(STRIP))};",
    f"export const STOPWORD_EDGE_PUNCTUATION = {js_str(STOPWORD_EDGE_PUNCTUATION)};",
    "export const STOPWORDS: readonly string[] = [" + ", ".join(js_str(w) for w in STOPWORDS) + "];",
    "export const CONTEXT: ReadonlyArray<readonly [string, string]> = [" + ", ".join("[" + js_str(p) + ", " + js_str(r) + "]" for p, r in CONTEXT) + "];",
    "",
]
(ROOT / "js" / "src" / "rules.generated.ts").write_text("\n".join(ts), encoding="utf-8")


# ---------- Python ----------
def py_str(s: str) -> str:
    return '"' + "".join("\\u%04X" % ord(c) if not (c.isascii() and c.isalnum()) else c for c in s) + '"'


py = [
    "# GENERATED from rules/rules.json by scripts/generate.py. Do not edit by hand.",
    f'RULES_VERSION = "{VERSION}"',
    f"MAP_FROM = {py_str(map_from)}",
    f"MAP_TO = {py_str(map_to)}",
    f"DELETE_CHARS = {py_str(''.join(DELETE))}",
    f"STRIP_CHARS = {py_str(''.join(STRIP))}",
    f"STOPWORD_EDGE_PUNCTUATION = {py_str(STOPWORD_EDGE_PUNCTUATION)}",
    "STOPWORDS = frozenset([" + ", ".join(py_str(w) for w in STOPWORDS) + "])",
    "CONTEXT = (" + "".join("(" + py_str(p) + ", " + py_str(r) + "), " for p, r in CONTEXT) + ")",
    "",
]
(ROOT / "python" / "arabic_search" / "_rules.py").write_text("\n".join(py), encoding="utf-8")

print(f"generated v{VERSION}: {len(MAP)} mapped chars, {len(DELETE)} deleted chars, {len(STOPWORDS)} stopwords")
