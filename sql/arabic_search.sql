-- arabic-search 0.6.0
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
                 pg_catalog.regexp_replace(pg_catalog.regexp_replace(pg_catalog.regexp_replace(pg_catalog.regexp_replace(pg_catalog.regexp_replace(pg_catalog.translate(pg_catalog.normalize(pg_catalog.translate(input, U&'\FC5E\FC5F\FC60\FC61\FC62\FC63\FE70\FE72\FE74\FE76\FE78\FE7A\FE7C\FE7E', ''), 'NFKC'), U&'\0610\0611\0612\0613\0614\0615\0616\0617\0618\0619\061A\064B\064C\064D\064E\064F\0650\0651\0652\0653\0654\0655\0656\0657\0658\0659\065A\065B\065C\065D\065E\065F\0670\06D6\06D7\06D8\06D9\06DA\06DB\06DC\06DF\06E0\06E1\06E2\06E3\06E4\06E5\06E6\06E7\06E8\06EA\06EB\06EC\06ED\08D3\08D4\08D5\08D6\08D7\08D8\08D9\08DA\08DB\08DC\08DD\08DE\08DF\08E0\08E1\08E3\08E4\08E5\08E6\08E7\08E8\08E9\08EA\08EB\08EC\08ED\08EE\08EF\08F0\08F1\08F2\08F3\08F4\08F5\08F6\08F7\08F8\08F9\08FA\08FB\08FC\08FD\08FE\08FF\0640\0674\00AD\061C\200B\200C\200D\200E\200F\202A\202B\202C\202D\202E\2066\2067\2068\2069\FEFF', ''), U&'\005B\0626\0621\005D\0028\003F\003D\0648\0029', U&'\0648', 'g'), U&'\005B\064A\0649\06CC\005D\005B\0621\0626\005D\0028\003F\003D\005B\005E\0621\002D\064A\0671\002D\0673\067E\0686\06A4\06A9\06AA\06BE\06C0\06C1\06CC\06D5\005D\007C\0024\0029', U&'\064A', 'g'), U&'\0028\005B0\002D9\0660\002D\0669\06F0\002D\06F9\005D\0029\066C\0028\003F\003D\005B0\002D9\0660\002D\0669\06F0\002D\06F9\005D\0029', U&'\005C1', 'g'), U&'\0028\005B0\002D9\0660\002D\0669\06F0\002D\06F9\005D\0029\005B\002C\060C\005D\0028\003F\003D\005B0\002D9\0660\002D\0669\06F0\002D\06F9\005D\007B3\007D\0028\003F\0021\005B0\002D9\0660\002D\0669\06F0\002D\06F9\005D\0029\0029', U&'\005C1', 'g'), U&'\0028\005E\007C\005B \0009\000A\000D\0022\002D\005D\0029\0639\0628\062F\0028\003F\003D\005B\0627\0622\0623\0625\0671\002D\0673\005D\0644\0029', U&'\005C1\0639\0628\062F ', 'g'),
                 U&'\0622\0623\0625\0671\0672\0673\0649\06CC\0626\0624\0629\06C0\06C1\06D5\06BE\06A9\06AA\0660\06F0\0661\06F1\0662\06F2\0663\06F3\0664\06F4\0665\06F5\0666\06F6\0667\06F7\0668\06F8\0669\06F9\060C\066C\061B\061F\066A\066B\0009\000A\000B\000C\000D\00AB\00BB\201C\201D\201E\2018\2019\06A4\067E\0686',
                 U&'\0627\0627\0627\0627\0627\0627\064A\064A\064A\0648\0647\0647\0647\0647\0647\0643\064300112233445566778899\002C\002C\003B\003F\0025\002E     \0022\0022\0022\0022\0022\0027\0027\0641\0628\062C'),
               ' {2,}', ' ', 'g'),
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
  SELECT pg_catalog.translate(pg_catalog.normalize(input, 'NFC'), U&'\0610\0611\0612\0613\0614\0615\0616\0617\0618\0619\061A\064B\064C\064D\064E\064F\0650\0651\0652\0653\0654\0655\0656\0657\0658\0659\065A\065B\065C\065D\065E\065F\0670\06D6\06D7\06D8\06D9\06DA\06DB\06DC\06DF\06E0\06E1\06E2\06E3\06E4\06E5\06E6\06E7\06E8\06EA\06EB\06EC\06ED\08D3\08D4\08D5\08D6\08D7\08D8\08D9\08DA\08DB\08DC\08DD\08DE\08DF\08E0\08E1\08E3\08E4\08E5\08E6\08E7\08E8\08E9\08EA\08EB\08EC\08ED\08EE\08EF\08F0\08F1\08F2\08F3\08F4\08F5\08F6\08F7\08F8\08F9\08FA\08FB\08FC\08FD\08FE\08FF\0640', '')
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
    AND NOT (pg_catalog.btrim(w, U&'\002C\002E\003B\003A\0021\003F\0028\0029\005B\005D\007B\007D') = ANY (ARRAY[U&'\0641\064A', U&'\0645\0646', U&'\0627\0644\064A', U&'\0639\0646', U&'\0645\0639', U&'\0627\0648', U&'\062B\0645', U&'\0648', U&'\0627\0646', U&'\0627\0646\0647', U&'\0642\062F', U&'\0647\0644', U&'\0643\0644', U&'\0628\064A\0646', U&'\0639\0646\062F', U&'\062D\062A\064A', U&'\0627\0630\0627', U&'\0643\0645\0627', U&'\0645\0646\0630', U&'\0644\062F\064A', U&'\0647\0630\0627', U&'\0647\0630\0647', U&'\0630\0644\0643', U&'\062A\0644\0643', U&'\0627\0644\062A\064A', U&'\0627\0644\0630\064A', U&'\0627\0644\0630\064A\0646', U&'\0647\0648', U&'\0647\064A', U&'\0647\0645', U&'\0627\0644\0644\064A', U&'\062F\0647', U&'\062F\064A', U&'\062F\0648\0644', U&'\0639\0634\0627\0646', U&'\0639\0644\0634\0627\0646', U&'\0628\062A\0627\0639', U&'\0628\062A\0627\0639\0647', U&'\0628\062A\0627\0639\062A', U&'\0628\062A\0648\0639', U&'\0628\062A\0627\0639\064A', U&'\0628\062A\0627\0639\0643', U&'\0628\062A\0627\0639\0646\0627', U&'\062F\064A\0627\0644', U&'\062F\064A\0627\0644\064A', U&'\062F\064A\0627\0644\0643', U&'\062F\064A\0627\0644\0646\0627', U&'\062A\0628\0639', U&'\062A\0628\0639\064A', U&'\062A\0628\0639\0643', U&'\062A\0628\0639\0646\0627', U&'\0634\0648', U&'\0644\064A\0634', U&'\0639\0644\0627\0634', U&'\0643\064A\0641\0627\0634', U&'\062F\0627\0628\0627', U&'\0634\0646\0648', U&'\0627\0644\062D\064A\0646', U&'\0647\0644\0642', U&'\0645\0634\0627\0646', U&'\0648\064A\0646', U&'\0641\064A\0646', U&'\0627\064A\0646', U&'\0643\064A\0641', U&'\0644\0645\0627\0630\0627', U&'\0644\064A\0647', U&'\0627\0632\0627\064A']::text[]))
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
  SELECT pg_catalog.to_tsvector(config, pg_catalog.regexp_replace(arabic_normalize(doc), U&'\0028\003F\003C\003D\005B0\002D9\005D\0029\0028\003F\003D\005B\0621\002D\064A\005D\0029\007C\0028\003F\003C\003D\005B\0621\002D\064A\005D\0029\0028\003F\003D\005B0\002D9\005D\0029', ' ', 'g'))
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
    FROM pg_catalog.unnest(pg_catalog.string_to_array(pg_catalog.regexp_replace(pg_catalog.regexp_replace(arabic_normalize(query), U&'\0028\003F\003C\003D\0028\005E\007C \0029\002D\005B\005E \005D\002A\0029\0028\0028\003F\003C\003D\005B0\002D9\005D\0029\0028\003F\003D\005B\0621\002D\064A\005D\0029\007C\0028\003F\003C\003D\005B\0621\002D\064A\005D\0029\0028\003F\003D\005B0\002D9\005D\0029\0029', ',', 'g'), U&'\0028\003F\003C\003D\005B0\002D9\005D\0029\0028\003F\003D\005B\0621\002D\064A\005D\0029\007C\0028\003F\003C\003D\005B\0621\002D\064A\005D\0029\0028\003F\003D\005B0\002D9\005D\0029', ' ', 'g'), ' '))
         WITH ORDINALITY AS t(w, n)
    WHERE w <> ''
  ), kept AS (
    SELECT w, n, earlier_quotes,
           -- Previous meaningful token (punctuation-only tokens skipped, so
           -- "or ( or" still counts as two "or"s in a row).
           pg_catalog.max(n) FILTER (
             WHERE pg_catalog.btrim(w, U&'\002C\002E\003B\003A\0021\003F\0028\0029\005B\005D\007B\007D\0022\002D\002F') <> '')
             OVER (ORDER BY n ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING) AS prev_n,
           -- Is there a searchable word (not a dangling "or", not punctuation)
           -- before / after this token, once stopwords are gone?
           pg_catalog.bool_or(NOT (w = 'or' AND coalesce(earlier_quotes, 0) % 2 = 0)
                              AND pg_catalog.btrim(w, U&'\002C\002E\003B\003A\0021\003F\0028\0029\005B\005D\007B\007D\0022\002D\002F') <> '')
             OVER (ORDER BY n ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING) AS word_before,
           pg_catalog.bool_or(NOT (w = 'or' AND coalesce(earlier_quotes, 0) % 2 = 0)
                              AND pg_catalog.btrim(w, U&'\002C\002E\003B\003A\0021\003F\0028\0029\005B\005D\007B\007D\0022\002D\002F') <> '')
             OVER (ORDER BY n ROWS BETWEEN 1 FOLLOWING AND UNBOUNDED FOLLOWING) AS word_after
    FROM tokens
    WHERE coalesce(earlier_quotes, 0) % 2 = 1
       OR pg_catalog.strpos(w, '"') > 0
       OR NOT (pg_catalog.btrim(w, U&'\002C\002E\003B\003A\0021\003F\0028\0029\005B\005D\007B\007D') = ANY (ARRAY[U&'\0641\064A', U&'\0645\0646', U&'\0627\0644\064A', U&'\0639\0646', U&'\0645\0639', U&'\0627\0648', U&'\062B\0645', U&'\0648', U&'\0627\0646', U&'\0627\0646\0647', U&'\0642\062F', U&'\0647\0644', U&'\0643\0644', U&'\0628\064A\0646', U&'\0639\0646\062F', U&'\062D\062A\064A', U&'\0627\0630\0627', U&'\0643\0645\0627', U&'\0645\0646\0630', U&'\0644\062F\064A', U&'\0647\0630\0627', U&'\0647\0630\0647', U&'\0630\0644\0643', U&'\062A\0644\0643', U&'\0627\0644\062A\064A', U&'\0627\0644\0630\064A', U&'\0627\0644\0630\064A\0646', U&'\0647\0648', U&'\0647\064A', U&'\0647\0645', U&'\0627\0644\0644\064A', U&'\062F\0647', U&'\062F\064A', U&'\062F\0648\0644', U&'\0639\0634\0627\0646', U&'\0639\0644\0634\0627\0646', U&'\0628\062A\0627\0639', U&'\0628\062A\0627\0639\0647', U&'\0628\062A\0627\0639\062A', U&'\0628\062A\0648\0639', U&'\0628\062A\0627\0639\064A', U&'\0628\062A\0627\0639\0643', U&'\0628\062A\0627\0639\0646\0627', U&'\062F\064A\0627\0644', U&'\062F\064A\0627\0644\064A', U&'\062F\064A\0627\0644\0643', U&'\062F\064A\0627\0644\0646\0627', U&'\062A\0628\0639', U&'\062A\0628\0639\064A', U&'\062A\0628\0639\0643', U&'\062A\0628\0639\0646\0627', U&'\0634\0648', U&'\0644\064A\0634', U&'\0639\0644\0627\0634', U&'\0643\064A\0641\0627\0634', U&'\062F\0627\0628\0627', U&'\0634\0646\0648', U&'\0627\0644\062D\064A\0646', U&'\0647\0644\0642', U&'\0645\0634\0627\0646', U&'\0648\064A\0646', U&'\0641\064A\0646', U&'\0627\064A\0646', U&'\0643\064A\0641', U&'\0644\0645\0627\0630\0627', U&'\0644\064A\0647', U&'\0627\0632\0627\064A']::text[]))
  ), typed AS (
    SELECT pg_catalog.string_agg(kept.w, ' ' ORDER BY kept.n) AS txt
    FROM kept
    LEFT JOIN kept prev ON prev.n = kept.prev_n
    WHERE NOT (kept.w = 'or' AND coalesce(kept.earlier_quotes, 0) % 2 = 0
               AND (NOT coalesce(kept.word_before, false)
                    OR NOT coalesce(kept.word_after, false)
                    OR (prev.w = 'or' AND coalesce(prev.earlier_quotes, 0) % 2 = 0)))
    HAVING pg_catalog.bool_or(pg_catalog.btrim(kept.w, U&'\002C\002E\003B\003A\0021\003F\0028\0029\005B\005D\007B\007D\0022\002D') <> '')
  ), base AS (
    SELECT txt, pg_catalog.websearch_to_tsquery(config, txt) AS q FROM typed
  ),
  -- The stemmer often gives a word and the same word with "al" in front two
  -- different stems, so each Arabic word looks for both. Skipped when the
  -- config doesn't stem Arabic ('simple').
  words AS (
    SELECT DISTINCT w,
           pg_catalog.regexp_replace(w, U&'\005E\0028\0627\0644\007C\0628\0627\0644\007C\0643\0627\0644\007C\0644\0644\0029\0028\003F\003D\002E\007B3\007D\0029', '') AS bare
    FROM base, pg_catalog.regexp_split_to_table(txt, U&'\005B\005E\0621\002D\064A\005D\002B') AS w
    WHERE pg_catalog.length(w) >= 3
      AND pg_catalog.to_tsvector(config, U&'\0627\0644\0633\064A\0627\0631\0647')
          <> pg_catalog.to_tsvector('pg_catalog.simple', U&'\0627\0644\0633\064A\0627\0631\0647')
  ), stems AS (
    SELECT pg_catalog.quote_literal(own.v[1]) AS lexeme,
           '( ' || pg_catalog.string_agg(DISTINCT pg_catalog.quote_literal(form.v[1]), ' | ') || ' )' AS either
    FROM words
    CROSS JOIN LATERAL (SELECT pg_catalog.tsvector_to_array(pg_catalog.to_tsvector(config, w)) AS v) own
    CROSS JOIN LATERAL (
      SELECT pg_catalog.tsvector_to_array(pg_catalog.to_tsvector(config, f)) AS v
      FROM pg_catalog.unnest(ARRAY[w, bare, U&'\0627\0644' || w, U&'\0627\0644' || bare]) AS f) form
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
                      CASE WHEN bare ~ U&'\005E\005B\0621\002D\064A\005D\007B3\007D' THEN U&'\0627\0644' || bare
                           ELSE pg_catalog.replace(w, ',', '') END)
                 || ':*'
                 || CASE WHEN bare = w
                           AND w ~ U&'\005E\005B\0641\0628\0648\0643\0633\005D\005B\0621\002D\064A\005D\007B3\002C\007D\0024'
                           AND pg_catalog.to_tsvector(config, U&'\0627\0644\0633\064A\0627\0631\0647')
                               <> pg_catalog.to_tsvector('pg_catalog.simple', U&'\0627\0644\0633\064A\0627\0631\0647')
                         THEN ' | ' || pg_catalog.quote_literal(pg_catalog.substr(w, 2)) || ':*'
                         ELSE '' END
                 || ')',
             ' & ' ORDER BY n))
  FROM (
    SELECT w, n,
           pg_catalog.regexp_replace(w, U&'\005E\0028\002D\007C\0028\0648\007C\0641\007C\0628\007C\0643\0029\003F\0028\0627\0644\007C\0644\0644\0029\0029\007C\002C', '', 'g') AS bare
    FROM pg_catalog.unnest(arabic_search_terms(pg_catalog.replace(pg_catalog.regexp_replace(pg_catalog.regexp_replace(arabic_normalize(query), U&'\0028\003F\003C\003D\005B0\002D9\005D\0029\0028\003F\003D\005B\0621\002D\064A\005D\0029\007C\0028\003F\003C\003D\005B\0621\002D\064A\005D\0029\0028\003F\003D\005B0\002D9\005D\0029', ' ', 'g'), '[!-+/:-@\[-`{-~]|(?<![0-9]),|,(?![0-9]{1,2}$)|-(?![0-9])|(?<![0-9])\.|\.(?![0-9])', ' ', 'g'), '-', ' -'))) WITH ORDINALITY AS t(w, n)
  ) s
  HAVING pg_catalog.count(*) > 0
$fn$;
