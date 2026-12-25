# arabic-search

[العربية](README.ar.md)

Arabic search that just works in PostgreSQL, with matching helpers for JavaScript/TypeScript and Python.

People type Arabic in many ways. A user searches for `مستشفي الامل` and your database has `مستشفى الأمل`. Someone pastes text from a PDF, and it is full of presentation forms like `ﺍﻟﺴﻼﻡ`. Prices are written `١٢٫٥` in one row and `12.5` in the next. Plain `LIKE` treats all of these as different words. Postgres's built-in Arabic full-text search already handles some of them, but it still misses others, like `ى` / `ي`, so the result can still be "no results".

`arabic-search` is one SQL file of plain functions (no extension to compile, nothing to pay for) that fixes this. The same rules are also published for JavaScript/TypeScript and Python, generated from one file, so your app and your database always agree.

**[Try it in your browser](https://sherifelshryf.github.io/arabic-search/)**: type a search and compare it with plain Postgres, nothing to install.

## What it adds over Postgres's own Arabic search

Postgres ships an `arabic` text search configuration. Tested on PostgreSQL 16, comparing `to_tsvector('arabic', …) @@ websearch_to_tsquery('arabic', …)` with this package:

| Stored text / what someone typed | Postgres `arabic` | arabic-search |
| --- | --- | --- |
| `الأمل` / `الامل`, `مدرسة` / `مدرسه` | matches | matches |
| tashkeel, tatweel, PDF presentation forms, `١٢٣` / `123` | matches | matches |
| `مستشفى` / `مستشفي`, `القرآن` / `القران`, `ٱلرحمن` / `الرحمن` | no match | matches |
| `مسؤول` / `مسئول`, `شؤون` / `شئون`, `شيء` / `شئ` | no match | matches |
| Persian `ک` `ی` and digits `۱۲۳`, decimal `١٢٫٥` / `12.5` | no match | matches |
| a zero-width non-joiner inside a word | no match | matches |
| `مطاعم في القاهرة` typed, stored text has no `في` | no match | matches |
| quoted phrase `"مدرسة في القاهرة"` | matches | matches |

Plain `LIKE` matched none of these pairs except identical text.

## What it folds together

| You might see | It becomes | Why |
| --- | --- | --- |
| `أ إ آ ٱ` | `ا` | hamza and madda forms of alef |
| `ى` | `ي` | alef maqsura |
| `ة` | `ه` | teh marbuta |
| `ؤ` / `ئ` | `و` / `ي` | hamza seats, so phone-typed `سوال` finds `سؤال` |
| `مسئول` `شئ` | `مسوول` `شي` | accepted hamza spellings unified: `مسئول` = `مسؤول`, `شئ` = `شيء` |
| `مُحَمَّدٌ` | `محمد` | harakat and Quranic marks removed |
| `كتــــاب` | `كتاب` | tatweel removed |
| `ﺍﻟﺴﻼﻡ` `ﻻ` `ﷲ` | `السلام` `لا` `الله` | PDF presentation forms and ligatures (Unicode NFKC) |
| `٠١٢٣` `۰۱۲۳` | `0123` | Arabic-Indic and Persian digits |
| `، ؛ ؟ ٪ ٫ « »` | `, ; ? % . " "` | Arabic punctuation |
| `ک ی` | `ك ي` | Persian keheh and yeh |
| `ڤ پ` | `ف ب` | letters for foreign v and p sounds, so `فيديو` finds `ڤيديو` |
| invisible marks, extra spaces | removed / one space | zero-width and direction marks, tabs, newlines |
| `iPhone` | `iphone` | ASCII letters lower-cased |

The full list lives in [`rules/rules.json`](rules/rules.json).

## Install (Postgres)

Requires PostgreSQL 13 or newer with a UTF8 database. Run the file once:

```bash
psql -d yourdb -f sql/arabic_search.sql
```

On a hosted Postgres (Supabase, Neon, RDS and others), paste the file into the SQL editor and run it. No superuser rights are needed. To remove everything, run `sql/uninstall.sql`.

## Use it

### Full-text search

```sql
-- once: index the column
CREATE INDEX places_name_fts ON places USING gin (arabic_tsvector(name));

-- every search
SELECT id, name
FROM places
WHERE arabic_tsvector(name) @@ arabic_tsquery('مستشفي الامل')
ORDER BY ts_rank(arabic_tsvector(name), arabic_tsquery('مستشفي الامل')) DESC;
```

`arabic_tsquery` understands web-search syntax (`"exact phrase"`, `or`, `-exclude`) and drops common Arabic stopwords, including Egyptian, Levantine, Gulf and Moroccan ones, only outside quoted phrases, so `مطاعم في القاهرة` doesn't require the word `في`. It uses Postgres's built-in `arabic` stemmer. For mixed Arabic and English text without stemming, pass `'simple'` as the second argument to both `arabic_tsvector` and `arabic_tsquery`.

### Search as you type

```sql
SELECT id, name FROM places
WHERE arabic_tsvector(name) @@ arabic_prefix_tsquery('المدر');   -- finds المدرسة
```

### Highlight the words that matched

Postgres's `ts_headline` doesn't know these spelling rules, so searching `مستشفي الامل` bolds `الأمل` but misses `مستشفى`. Split the stored text into words instead, and bold each word whose `arabic_tsvector` shares a word with the query. The spelling people see stays the spelling that was stored:

```sql
WITH terms AS (
  SELECT array_agg(replace(m[1], '''''', '''')) AS t
  FROM regexp_matches(arabic_tsquery('مستشفي الامل')::text,
                      '''((?:[^'']|'''')+)''', 'g') AS m
)
SELECT string_agg(
         CASE WHEN coalesce(tsvector_to_array(arabic_tsvector(w.word)) && terms.t, false)
              THEN '<b>' || w.word || '</b>'
              ELSE w.word END,
         ' ' ORDER BY w.n) AS highlighted
FROM terms,
     regexp_split_to_table('مستشفى الأمل التخصصي', '\s+')
       WITH ORDINALITY AS w(word, n);
-- <b>مستشفى</b> <b>الأمل</b> التخصصي
```

In a real table, replace the literal text with your column and the literal query with what the user typed, passed as a parameter (`arabic_tsquery($1)`). Escape each word before it goes into a web page, so stored text can't add its own HTML; only the `<b>` tags you add should reach the page.

### Typos (optional, needs the free `pg_trgm` extension)

```sql
CREATE EXTENSION IF NOT EXISTS pg_trgm;
CREATE INDEX places_name_trgm ON places USING gin (arabic_normalize(name) gin_trgm_ops);

SELECT id, name FROM places
WHERE arabic_normalize(name) % arabic_normalize('مستشقى الامال')
ORDER BY similarity(arabic_normalize(name), arabic_normalize('مستشقى الامال')) DESC
LIMIT 5;
```

Keep the `WHERE ... %` line. It lets Postgres use the index; with only `ORDER BY similarity(...)`, every row is checked. `%` keeps rows at least 0.3 similar; change that with `SET pg_trgm.similarity_threshold`.

### Simple matching without full-text search

```sql
SELECT * FROM products WHERE arabic_normalize(title) LIKE '%' || arabic_normalize($1) || '%';
```

This can use a trigram index like the one above (on `arabic_normalize(title)`) when the search text has 3 letters or more.

### Speed: when the text is normalized

With an index, Postgres normalizes each row once, when it is written. A search only normalizes what the user typed, then looks it up. Without an index, every search normalizes every row.

On a test table with 1 million short names (PostgreSQL 16), the same full-text search took about 3 ms with the index and 13 s without it.

The indexes above are enough for most tables. If you sort many matches with `ts_rank`, you can also store the result in a column, so it isn't computed again for each match:

```sql
ALTER TABLE places ADD COLUMN name_search tsvector
  GENERATED ALWAYS AS (arabic_tsvector(name)) STORED;
CREATE INDEX places_name_search ON places USING gin (name_search);

SELECT id, name FROM places
WHERE name_search @@ arabic_tsquery('مستشفي الامل');
```

### Plurals (optional)

Postgres's stemmer doesn't know broken plurals, so `مطاعم` doesn't find `مطعم`. The plurals add-on fixes that with a list of singular and plural pairs. It only changes the query, so your data and indexes stay as they are.

```bash
psql -d yourdb -f sql/arabic_search_plurals.sql   # after sql/arabic_search.sql
```

Then use `arabic_plural_tsquery` where you used `arabic_tsquery`, with the same index:

```sql
SELECT id, name FROM places
WHERE arabic_tsvector(name) @@ arabic_plural_tsquery('مطاعم القاهرة');
--  1 | مطعم القاهرة
--  2 | مطاعم القاهرة الكبرى
```

Add your own words any time:

```sql
INSERT INTO arabic_search_plurals VALUES ('دكان', 'دكاكين');
```

- It works on whole words, phrases, `-` and `or`. Search as you type (`arabic_prefix_tsquery`) is not expanded.
- A word only finds the other words in its own pairs. `شيخ` finds `شيوخ` and `مشايخ`, but `شيوخ` and `مشايخ` don't find each other unless you add that pair too.
- Words from the same root can match each other, with or without the add-on, because Postgres's stemmer gives them the same stem. For example `مكتب` already finds `مكتبة`, and `صيدلي` finds `صيدلية`.
- When two pairs share a stem, a word with that stem finds both pairs. For example `مكتب` and `مكتبة` already share a stem in Postgres, so `مكتبة` also finds `مكاتب`. `SELECT * FROM arabic_search_plurals` shows the stems of each pair.
- `arabic_plural_tsquery` is `STABLE`, not `IMMUTABLE`, because it reads the list. That's fine in a `WHERE` clause, but don't use it inside an index.
- After updating `sql/arabic_search.sql`, run `sql/arabic_search_plurals.sql` again. It keeps the words you added.

## Functions

| Function | Returns |
| --- | --- |
| `arabic_normalize(text)` | the normalized text; the base of everything else |
| `arabic_strip_tashkeel(text)` | text with only harakat and tatweel removed; letters untouched |
| `arabic_search_terms(text)` | normalized query words without stopwords |
| `arabic_tsvector(text, config = 'arabic')` | what you index |
| `arabic_tsquery(text, config = 'arabic')` | a query from what the user typed; `NULL` if only unquoted stopwords were typed |
| `arabic_prefix_tsquery(text, config = 'arabic')` | a prefix query for search-as-you-type; `NULL` if nothing is left |

All functions are `IMMUTABLE`, `STRICT` and `PARALLEL SAFE`, so they can be used in indexes.

## JavaScript / TypeScript

Same rules, no dependencies, works in the browser, Node, Deno, Bun and edge runtimes.

```bash
npm install arabic-search
```

```ts
import { normalizeArabic, stripTashkeel, searchTerms } from "arabic-search";

normalizeArabic("مُسْتَشْفَى الأمل");   // "مستشفي الامل"
searchTerms("مطاعم في القاهرة");          // ["مطاعم", "القاهره"]
```

Use it on both your data and the query before handing them to Fuse.js, MiniSearch or any client-side filter.

## Python

```bash
pip install arabic-search
```

```python
from arabic_search import normalize_arabic, search_terms

normalize_arabic("مُسْتَشْفَى الأمل")   # "مستشفي الامل"
```

## Known limits

- `على` and the name `علي` become the same word. That is why `على` is not in the stopword list.
- Broken plurals are not stemmed by Postgres's `arabic` stemmer, so `مطاعم` does not find `مطعم`. The [plurals add-on](#plurals-optional) covers the words in its list.
- Only ASCII letters are lower-cased, so every language gives exactly the same result.
- After updating to a new version, rebuild indexes that use these functions (`REINDEX`), because normalized text can change between versions. If you store the result in a column, refresh it too: `UPDATE places SET name = name;`.

## Changing the rules

Edit `rules/rules.json`, then run:

```bash
python3 scripts/generate.py
```

This rewrites `sql/arabic_search.sql` and the rule tables for JavaScript and Python, so they can never drift apart.

The plurals list is `rules/synonyms.csv`: one `singular,plural` pair per line, no header. The same command turns it into `sql/arabic_search_plurals.sql`.

## Tests

Every language runs the same cases from [`tests/cases.json`](tests/cases.json), and `tests/search_test.sql` checks real searches end to end in Postgres, including that the index is used.

```bash
bash scripts/test.sh "-h localhost -U postgres"   # needs psql, node 18+, python 3.9+
```

## Contributing

New rules, test cases from real Arabic text and bug reports are all welcome. See [CONTRIBUTING.md](CONTRIBUTING.md) to get started.

## License

MIT
