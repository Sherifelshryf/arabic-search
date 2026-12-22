-- Removes everything arabic_search.sql created. Drop any index that uses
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
