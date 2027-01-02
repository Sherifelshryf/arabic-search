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
SELECT pg_temp.expect('exclude with spaced minus', arabic_tsquery('مستشفي - التخصصي'), '{}');
SELECT pg_temp.expect('phrase with spaced quotes', arabic_tsquery('" مستشفي الامل "'), '{1}');
SELECT pg_temp.expect('prefix: search as you type', arabic_prefix_tsquery('المدر'), '{2}');
SELECT pg_temp.expect('prefix: article alone', arabic_prefix_tsquery('ال'), '{}');
SELECT pg_temp.expect('prefix: article + one letter finds the pharmacy', arabic_prefix_tsquery('الص'), '{6}');
SELECT pg_temp.expect('prefix: article + short fragment', arabic_prefix_tsquery('الإسك'), '{10}');
SELECT pg_temp.expect('prefix: two words', arabic_prefix_tsquery('مستشف الام'), '{1}');
SELECT pg_temp.expect('prefix: English', arabic_prefix_tsquery('ipho'), '{5}');

DO $$ BEGIN
  IF arabic_tsquery('في من') IS NOT NULL THEN RAISE EXCEPTION 'FAIL only-stopwords query should be NULL'; END IF;
  IF arabic_tsquery('"') IS NOT NULL THEN RAISE EXCEPTION 'FAIL lone-quote query should be NULL'; END IF;
  IF arabic_tsquery('""') IS NOT NULL THEN RAISE EXCEPTION 'FAIL quotes-only query should be NULL'; END IF;
  IF arabic_tsquery('-') IS NOT NULL THEN RAISE EXCEPTION 'FAIL lone-minus query should be NULL'; END IF;
  IF arabic_tsquery('- . / !') IS NOT NULL THEN RAISE EXCEPTION 'FAIL only-punctuation query should be NULL'; END IF;
  IF arabic_tsquery('/') IS NOT NULL THEN RAISE EXCEPTION 'FAIL lone-slash query should be NULL'; END IF;
  IF arabic_tsquery('–') IS NOT NULL THEN RAISE EXCEPTION 'FAIL lone-dash query should be NULL'; END IF;
  IF arabic_tsquery('في /') IS NOT NULL THEN RAISE EXCEPTION 'FAIL stopword and punctuation query should be NULL'; END IF;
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

-- A word and the same word with ال find each other (the stemmer can give them
-- different stems, like شرك and شركه).
INSERT INTO places VALUES
  (16, 'الشركة العربية للسياحة'),
  (17, 'شركة النور'),
  (18, 'الفندق الكبير'),
  (19, 'والد العروس');
SELECT pg_temp.expect('شركة finds الشركة', arabic_tsquery('شركة'), '{16,17}');
SELECT pg_temp.expect('الشركة finds شركة', arabic_tsquery('الشركة'), '{16,17}');
SELECT pg_temp.expect('بالشركة finds شركة', arabic_tsquery('بالشركة'), '{16,17}');
SELECT pg_temp.expect('فندق finds الفندق', arabic_tsquery('فندق'), '{18}');
SELECT pg_temp.expect('with or without ال inside a phrase', arabic_tsquery('"شركة العربية"'), '{16}');
SELECT pg_temp.expect('minus leaves out both forms', arabic_tsquery('النور -الشركة'), '{}');
SELECT pg_temp.expect('or with both forms', arabic_tsquery('فندق or شركة'), '{16,17,18}');
SELECT pg_temp.expect('دين does not find والد', arabic_tsquery('دين'), '{}');
SELECT pg_temp.expect('prefix: a whole word finds itself with ال', arabic_prefix_tsquery('فندق'), '{18}');
DO $$ BEGIN
  IF arabic_tsquery('شركة', 'simple')::text <> U&'''\0634\0631\0643\0647''' THEN RAISE EXCEPTION 'FAIL simple config should not add stems'; END IF;
  RAISE NOTICE 'ok  simple config adds no stems';
END $$;

-- Alef maqsura and Farsi yeh before a final hamza: شىء, شیء and سىء.
INSERT INTO places VALUES
  (20, 'أي شىء'),
  (21, 'شیء آخر'),
  (22, 'عمل سىء');
