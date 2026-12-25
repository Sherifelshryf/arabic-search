-- arabic-search 0.4.1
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
                 pg_catalog.regexp_replace(pg_catalog.regexp_replace(pg_catalog.translate(pg_catalog.normalize(input, 'NFKC'), U&'\064B\064C\064D\064E\064F\0650\0651\0652\0653\0654\0655\0656\0657\0658\0659\065A\065B\065C\065D\065E\065F\0670\06D6\06D7\06D8\06D9\06DA\06DB\06DC\06DF\06E0\06E1\06E2\06E3\06E4\06E5\06E6\06E7\06E8\06EA\06EB\06EC\06ED\08D3\08D4\08D5\08D6\08D7\08D8\08D9\08DA\08DB\08DC\08DD\08DE\08DF\08E0\08E1\08E3\08E4\08E5\08E6\08E7\08E8\08E9\08EA\08EB\08EC\08ED\08EE\08EF\08F0\08F1\08F2\08F3\08F4\08F5\08F6\08F7\08F8\08F9\08FA\08FB\08FC\08FD\08FE\08FF\0640\0674\00AD\061C\200B\200C\200D\200E\200F\202A\202B\202C\202D\202E\2066\2067\2068\2069\FEFF', ''), U&'\005B\0626\0621\005D\0028\003F\003D\0648\0029', U&'\0648', 'g'), U&'\064A\005B\0621\0626\005D\0028\003F\003D\005B\005E\0621\002D\064A\005D\007C\0024\0029', U&'\064A', 'g'),
                 U&'\0622\0623\0625\0671\0672\0673\0649\06CC\0626\0624\0629\06C0\06C1\06D5\06A9\06AA\0660\06F0\0661\06F1\0662\06F2\0663\06F3\0664\06F4\0665\06F5\0666\06F6\0667\06F7\0668\06F8\0669\06F9\060C\066C\061B\061F\066A\066B\0009\000A\000B\000C\000D\00AB\00BB\201C\201D\201E\06A4\067E',
                 U&'\0627\0627\0627\0627\0627\0627\064A\064A\064A\0648\0647\0647\0647\0647\0643\064300112233445566778899\002C\002C\003B\003F\0025\002E     \0022\0022\0022\0022\0022\0641\0628'),
               ' {2,}', ' ', 'g'),
             ' ')
           COLLATE "C")
$fn$;

-- 2. arabic_strip_tashkeel(text): only removes harakat/Quranic marks and
--    tatweel. Letters are left as they are. Handy for display or light matching.
CREATE OR REPLACE FUNCTION arabic_strip_tashkeel(input text)
RETURNS text
LANGUAGE sql IMMUTABLE STRICT PARALLEL SAFE
AS $fn$
  SELECT pg_catalog.translate(input, U&'\064B\064C\064D\064E\064F\0650\0651\0652\0653\0654\0655\0656\0657\0658\0659\065A\065B\065C\065D\065E\065F\0670\06D6\06D7\06D8\06D9\06DA\06DB\06DC\06DF\06E0\06E1\06E2\06E3\06E4\06E5\06E6\06E7\06E8\06EA\06EB\06EC\06ED\08D3\08D4\08D5\08D6\08D7\08D8\08D9\08DA\08DB\08DC\08DD\08DE\08DF\08E0\08E1\08E3\08E4\08E5\08E6\08E7\08E8\08E9\08EA\08EB\08EC\08ED\08EE\08EF\08F0\08F1\08F2\08F3\08F4\08F5\08F6\08F7\08F8\08F9\08FA\08FB\08FC\08FD\08FE\08FF\0640', '')
$fn$;

