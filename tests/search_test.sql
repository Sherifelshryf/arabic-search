-- End-to-end search test. Run on an empty test database after installing
-- sql/arabic_search.sql:   psql -d test -v ON_ERROR_STOP=1 -f tests/search_test.sql
-- Any failed check stops with an error that names it.
\set QUIET on
SET client_min_messages = warning;

DROP TABLE IF EXISTS places;
CREATE TABLE places (id int PRIMARY KEY, name text NOT NULL);
INSERT INTO places VALUES
  (1, 'مستشفى الأمل التخصصي'),
  (2, 'المدرسة الابتدائية الجديدة'),
  (3, 'أفضل مطاعم القاهرة'),
  (4, 'مكتبة مُحَمَّد علي'),
  (5, 'iPhone 15 Pro Max'),
  (6, 'صيدلية مصطفى'),
  (7, 'ﺍﻟﺴﻼﻡ للتجارة'),
  (8, 'سؤال وجواب'),
  (9, 'كتــــاب الطبخ المصري'),
  (10, 'مدارس الإسكندرية'),
  (11, 'مسئول المبيعات'),
  (12, 'شئون الطلاب');

-- The index people would create in a real app.
CREATE INDEX places_name_fts ON places USING gin (arabic_tsvector(name));

CREATE OR REPLACE FUNCTION pg_temp.expect(label text, query tsquery, want int[]) RETURNS void
LANGUAGE plpgsql AS $$
DECLARE got int[];
BEGIN
  SELECT coalesce(array_agg(id ORDER BY id), '{}') INTO got
  FROM places WHERE arabic_tsvector(name) @@ query;
  IF got IS DISTINCT FROM want THEN
    RAISE EXCEPTION 'FAIL %: query % returned %, expected %', label, query, got, want;
  END IF;
  RAISE NOTICE 'ok  %', label;
END $$;

SET client_min_messages = notice;
SELECT pg_temp.expect('alef maqsura + hamza typed without them', arabic_tsquery('مستشفي الامل'), '{1}');
SELECT pg_temp.expect('teh marbuta typed as heh, with article', arabic_tsquery('المدرسه'), '{2}');
SELECT pg_temp.expect('stopword "في" is ignored', arabic_tsquery('مطاعم في القاهرة'), '{3}');
SELECT pg_temp.expect('punctuated stopword "في" is ignored', arabic_tsquery('مطاعم (في) القاهرة'), '{3}');
SELECT pg_temp.expect('diacritics in the data', arabic_tsquery('محمد'), '{4}');
SELECT pg_temp.expect('Arabic digits in the query', arabic_tsquery('iphone ١٥'), '{5}');
SELECT pg_temp.expect('alef maqsura in the data', arabic_tsquery('مصطفي'), '{6}');
SELECT pg_temp.expect('PDF presentation forms in the data', arabic_tsquery('السلام'), '{7}');
SELECT pg_temp.expect('hamza left out when typing (common on phones)', arabic_tsquery('سوال'), '{8}');
SELECT pg_temp.expect('مسؤول finds مسئول', arabic_tsquery('مسؤول'), '{11}');
SELECT pg_temp.expect('شؤون finds شئون', arabic_tsquery('شؤون الطلاب'), '{12}');
SELECT pg_temp.expect('tatweel in the data', arabic_tsquery('كتاب'), '{9}');
SELECT pg_temp.expect('phrase search', arabic_tsquery('"الطبخ المصري"'), '{9}');
SELECT pg_temp.expect('OR search', arabic_tsquery('صيدليه or مكتبه'), '{4,6}');
SELECT pg_temp.expect('exclude with minus', arabic_tsquery('مستشفي -التخصصي'), '{}');
SELECT pg_temp.expect('prefix: search as you type', arabic_prefix_tsquery('المدر'), '{2}');
SELECT pg_temp.expect('prefix: article alone', arabic_prefix_tsquery('ال'), '{}');
SELECT pg_temp.expect('prefix: article + one letter finds the pharmacy', arabic_prefix_tsquery('الص'), '{6}');
SELECT pg_temp.expect('prefix: article + short fragment', arabic_prefix_tsquery('الإسك'), '{10}');
SELECT pg_temp.expect('prefix: two words', arabic_prefix_tsquery('مستشف الام'), '{1}');
SELECT pg_temp.expect('prefix: English', arabic_prefix_tsquery('ipho'), '{5}');