SELECT pg_temp.expect('شىء with alef maqsura finds شيء', arabic_tsquery('شيء'), '{20,21}');
SELECT pg_temp.expect('سىء with alef maqsura finds سيء', arabic_tsquery('سيء'), '{22}');

-- A hamza before a folded letter is not final: شىءک and شىءہ normalize like شيءك and شيءه.
INSERT INTO places VALUES (27, 'شيءک'), (28, 'شيءہ');
SELECT pg_temp.expect('hamza before Farsi keheh and Urdu heh is not final', arabic_tsquery('شيءك'), '{27,28}');

-- Question words are skipped like the other stopwords.
INSERT INTO places VALUES (23, 'مطعم سمك');
SELECT pg_temp.expect('question word أين is skipped', arabic_tsquery('أين مطعم سمك'), '{23}');
SELECT pg_temp.expect('question word ازاي is skipped', arabic_tsquery('ازاي مطعم سمك'), '{23}');

-- An isolated tashkeel form (text from PDFs can have them) doesn't split the word.
INSERT INTO places VALUES (24, U&'\0645\0639\0631\0636 \0633\064A\0651\0627\0631\0627\062A \0645\062D\0645\FC60\062F');
SELECT pg_temp.expect('isolated shadda in the data', arabic_tsquery('معرض محمد'), '{24}');
SELECT pg_temp.expect('isolated shadda in the query', arabic_tsquery(U&'\0645\0639\0631\0636 \0645\062D\0645\FC60\062F'), '{24}');

-- إيه and امتى are not stopwords: they normalize to the same words as آية and أمتي.
INSERT INTO places VALUES (25, 'آية الكرسي'), (26, 'أمتي');
SELECT pg_temp.expect('آية الكرسي keeps its first word', arabic_tsquery('آية الكرسي'), '{25}');
SELECT pg_temp.expect('إيه searches like آية', arabic_tsquery('إيه الكرسي'), '{25}');
SELECT pg_temp.expect('امتى searches like أمتي', arabic_tsquery('امتى'), '{26}');
INSERT INTO places VALUES
  (100, 'فندق النيل'),
  (101, 'نديم'),
  (102, 'سيارات'),
  (103, 'فواتير'),
  (104, 'سعر'),
  (105, 'عربية'),
  (106, 'عرض'),
  (107, 'فواتير النيل');

SELECT pg_temp.expect('prefix: cars before the last letters', arabic_prefix_tsquery('سيار'), '{24,102}');
SELECT pg_temp.expect('prefix: invoices before the last letters', arabic_prefix_tsquery('فوات'), '{103,107}');
SELECT pg_temp.expect('prefix: added alternatives stay in the word group', arabic_prefix_tsquery('فوات النيل'), '{107}');
SELECT pg_temp.expect('prefix: price keeps the first letter', arabic_prefix_tsquery('سعر'), '{104}');
SELECT pg_temp.expect('prefix: short hotel fragment keeps only the existing article match', arabic_prefix_tsquery('فند'), '{18}');
SELECT pg_temp.expect('prefix: complete hotel word still matches', arabic_prefix_tsquery('فندق'), '{18,100}');
DO $$ BEGIN
  IF arabic_tsvector('نديم') @@ arabic_prefix_tsquery('فن') THEN
    RAISE EXCEPTION 'FAIL prefix: two letters must not be stripped';
  END IF;
  IF arabic_tsvector('الد') @@ arabic_prefix_tsquery('بال') OR
     arabic_tsvector('الد') @@ arabic_prefix_tsquery('وال') OR
     NOT (arabic_tsvector('بال') @@ arabic_prefix_tsquery('بال')) OR
     NOT (arabic_tsvector('والد') @@ arabic_prefix_tsquery('وال')) THEN
    RAISE EXCEPTION 'FAIL prefix: article handling must stay unchanged';
  END IF;
  IF arabic_tsvector('واتير', 'simple') @@ arabic_prefix_tsquery('فوات', 'simple') THEN
    RAISE EXCEPTION 'FAIL prefix: simple config must not strip the first letter';
  END IF;
  IF NOT (arabic_tsvector('فواتير', 'simple') @@ arabic_prefix_tsquery('فوات', 'simple')) OR
     NOT (arabic_tsvector('فندق', 'simple') @@ arabic_prefix_tsquery('فند', 'simple')) THEN
    RAISE EXCEPTION 'FAIL prefix: simple config must preserve the literal prefix';
  END IF;
  RAISE NOTICE 'ok  prefix: simple config keeps the first letter';
