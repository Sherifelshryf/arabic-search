-- Plurals add-on test. Run on a test database after installing
-- sql/arabic_search.sql and sql/arabic_search_plurals.sql:
--   psql -d test -v ON_ERROR_STOP=1 -f tests/plurals_test.sql
-- Uses its own small word list, so it doesn't depend on rules/synonyms.csv.
\set QUIET on
SET client_min_messages = warning;

TRUNCATE arabic_search_plurals;
INSERT INTO arabic_search_plurals VALUES
  ('مطعم', 'مطاعم'),
  ('مستشفى', 'مستشفيات'),
  ('مدرسة', 'مدارس'),
  ('شيخ', 'شيوخ'),
  ('شيخ', 'مشايخ'),
  ('غرفة', 'غرفتين'),
  ('سنة', 'سنتين'),
  ('مدير', 'مدراء');

DROP TABLE IF EXISTS plural_places;
CREATE TABLE plural_places (id int PRIMARY KEY, name text NOT NULL);
INSERT INTO plural_places VALUES
  (1, 'مطعم الأمل'),
  (2, 'أفضل مطاعم القاهرة'),
  (3, 'مستشفيات الجيزة'),
  (4, 'مستشفى الأمل'),
  (5, 'المدرسة الجديدة'),
  (6, 'مدارس الإسكندرية'),
  (7, 'مطعم القاهرة'),
  (8, 'مشايخ القرية'),
  (9, 'صيدلية مصطفى'),
  (11, 'والمدرسة القديمة'),
  (12, 'شقة غرفتين وصالة'),
  (13, 'خبرة سنتين'),
  (14, 'اجتماع المدراء'),
  (15, 'مدير المبيعات');
CREATE INDEX plural_places_fts ON plural_places USING gin (arabic_tsvector(name));

CREATE OR REPLACE FUNCTION pg_temp.expect(label text, query tsquery, want int[]) RETURNS void
LANGUAGE plpgsql AS $$
DECLARE got int[];
BEGIN
  SELECT coalesce(array_agg(id ORDER BY id), '{}') INTO got
  FROM plural_places WHERE arabic_tsvector(name) @@ query;
  IF got IS DISTINCT FROM want THEN
    RAISE EXCEPTION 'FAIL %: query % returned %, expected %', label, query, got, want;
  END IF;
  RAISE NOTICE 'ok  %', label;
END $$;

SET client_min_messages = notice;
SELECT pg_temp.expect('plural finds singular', arabic_plural_tsquery('مطاعم'), '{1,2,7}');
SELECT pg_temp.expect('singular finds plural', arabic_plural_tsquery('مطعم'), '{1,2,7}');
SELECT pg_temp.expect('with the article', arabic_plural_tsquery('المطاعم'), '{1,2,7}');
SELECT pg_temp.expect('with و and ب attached', arabic_plural_tsquery('وبالمطاعم'), '{1,2,7}');
SELECT pg_temp.expect('alef maqsura typed as yeh', arabic_plural_tsquery('مستشفي'), '{3,4}');
SELECT pg_temp.expect('teh marbuta typed as heh', arabic_plural_tsquery('مدرسه'), '{5,6,11}');
SELECT pg_temp.expect('article in the query, none in the list', arabic_plural_tsquery('المدارس'), '{5,6,11}');
SELECT pg_temp.expect('two words', arabic_plural_tsquery('مطاعم الأمل'), '{1}');
SELECT pg_temp.expect('phrase', arabic_plural_tsquery('"مطاعم القاهرة"'), '{2,7}');
SELECT pg_temp.expect('minus excludes both forms', arabic_plural_tsquery('القاهرة -مطاعم'), '{}');
SELECT pg_temp.expect('or', arabic_plural_tsquery('مدارس or صيدلية'), '{5,6,9,11}');
SELECT pg_temp.expect('one singular, two plurals', arabic_plural_tsquery('شيخ'), '{8}');
SELECT pg_temp.expect('dual finds singular', arabic_plural_tsquery('غرفتين'), '{12}');
SELECT pg_temp.expect('singular finds dual', arabic_plural_tsquery('غرفة'), '{12}');
SELECT pg_temp.expect('dual سنة finds singular', arabic_plural_tsquery('سنتين'), '{13}');
SELECT pg_temp.expect('work word, singular finds plural', arabic_plural_tsquery('مدير'), '{14,15}');
SELECT pg_temp.expect('work word, plural finds singular', arabic_plural_tsquery('مدراء'), '{14,15}');
SELECT pg_temp.expect('words not in the list are unchanged', arabic_plural_tsquery('صيدلية'), '{9}');
SELECT pg_temp.expect('arabic_tsquery itself is unchanged', arabic_tsquery('مطاعم'), '{2}');

DO $$ BEGIN
  IF arabic_plural_tsquery('في') IS NOT NULL THEN RAISE EXCEPTION 'FAIL only stopwords should give NULL'; END IF;
  IF arabic_plural_tsquery('- . / !') IS NOT NULL THEN RAISE EXCEPTION 'FAIL only punctuation should give NULL'; END IF;
  IF arabic_plural_tsquery('مطاعم')::text <> (SELECT arabic_plural_tsquery('مطاعم')::text) THEN RAISE EXCEPTION 'FAIL not stable'; END IF;
  IF arabic_plural_tsquery('مطاعم')::text LIKE U&'%\E000%' THEN RAISE EXCEPTION 'FAIL marker left in query'; END IF;
  RAISE NOTICE 'ok  NULL handling and no leftover markers';
END $$;

-- A pair added at run time works straight away.
INSERT INTO arabic_search_plurals VALUES ('صيدلية', 'صيدليات');
INSERT INTO plural_places VALUES (10, 'صيدليات العاصمة');
SELECT pg_temp.expect('pair added at run time', arabic_plural_tsquery('صيدليات'), '{9,10}');

-- The index is still used.
SET enable_seqscan = off;
DO $$
DECLARE plan text := ''; line text;
BEGIN
  FOR line IN EXECUTE 'EXPLAIN SELECT id FROM plural_places WHERE arabic_tsvector(name) @@ arabic_plural_tsquery(''مطاعم'')' LOOP
    plan := plan || line || E'\n';
  END LOOP;
  IF plan NOT LIKE '%plural_places_fts%' THEN RAISE EXCEPTION 'FAIL index not used: %', plan; END IF;
  RAISE NOTICE 'ok  full-text index is used';
END $$;
RESET enable_seqscan;

DROP TABLE plural_places;
TRUNCATE arabic_search_plurals;
\echo 'plurals_test.sql: all checks passed'
