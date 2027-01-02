#!/usr/bin/env python3
"""Generate the SQL install script and the TypeScript/Python rule tables
from rules/rules.json, so every language uses exactly the same rules.

Run from anywhere:  python3 -I scripts/generate.py
"""
import csv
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
# Deleted before NFKC, which would turn each of these into a space plus a mark.
DELETE_BEFORE_NFKC = expand(RULES["isolated_tashkeel"])
assert not set(MAP) & set(DELETE), "a character is both mapped and deleted"


def py_normalize(text: str) -> str:
    """Reference implementation used only to normalize the stopword list."""
    before = set(DELETE_BEFORE_NFKC)
    s = unicodedata.normalize("NFKC", "".join(c for c in text if c not in before))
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
sql_delete_before = sql_u("".join(DELETE_BEFORE_NFKC))
sql_from = sql_u(map_from)
sql_to = sql_u(map_to)

inner = "pg_catalog.translate(input, " + sql_delete_before + ", '')"
inner = "pg_catalog.translate(pg_catalog.normalize(" + inner + ", 'NFKC'), " + sql_delete + ", '')"
for pat, rep in CONTEXT:
    inner = "pg_catalog.regexp_replace(" + inner + ", " + sql_u(pat) + ", " + sql_u(rep) + ", 'g')"
sql_core = inner
sql_strip = sql_u("".join(STRIP))
# Where a digit and an Arabic letter touch, in text that is already normalized.
NUMBER_EDGE = "(?<=[0-9])(?=[ء-ي])|(?<=[ء-ي])(?=[0-9])"


def sql_split_numbers(text: str) -> str:
    """SQL that puts a space between a number and the Arabic word stuck to it."""
    return "pg_catalog.regexp_replace(" + text + ", " + sql_u(NUMBER_EDGE) + ", ' ', 'g')"


# In a query, a word with a minus gets a comma instead of a space. Postgres then
# reads the parts as one phrase, so the minus leaves out all of it.
sql_minus_edge = sql_u("(?<=(^| )-[^ ]*)(" + NUMBER_EDGE + ")")
sql_query_text = sql_split_numbers(
    "pg_catalog.regexp_replace(arabic_normalize(query), " + sql_minus_edge + ", ',', 'g')")
# While someone types, punctuation splits words, as it does in the stored text.
# Postgres stores 12.5 as one word and the end of covid-19 as -19, so a dot
# between two digits stays, and so does a minus in front of a digit. A comma
# before the last one or two digits stays too: 1,25 can become 1,250.
sql_prefix_text = "pg_catalog.replace(pg_catalog.regexp_replace(" + sql_split_numbers("arabic_normalize(query)") + \
    r", '[!-+/:-@\[-`{-~]|(?<![0-9]),|,(?![0-9]{1,2}$)|-(?![0-9])|(?<![0-9])\.|\.(?![0-9])', ' ', 'g'), '-', ' -')"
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
--    tatweel. Letters are left as they are. NFC first, so a letter and the
--    hamza mark stored after it (some file names from a Mac) stay one letter.
--    Handy for display or light matching.
CREATE OR REPLACE FUNCTION arabic_strip_tashkeel(input text)
RETURNS text
LANGUAGE sql IMMUTABLE STRICT PARALLEL SAFE
AS $fn$
  SELECT pg_catalog.translate(pg_catalog.normalize(input, 'NFC'), {sql_strip}, '')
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
--    A number stuck to an Arabic word is split from it: 1500جنيه is two words.
CREATE OR REPLACE FUNCTION arabic_tsvector(doc text, config regconfig DEFAULT 'pg_catalog.arabic')
RETURNS tsvector
LANGUAGE sql IMMUTABLE STRICT PARALLEL SAFE
SET search_path FROM CURRENT
AS $fn$
  SELECT pg_catalog.to_tsvector(config, {sql_split_numbers('arabic_normalize(doc)')})
$fn$;