END $$;

-- A number stuck to an Arabic word is split from it, in the data and in the query.
INSERT INTO places VALUES
  (110, 'السعر ١٥٠٠جنيه'),
  (111, 'السعر ١٥٠٠ جنيه'),
  (112, 'السعر ٩٠٠ جنيه'),
  (113, 'شقة ١٢٠ متر'),
  (114, 'ايفون١٥ مستعمل'),
  (115, 'قطعة ABC123');
SELECT pg_temp.expect('1500 finds 1500جنيه', arabic_tsquery('1500'), '{110,111}');
SELECT pg_temp.expect('the word stuck to the number is found too', arabic_tsquery('جنيه'), '{110,111,112}');
SELECT pg_temp.expect('120متر finds 120 متر', arabic_tsquery('شقة 120متر'), '{113}');
SELECT pg_temp.expect('ايفون 15 finds ايفون15', arabic_tsquery('ايفون 15'), '{114}');
SELECT pg_temp.expect('a stuck number inside a phrase', arabic_tsquery('"السعر 1500جنيه"'), '{110,111}');
SELECT pg_temp.expect('minus leaves out the number and its word together', arabic_tsquery('السعر -1500جنيه'), '{104,112}');
SELECT pg_temp.expect('minus with the word first', arabic_tsquery('مستعمل -ايفون15'), '{}');
SELECT pg_temp.expect('prefix: 1500جن finds 1500جنيه', arabic_prefix_tsquery('1500جن'), '{110,111}');
SELECT pg_temp.expect('prefix: the word behind the number', arabic_prefix_tsquery('السعر جني'), '{110,111,112}');
SELECT pg_temp.expect('Latin letters stay with their number', arabic_tsquery('abc123'), '{115}');
SELECT pg_temp.expect('123 does not find ABC123', arabic_tsquery('123'), '{}');

-- A price with a thousands separator is one number, however it is typed.
INSERT INTO places VALUES
  (126, 'السعر ١٬٢٥٠ جنيه'),
  (127, 'السعر ١٬٢٥٠٬٠٠٠ جنيه'),
  (128, 'السعر 1,250 جنيه'),
  (129, 'السعر ١،٢٥٠ جنيه'),
  (130, 'مقاس 17,5 سم');
SELECT pg_temp.expect('1250 finds a price with a thousands separator', arabic_tsquery('1250'), '{126,128,129}');
SELECT pg_temp.expect('a typed comma', arabic_tsquery('1,250'), '{126,128,129}');
SELECT pg_temp.expect('a typed Arabic comma', arabic_tsquery('١،٢٥٠'), '{126,128,129}');
SELECT pg_temp.expect('a typed thousands separator', arabic_tsquery('١٬٢٥٠٬٠٠٠'), '{127}');
SELECT pg_temp.expect('a part of a price is not a word', arabic_tsquery('250'), '{}');
SELECT pg_temp.expect('prefix: a price while it is being typed', arabic_prefix_tsquery('السعر ١٬٢'), '{126,127,128,129}');
SELECT pg_temp.expect('prefix: a price with a comma that is not complete yet', arabic_prefix_tsquery('السعر 1,25'), '{126,127,128,129}');
INSERT INTO places VALUES (131, 'الرصيد -1,250');
SELECT pg_temp.expect('prefix: a minus in front of a price that is not complete yet', arabic_prefix_tsquery('-1,25'), '{126,127,128,129,131}');
DELETE FROM places WHERE id = 131;
SELECT pg_temp.expect('prefix: after the comma', arabic_prefix_tsquery('السعر 1,'), '{110,111,126,127,128,129}');
SELECT pg_temp.expect('prefix: a comma that is not a thousands separator', arabic_prefix_tsquery('17,5'), '{130}');
SELECT pg_temp.expect('prefix: a comma between a word and a number', arabic_prefix_tsquery('سم,17'), '{130}');
SELECT pg_temp.expect('prefix: a comma in the middle still splits', arabic_prefix_tsquery('1,25 السعر'), '{}');

-- Honorific signs above a name (U+0610 to U+061A), as religious text writes them
INSERT INTO places VALUES
  (132, 'سيرة محمدؐ'),
  (133, 'سيرة محمد');
