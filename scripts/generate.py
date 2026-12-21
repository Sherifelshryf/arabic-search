#!/usr/bin/env python3
"""Generate the SQL install script and the TypeScript/Python rule tables
from rules/rules.json, so every language uses exactly the same rules.

Run from anywhere:  python3 -I scripts/generate.py
"""
import json
import pathlib
import unicodedata

ROOT = pathlib.Path(__file__).resolve().parent.parent
RULES = json.loads((ROOT / "rules" / "rules.json").read_text(encoding="utf-8"))
VERSION = RULES["version"]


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
DELETE = STRIP + expand(RULES["delete"])
assert not set(MAP) & set(DELETE), "a character is both mapped and deleted"


def py_normalize(text: str) -> str:
    """Reference implementation used only to normalize the stopword list."""
    s = unicodedata.normalize("NFKC", text)
    dele = set(DELETE)
    s = "".join(MAP.get(c, c) for c in s if c not in dele)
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
sql_from = sql_u(map_from + "".join(DELETE))
sql_to = sql_u(map_to)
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
--    NFKC (fixes PDF presentation forms and lam-alef ligatures), folds
--    hamza/alef forms, alef maqsura, teh marbuta, Farsi letters and Arabic
--    digits, removes tashkeel, tatweel and invisible marks, collapses spaces
--    and lower-cases ASCII letters. Same output as the JS and Python helpers.
CREATE OR REPLACE FUNCTION arabic_normalize(input text)
RETURNS text
LANGUAGE sql IMMUTABLE STRICT PARALLEL SAFE
AS $fn$
  SELECT pg_catalog.lower(
           pg_catalog.btrim(
             pg_catalog.regexp_replace(
               pg_catalog.translate(
                 pg_catalog.normalize(input, 'NFKC'),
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
    AND NOT (w = ANY ({sql_stop}))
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
--    Returns NULL when nothing is left to search for (only stopwords).
CREATE OR REPLACE FUNCTION arabic_tsquery(query text, config regconfig DEFAULT 'pg_catalog.arabic')
RETURNS tsquery
LANGUAGE sql IMMUTABLE STRICT PARALLEL SAFE
SET search_path FROM CURRENT
AS $fn$
  SELECT CASE WHEN pg_catalog.cardinality(t) = 0 THEN NULL
              ELSE pg_catalog.websearch_to_tsquery(config, pg_catalog.array_to_string(t, ' '))
         END
  FROM (SELECT arabic_search_terms(query) AS t) s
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
    "export const STOPWORDS: readonly string[] = [" + ", ".join(js_str(w) for w in STOPWORDS) + "];",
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
    "STOPWORDS = frozenset([" + ", ".join(py_str(w) for w in STOPWORDS) + "])",
    "",
]
(ROOT / "python" / "arabic_search" / "_rules.py").write_text("\n".join(py), encoding="utf-8")

print(f"generated v{VERSION}: {len(MAP)} mapped chars, {len(DELETE)} deleted chars, {len(STOPWORDS)} stopwords")