-- 5. arabic_tsquery(text [, config]): turns what a user typed into a query.
--    Supports web-search syntax: "exact phrase", or, -exclude.
--    Preserve words inside quotes. Return NULL if only unquoted stopwords
--    or punctuation (a lone quote or minus while typing) remain.
--    An unquoted "or" left dangling by stopword removal (first, last, or
--    right after another "or") is dropped, not searched as a word.
--    A word also finds itself with "al" in front, and the other way round.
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
    FROM pg_catalog.unnest(pg_catalog.string_to_array({sql_query_text}, ' '))
         WITH ORDINALITY AS t(w, n)
    WHERE w <> ''
  ), kept AS (
    SELECT w, n, earlier_quotes,
           -- Previous meaningful token (punctuation-only tokens skipped, so
           -- "or ( or" still counts as two "or"s in a row).
           pg_catalog.max(n) FILTER (
             WHERE pg_catalog.btrim(w, {sql_u(STOPWORD_EDGE_PUNCTUATION + '"-/')}) <> '')
             OVER (ORDER BY n ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING) AS prev_n,
           -- Is there a searchable word (not a dangling "or", not punctuation)
           -- before / after this token, once stopwords are gone?
           pg_catalog.bool_or(NOT (w = 'or' AND coalesce(earlier_quotes, 0) % 2 = 0)
                              AND pg_catalog.btrim(w, {sql_u(STOPWORD_EDGE_PUNCTUATION + '"-/')}) <> '')
             OVER (ORDER BY n ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING) AS word_before,
           pg_catalog.bool_or(NOT (w = 'or' AND coalesce(earlier_quotes, 0) % 2 = 0)
                              AND pg_catalog.btrim(w, {sql_u(STOPWORD_EDGE_PUNCTUATION + '"-/')}) <> '')
             OVER (ORDER BY n ROWS BETWEEN 1 FOLLOWING AND UNBOUNDED FOLLOWING) AS word_after
    FROM tokens
    WHERE coalesce(earlier_quotes, 0) % 2 = 1
       OR pg_catalog.strpos(w, '"') > 0
       OR NOT (pg_catalog.btrim(w, {sql_u(STOPWORD_EDGE_PUNCTUATION)}) = ANY ({sql_stop}))
  ), typed AS (
    SELECT pg_catalog.string_agg(kept.w, ' ' ORDER BY kept.n) AS txt
    FROM kept
    LEFT JOIN kept prev ON prev.n = kept.prev_n
    WHERE NOT (kept.w = 'or' AND coalesce(kept.earlier_quotes, 0) % 2 = 0
               AND (NOT coalesce(kept.word_before, false)
                    OR NOT coalesce(kept.word_after, false)
                    OR (prev.w = 'or' AND coalesce(prev.earlier_quotes, 0) % 2 = 0)))
    HAVING pg_catalog.bool_or(pg_catalog.btrim(kept.w, {sql_u(STOPWORD_EDGE_PUNCTUATION + '"-')}) <> '')
  ), base AS (
    SELECT txt, pg_catalog.websearch_to_tsquery(config, txt) AS q FROM typed
  ),
  -- The stemmer often gives a word and the same word with "al" in front two
  -- different stems, so each Arabic word looks for both. Skipped when the
  -- config doesn't stem Arabic ('simple').
  words AS (
    SELECT DISTINCT w,
           pg_catalog.regexp_replace(w, {sql_u('^(ال|بال|كال|لل)(?=.{3})')}, '') AS bare
    FROM base, pg_catalog.regexp_split_to_table(txt, {sql_u('[^ء-ي]+')}) AS w
    WHERE pg_catalog.length(w) >= 3
      AND pg_catalog.to_tsvector(config, {sql_u('السياره')})
          <> pg_catalog.to_tsvector('pg_catalog.simple', {sql_u('السياره')})
  ), stems AS (
    SELECT pg_catalog.quote_literal(own.v[1]) AS lexeme,
           '( ' || pg_catalog.string_agg(DISTINCT pg_catalog.quote_literal(form.v[1]), ' | ') || ' )' AS either
    FROM words
    CROSS JOIN LATERAL (SELECT pg_catalog.tsvector_to_array(pg_catalog.to_tsvector(config, w)) AS v) own
    CROSS JOIN LATERAL (
      SELECT pg_catalog.tsvector_to_array(pg_catalog.to_tsvector(config, f)) AS v
      FROM pg_catalog.unnest(ARRAY[w, bare, {sql_u('ال')} || w, {sql_u('ال')} || bare]) AS f) form
    WHERE pg_catalog.cardinality(own.v) = 1 AND pg_catalog.cardinality(form.v) = 1
    GROUP BY 1
  )
  -- Swap each word in the finished query for its stems. Everything between
  -- the words (&, |, !, <->) stays as Postgres wrote it.
  SELECT coalesce(
           (SELECT pg_catalog.string_agg(coalesce(s.either, t.m[1], t.m[2]), '' ORDER BY t.n)::tsquery
            FROM pg_catalog.regexp_matches(q::text, '(''(?:[^'']|'''')*'')|([^'']+)', 'g')
                 WITH ORDINALITY AS t(m, n)
            LEFT JOIN stems s ON s.lexeme = t.m[1]),
           q)
  FROM base
  WHERE pg_catalog.numnode(q) > 0
$fn$;

-- 6. arabic_prefix_tsquery(text [, config]): for search-as-you-type. Every
--    word becomes a prefix match, so "المدر" finds "المدرسة".
--    Returns NULL when nothing is left to search for.
CREATE OR REPLACE FUNCTION arabic_prefix_tsquery(query text, config regconfig DEFAULT 'pg_catalog.arabic')
RETURNS tsquery
LANGUAGE sql IMMUTABLE STRICT PARALLEL SAFE
SET search_path FROM CURRENT
AS $fn$
  -- Each typed word w becomes (w:* | w-without-"al":* | "al"-and-w:*), because
  -- the stemmer drops the article from whole words but not from short fragments,
  -- and can give a word a different stem when it has the article.
  -- A number with a minus in front is searched with and without it. So is a
  -- number with a comma that can still become a price, such as 1,25.
  SELECT pg_catalog.to_tsquery(config,
           pg_catalog.string_agg(
             '(' || pg_catalog.quote_literal(w) || ':* | '
                 || pg_catalog.quote_literal(
                      CASE WHEN bare <> '' THEN bare ELSE w END)
                 || ':* | '
                 || pg_catalog.quote_literal(
                      CASE WHEN bare ~ {sql_u('^[ء-ي]{3}')} THEN {sql_u('ال')} || bare
                           ELSE pg_catalog.replace(w, ',', '') END)
                 || ':*'
                 || CASE WHEN bare = w
                           AND w ~ {sql_u('^[فبوكس][ء-ي]{3,}$')}
                           AND pg_catalog.to_tsvector(config, {sql_u('السياره')})
                               <> pg_catalog.to_tsvector('pg_catalog.simple', {sql_u('السياره')})
                         THEN ' | ' || pg_catalog.quote_literal(pg_catalog.substr(w, 2)) || ':*'
                         ELSE '' END
                 || ')',
             ' & ' ORDER BY n))
  FROM (
    SELECT w, n,
           pg_catalog.regexp_replace(w, {sql_u('^(-|(و|ف|ب|ك)?(ال|لل))|,')}, '', 'g') AS bare
    FROM pg_catalog.unnest(arabic_search_terms({sql_prefix_text})) WITH ORDINALITY AS t(w, n)
  ) s
  HAVING pg_catalog.count(*) > 0
$fn$;
"""

(ROOT / "sql" / "arabic_search.sql").write_text(SQL, encoding="utf-8")

UNINSTALL = """-- Removes everything arabic_search.sql created. Drop any index that uses
-- these functions first, or add CASCADE to the lines below.
-- The plurals add-on goes too, including any words you added to its list.
DROP FUNCTION IF EXISTS arabic_plural_tsquery(text, regconfig);
DROP FUNCTION IF EXISTS arabic_plural_groups(regconfig);
DROP TABLE IF EXISTS arabic_search_plurals;
DROP FUNCTION IF EXISTS arabic_plural_stems(text, regconfig);
DROP FUNCTION IF EXISTS arabic_prefix_tsquery(text, regconfig);
DROP FUNCTION IF EXISTS arabic_tsquery(text, regconfig);
DROP FUNCTION IF EXISTS arabic_tsvector(text, regconfig);
DROP FUNCTION IF EXISTS arabic_search_terms(text);
DROP FUNCTION IF EXISTS arabic_strip_tashkeel(text);
DROP FUNCTION IF EXISTS arabic_normalize(text);
"""
(ROOT / "sql" / "uninstall.sql").write_text(UNINSTALL, encoding="utf-8")


# ---------- Plurals add-on (sql/arabic_search_plurals.sql) ----------
# Optional: lets a search for مطاعم also find مطعم, and the other way round.
# The word list is data in rules/synonyms.csv (two columns, singular and plural,
# no header). The SQL file creates a table, loads the list into it and adds a
# query function. The normalize and tsvector functions are not touched, so
# existing indexes stay valid.
PLURALS_CSV = ROOT / "rules" / "synonyms.csv"
plural_pairs = []
if PLURALS_CSV.exists():
    with PLURALS_CSV.open(encoding="utf-8", newline="") as f:
        for lineno, row in enumerate(csv.reader(f), 1):
            if not row or not "".join(row).strip() or row[0].lstrip().startswith("#"):
                continue
            if len(row) != 2 or not row[0].strip() or not row[1].strip():
                raise SystemExit(f"{PLURALS_CSV.name} line {lineno}: expected 2 columns (singular,plural), got {row!r}")
            pair = (row[0].strip(), row[1].strip())
            if pair not in plural_pairs:
                plural_pairs.append(pair)


def sql_text(s: str) -> str:
    return "'" + s.replace("'", "''") + "'"


plural_rows = ",\n".join(f"  ({sql_text(a)}, {sql_text(b)})" for a, b in plural_pairs)
plural_insert = (
    "INSERT INTO arabic_search_plurals (singular, plural) VALUES\n" + plural_rows + "\nON CONFLICT DO NOTHING;\n"
    if plural_pairs else "-- (no word list found in rules/synonyms.csv when this file was generated)\n"
)

PLURALS_SQL = f"""-- arabic-search {VERSION}: plurals add-on (optional).
-- Lets a search for مطاعم also find مطعم, and the other way round.
-- Install sql/arabic_search.sql first, then:   psql -d yourdb -f arabic_search_plurals.sql
--
-- GENERATED by scripts/generate.py from rules/synonyms.csv. Do not edit by hand.
-- Running it again is safe: it adds missing words and keeps the ones you added.
-- License: MIT.

-- 1. arabic_plural_stems(word, config): the stems Postgres gives a word, alone
--    and with ال, وال and بال in front. Postgres's arabic stemmer doesn't always
--    give the same stem for مدرسة and المدرسة, so all of them are kept.
--    A form that stems to more than one word, or to a stopword, is skipped.
CREATE OR REPLACE FUNCTION arabic_plural_stems(word text, config regconfig)
RETURNS text[]
LANGUAGE sql IMMUTABLE STRICT PARALLEL SAFE
SET search_path FROM CURRENT
AS $fn$
  SELECT COALESCE(pg_catalog.array_agg(DISTINCT l.v[1]), '{{}}')
  FROM pg_catalog.unnest(ARRAY['', U&'\\0627\\0644', U&'\\0648\\0627\\0644', U&'\\0628\\0627\\0644']) AS a(prefix)
  CROSS JOIN LATERAL (SELECT pg_catalog.tsvector_to_array(
                        pg_catalog.to_tsvector(config, arabic_normalize(a.prefix || word))) AS v) l
  WHERE pg_catalog.cardinality(l.v) = 1
$fn$;

-- 2. The word list. Add your own pairs any time:
--      INSERT INTO arabic_search_plurals VALUES ('دكان', 'دكاكين');
--    To see what a pair matches:
--      SELECT * FROM arabic_search_plurals WHERE singular = 'مطعم';
--    The stems are worked out once, when a row is added, so a search doesn't
--    have to do it again for every word.
CREATE TABLE IF NOT EXISTS arabic_search_plurals (
  singular text NOT NULL,
  plural   text NOT NULL,
  lexemes  text[] GENERATED ALWAYS AS (
             arabic_plural_stems(singular, 'pg_catalog.arabic')
             || arabic_plural_stems(plural, 'pg_catalog.arabic')) STORED,
  PRIMARY KEY (singular, plural)
);

{plural_insert}
-- After you update arabic_search.sql, run this file again: this line works the
-- stems out again with the new rules.
UPDATE arabic_search_plurals SET singular = singular;

-- 3. arabic_plural_groups([config]): one row per pair, with its stems.
CREATE OR REPLACE FUNCTION arabic_plural_groups(config regconfig DEFAULT 'pg_catalog.arabic')
RETURNS SETOF text[]
LANGUAGE sql STABLE STRICT PARALLEL SAFE
SET search_path FROM CURRENT
AS $fn$
  SELECT CASE WHEN config = 'pg_catalog.arabic'::regconfig THEN p.lexemes
              ELSE arabic_plural_stems(p.singular, config) || arabic_plural_stems(p.plural, config) END
  FROM arabic_search_plurals p
$fn$;

-- 4. arabic_plural_tsquery(text [, config]): like arabic_tsquery, but each
--    word in the list also matches its singular or plural. Use it with the
--    same index you already have:
--      WHERE arabic_tsvector(name) @@ arabic_plural_tsquery('مطاعم')
--    STABLE, not IMMUTABLE, because it reads the word list. That is fine in a
--    WHERE clause and still uses the index; don't put it inside an index.
--    Works in two passes so a word that was just added isn't expanded again:
--    each listed word becomes a private marker, then each marker becomes the
--    word OR the other words in its groups.
CREATE OR REPLACE FUNCTION arabic_plural_tsquery(query text, config regconfig DEFAULT 'pg_catalog.arabic')
RETURNS tsquery
LANGUAGE sql STABLE STRICT PARALLEL SAFE
SET search_path FROM CURRENT
AS $fn$
  SELECT pg_catalog.ts_rewrite(
           pg_catalog.ts_rewrite(b.q, pg_catalog.format($q$
             SELECT pg_catalog.quote_literal(m.x)::tsquery,
                    pg_catalog.quote_literal(U&'\\E000' || m.x)::tsquery
             FROM (SELECT DISTINCT x FROM arabic_plural_groups(%1$L) g, pg_catalog.unnest(g) x
                   WHERE x = ANY (%2$L::text[])) m
             $q$, config, w.words)),
           pg_catalog.format($q$
             SELECT pg_catalog.quote_literal(U&'\\E000' || x)::tsquery,
                    pg_catalog.string_agg(DISTINCT pg_catalog.quote_literal(y), ' | ')::tsquery
             FROM arabic_plural_groups(%1$L) g, pg_catalog.unnest(g) x, pg_catalog.unnest(g) y
             WHERE g && %2$L::text[] AND x = ANY (%2$L::text[])
             GROUP BY x
             $q$, config, w.words))
  FROM (SELECT arabic_tsquery(query, config) AS q) b
  -- The words in the query, so only the pairs it uses are looked at.
  CROSS JOIN LATERAL (
    SELECT ARRAY(SELECT pg_catalog.replace(m[1], '''''', '''')
                 FROM pg_catalog.regexp_matches(b.q::text, '''((?:[^'']|'''')*)''', 'g') AS m) AS words
  ) w
$fn$;
"""
(ROOT / "sql" / "arabic_search_plurals.sql").write_text(PLURALS_SQL, encoding="utf-8")


# ---------- TypeScript ----------
def js_str(s: str) -> str:
    return '"' + "".join("\\u%04X" % ord(c) if not (c.isascii() and c.isalnum()) else c for c in s) + '"'


ts = [
    "// GENERATED from rules/rules.json by scripts/generate.py. Do not edit by hand.",
    f'export const RULES_VERSION = "{VERSION}";',
    f"export const MAP_FROM = {js_str(map_from)};",
    f"export const MAP_TO = {js_str(map_to)};",
    f"export const DELETE_BEFORE_NFKC = {js_str(''.join(DELETE_BEFORE_NFKC))};",
    f"export const DELETE_CHARS = {js_str(''.join(DELETE))};",
    f"export const STRIP_CHARS = {js_str(''.join(STRIP))};",
    f"export const STOPWORD_EDGE_PUNCTUATION = {js_str(STOPWORD_EDGE_PUNCTUATION)};",
    "export const STOPWORDS: readonly string[] = [" + ", ".join(js_str(w) for w in STOPWORDS) + "];",
    "export const CONTEXT: ReadonlyArray<readonly [string, string]> = [" + ", ".join("[" + js_str(p) + ", " + js_str(r.replace("\\", "$")) + "]" for p, r in CONTEXT) + "];",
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
    f"DELETE_BEFORE_NFKC = {py_str(''.join(DELETE_BEFORE_NFKC))}",
    f"DELETE_CHARS = {py_str(''.join(DELETE))}",
    f"STRIP_CHARS = {py_str(''.join(STRIP))}",
    f"STOPWORD_EDGE_PUNCTUATION = {py_str(STOPWORD_EDGE_PUNCTUATION)}",
    "STOPWORDS = frozenset([" + ", ".join(py_str(w) for w in STOPWORDS) + "])",
    "CONTEXT = (" + "".join("(" + py_str(p) + ", " + py_str(r) + "), " for p, r in CONTEXT) + ")",
    "",
]
(ROOT / "python" / "arabic_search" / "_rules.py").write_text("\n".join(py), encoding="utf-8")

print(f"generated v{VERSION}: {len(MAP)} mapped chars, {len(DELETE)} deleted chars, {len(STOPWORDS)} stopwords, {len(plural_pairs)} plural pairs")