SELECT pg_temp.expect('a name with an honorific sign', arabic_tsquery('سيرة محمد'), '{132,133}');
SELECT pg_temp.expect('a typed honorific sign', arabic_tsquery('سيرة محمدؐ'), '{132,133}');
SELECT pg_temp.expect('prefix: a name with an honorific sign', arabic_prefix_tsquery('سيرة محم'), '{132,133}');

-- While someone types, punctuation splits words and doesn't glue them together.
INSERT INTO places VALUES
  (120, 'شاشة 12.5 بوصة'),
  (121, 'شقة/مكتب للايجار'),
  (122, 'كابل wi-fi'),
  (123, 'لقاح covid-19'),
  (124, 'تليفون ٠١٠-١٢٣٤٥٦٧'),
  (125, 'شاشة 125 بوصة');
SELECT pg_temp.expect('prefix: 12.5 is one number', arabic_prefix_tsquery('12.5'), '{120}');
SELECT pg_temp.expect('prefix: 12. while 12.5 is being typed', arabic_prefix_tsquery('شاشة 12.'), '{120,125}');
SELECT pg_temp.expect('prefix: a slash splits two words', arabic_prefix_tsquery('شقة/مكتب'), '{121}');
SELECT pg_temp.expect('prefix: a slash splits while the second word is typed', arabic_prefix_tsquery('شقة/مك'), '{121}');
SELECT pg_temp.expect('prefix: a dot splits two words', arabic_prefix_tsquery('شقة.مكتب'), '{121}');
SELECT pg_temp.expect('prefix: a dot after a number', arabic_prefix_tsquery('125.شاشة'), '{125}');
SELECT pg_temp.expect('prefix: a dot before a number', arabic_prefix_tsquery('بوصة.125'), '{125}');
SELECT pg_temp.expect('prefix: a stopword before a slash is ignored', arabic_prefix_tsquery('في/شقة مكتب', 'simple'), '{121}');
SELECT pg_temp.expect('prefix: a hyphen splits two words', arabic_prefix_tsquery('wi-fi'), '{122}');
SELECT pg_temp.expect('prefix: a hyphen before a number', arabic_prefix_tsquery('covid-1'), '{123}');
SELECT pg_temp.expect('prefix: a hyphen inside a phone number', arabic_prefix_tsquery('010-123'), '{124}');
SELECT pg_temp.expect('prefix: a hyphen finds the number without one', arabic_prefix_tsquery('شاشة-125'), '{125}');
SELECT pg_temp.expect('prefix: brackets and marks around words', arabic_prefix_tsquery('(شاشة)، "بوصة"!'), '{120,125}');
DO $$ BEGIN
  IF arabic_prefix_tsquery('- . / !') IS NOT NULL THEN RAISE EXCEPTION 'FAIL only-punctuation prefix query should be NULL'; END IF;
END $$;

-- An "or" left dangling when the word next to it is a stopword (or when it is
-- typed at an end) is dropped, not searched as the English word "or".
-- A quoted "or" stays part of the phrase.
INSERT INTO places VALUES
  (140, 'مطعم النيل'),
  (141, 'كافيه النيل'),
  (142, 'this or that');
SELECT pg_temp.expect('or before a stopword is dropped', arabic_tsquery('مطعم or في'), '{23,140}');
SELECT pg_temp.expect('trailing or is dropped', arabic_tsquery('مطعم or'), '{23,140}');
SELECT pg_temp.expect('or after a stopword is dropped', arabic_tsquery('في or مطعم'), '{23,140}');
SELECT pg_temp.expect('double or from a stopword between them', arabic_tsquery('مطعم or من or كافيه'), '{23,140,141}');
SELECT pg_temp.expect('double or with punctuation between them', arabic_tsquery('مطعم or ( or كافيه'), '{23,140,141}');
SELECT pg_temp.expect('quoted or stays in the phrase', arabic_tsquery('"this or that"'), '{142}');
DO $$ BEGIN
  IF arabic_tsquery('or') IS NOT NULL THEN RAISE EXCEPTION 'FAIL lone or query should be NULL'; END IF;
  RAISE NOTICE 'ok  lone or is NULL';
END $$;

DROP TABLE places;
\echo 'search_test.sql: all checks passed'