DO $$ BEGIN
  IF arabic_tsquery('في من') IS NOT NULL THEN RAISE EXCEPTION 'FAIL only-stopwords query should be NULL'; END IF;
  IF arabic_prefix_tsquery('في') IS NOT NULL THEN RAISE EXCEPTION 'FAIL only-stopwords prefix query should be NULL'; END IF;
  IF arabic_normalize(NULL) IS NOT NULL THEN RAISE EXCEPTION 'FAIL NULL in should give NULL out'; END IF;
  RAISE NOTICE 'ok  NULL handling';
END $$;

-- The GIN index must be usable (functions are IMMUTABLE).
SET enable_seqscan = off;
DO $$
DECLARE plan text := ''; line text;
BEGIN
  FOR line IN EXECUTE 'EXPLAIN SELECT id FROM places WHERE arabic_tsvector(name) @@ arabic_tsquery(''مستشفي'')' LOOP
    plan := plan || line || E'\n';
  END LOOP;
  IF plan NOT LIKE '%places_name_fts%' THEN RAISE EXCEPTION 'FAIL index not used: %', plan; END IF;
  RAISE NOTICE 'ok  full-text index is used';
END $$;
RESET enable_seqscan;

-- Optional fuzzy matching (typos) with the pg_trgm extension, if it is available.
DO $$
DECLARE best int;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_available_extensions WHERE name = 'pg_trgm') THEN
    RAISE NOTICE 'skip fuzzy test: pg_trgm not available'; RETURN;
  END IF;
  CREATE EXTENSION IF NOT EXISTS pg_trgm;
  CREATE INDEX places_name_trgm ON places USING gin (arabic_normalize(name) gin_trgm_ops);
  -- typo: "مستشقى الامال" (wrong letter, extra alef)
  SELECT id INTO best FROM places
  ORDER BY similarity(arabic_normalize(name), arabic_normalize('مستشقى الامال')) DESC LIMIT 1;
  IF best <> 1 THEN RAISE EXCEPTION 'FAIL fuzzy: best match was %', best; END IF;
  RAISE NOTICE 'ok  fuzzy match with pg_trgm';
END $$;

-- Keep these rows separate from the earlier prefix and fuzzy checks.
INSERT INTO places VALUES
  (13, 'مدرسة في القاهرة'),
  (14, 'مدرسة القاهرة'),
  (15, 'مدرسة قرب القاهرة');
SELECT pg_temp.expect('quoted stopword remains an exact word', arabic_tsquery('"مدرسة في القاهرة"'), '{13}');
SELECT pg_temp.expect('unquoted stopword remains optional', arabic_tsquery('مدرسة في القاهرة'), '{13,14,15}');
SELECT pg_temp.expect('quote state resets after the closing quote', arabic_tsquery('"مدرسة في القاهرة" من or "الطبخ المصري"'), '{9,13}');
SELECT pg_temp.expect('a quoted stopword can be searched', arabic_tsquery('"في"'), '{13}');
SELECT pg_temp.expect('curly quotes work for phrase search', arabic_tsquery('“مدرسة القاهرة”'), '{14}');
SELECT pg_temp.expect('curly quotes keep a quoted stopword exact', arabic_tsquery('“مدرسة في القاهرة”'), '{13}');
SELECT pg_temp.expect('low double quote works for phrase search', arabic_tsquery('„مدرسة القاهرة”'), '{14}');

DROP TABLE places;
\echo 'search_test.sql: all checks passed'