-- 3. arabic_search_terms(text): normalized query words with common Arabic
--    (and Egyptian) stopwords removed, so "مطاعم في القاهرة" does not require
--    every result to contain "في".
CREATE OR REPLACE FUNCTION arabic_search_terms(query text)
RETURNS text[]
LANGUAGE sql IMMUTABLE STRICT PARALLEL SAFE
SET search_path FROM CURRENT
AS $fn$
  SELECT coalesce(pg_catalog.array_agg(w ORDER BY n), '{}'::text[])
  FROM pg_catalog.unnest(pg_catalog.string_to_array(arabic_normalize(query), ' '))
       WITH ORDINALITY AS t(w, n)
  WHERE w <> ''
    AND NOT (pg_catalog.btrim(w, U&'\002C\002E\003B\003A\0021\003F\0028\0029\005B\005D\007B\007D') = ANY (ARRAY[U&'\0641\064A', U&'\0645\0646', U&'\0627\0644\064A', U&'\0639\0646', U&'\0645\0639', U&'\0627\0648', U&'\062B\0645', U&'\0648', U&'\0627\0646', U&'\0627\0646\0647', U&'\0642\062F', U&'\0647\0644', U&'\0643\0644', U&'\0628\064A\0646', U&'\0639\0646\062F', U&'\062D\062A\064A', U&'\0627\0630\0627', U&'\0643\0645\0627', U&'\0645\0646\0630', U&'\0644\062F\064A', U&'\0647\0630\0627', U&'\0647\0630\0647', U&'\0630\0644\0643', U&'\062A\0644\0643', U&'\0627\0644\062A\064A', U&'\0627\0644\0630\064A', U&'\0627\0644\0630\064A\0646', U&'\0647\0648', U&'\0647\064A', U&'\0647\0645', U&'\0627\0644\0644\064A', U&'\062F\0647', U&'\062F\064A', U&'\062F\0648\0644', U&'\0639\0634\0627\0646', U&'\0639\0644\0634\0627\0646', U&'\0628\062A\0627\0639', U&'\0628\062A\0627\0639\0647', U&'\0628\062A\0627\0639\062A', U&'\062F\064A\0627\0644', U&'\062F\064A\0627\0644\064A', U&'\062F\064A\0627\0644\0643', U&'\062F\064A\0627\0644\0646\0627', U&'\062A\0628\0639', U&'\062A\0628\0639\064A', U&'\062A\0628\0639\0643', U&'\062A\0628\0639\0646\0627', U&'\0634\0648', U&'\0644\064A\0634', U&'\0639\0644\0627\0634', U&'\0643\064A\0641\0627\0634', U&'\062F\0627\0628\0627', U&'\0634\0646\0648', U&'\0627\0644\062D\064A\0646', U&'\0647\0644\0642', U&'\0645\0634\0627\0646', U&'\0648\064A\0646', U&'\0641\064A\0646']::text[]))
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
     OR NOT (pg_catalog.btrim(w, U&'\002C\002E\003B\003A\0021\003F\0028\0029\005B\005D\007B\007D') = ANY (ARRAY[U&'\0641\064A', U&'\0645\0646', U&'\0627\0644\064A', U&'\0639\0646', U&'\0645\0639', U&'\0627\0648', U&'\062B\0645', U&'\0648', U&'\0627\0646', U&'\0627\0646\0647', U&'\0642\062F', U&'\0647\0644', U&'\0643\0644', U&'\0628\064A\0646', U&'\0639\0646\062F', U&'\062D\062A\064A', U&'\0627\0630\0627', U&'\0643\0645\0627', U&'\0645\0646\0630', U&'\0644\062F\064A', U&'\0647\0630\0627', U&'\0647\0630\0647', U&'\0630\0644\0643', U&'\062A\0644\0643', U&'\0627\0644\062A\064A', U&'\0627\0644\0630\064A', U&'\0627\0644\0630\064A\0646', U&'\0647\0648', U&'\0647\064A', U&'\0647\0645', U&'\0627\0644\0644\064A', U&'\062F\0647', U&'\062F\064A', U&'\062F\0648\0644', U&'\0639\0634\0627\0646', U&'\0639\0644\0634\0627\0646', U&'\0628\062A\0627\0639', U&'\0628\062A\0627\0639\0647', U&'\0628\062A\0627\0639\062A', U&'\062F\064A\0627\0644', U&'\062F\064A\0627\0644\064A', U&'\062F\064A\0627\0644\0643', U&'\062F\064A\0627\0644\0646\0627', U&'\062A\0628\0639', U&'\062A\0628\0639\064A', U&'\062A\0628\0639\0643', U&'\062A\0628\0639\0646\0627', U&'\0634\0648', U&'\0644\064A\0634', U&'\0639\0644\0627\0634', U&'\0643\064A\0641\0627\0634', U&'\062F\0627\0628\0627', U&'\0634\0646\0648', U&'\0627\0644\062D\064A\0646', U&'\0647\0644\0642', U&'\0645\0634\0627\0646', U&'\0648\064A\0646', U&'\0641\064A\0646']::text[]))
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
           pg_catalog.regexp_replace(w, U&'\005E\0028\0648\007C\0641\007C\0628\007C\0643\0029\003F\0028\0627\0644\007C\0644\0644\0029', '') AS bare
    FROM (
      SELECT pg_catalog.regexp_replace(w, '[!-/:-@\[-`{-~]', '', 'g') AS w, n
      FROM pg_catalog.unnest(arabic_search_terms(query)) WITH ORDINALITY AS t(w, n)
    ) a
    WHERE w <> ''
  ) s
  HAVING pg_catalog.count(*) > 0
$fn$;
