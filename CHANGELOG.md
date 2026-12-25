# Changelog

All notable changes to this project are listed here. Versions follow [Semantic Versioning](https://semver.org/).

## Unreleased

### Upgrading
- Run `sql/arabic_search.sql` again. Only the prefix query changed, so existing indexes need no rebuild.

### Fixed
- `arabic_prefix_tsquery` now finds `الصيدلية` as soon as you type `الص` (#22).

### Added
- Arabic README (`README.ar.md`), linked from `README.md` (#11).
- The JavaScript and Python packages are on npm and PyPI: `npm install arabic-search`, `pip install arabic-search`.
- README: how to highlight the words that matched, keeping the stored spelling (#27).

## 0.4.1 (2026-12-23)

### Upgrading
- Nothing to run in your database. The search rules and SQL functions are the same as in 0.4.0.

### Fixed
- `npm pack` now ships the built code, a README and the license, instead of an empty package (#16).
- `pip install ./python` works (#17).

## 0.4.0 (2026-12-22)

### Upgrading
- Run `sql/arabic_search.sql` again. `arabic_tsvector` gives the same output as before, so full-text indexes and stored `tsvector` columns need nothing.
- `arabic_normalize` now turns curly double quotes (“ ” „) into `"`. If you index `arabic_normalize` (the trigram or `LIKE` recipes) or store its result in a column, and your text has those quotes, rebuild that index (`REINDEX INDEX your_index;`) and refresh that column (`UPDATE places SET name = name;`).

### Added
- Plurals add-on: `sql/arabic_search_plurals.sql` and `arabic_plural_tsquery`, so `مطاعم` finds `مطعم` and the other way round. Optional, and it doesn't change existing indexes. Word list by @kareemkhaalil (#12, #19).

### Fixed
- Curly double quotes (“ ” „) now work for exact phrase search, like straight quotes and « » (#9, thanks @haseemajaz).

## 0.3.0 (2026-12-22)

### Upgrading
- No `REINDEX` needed when updating from 0.2.0: only the query functions (`arabic_search_terms`, `arabic_tsquery`) changed. `arabic_normalize` and `arabic_tsvector` give the same output as before.

### Fixed
- README: corrected the claim that Postgres's own full-text search treats all Arabic spellings as different, and added a tested comparison with it.
- Stopwords with attached punctuation are removed from queries without changing the remaining tokens (#1, thanks @Ash1-gif).
- Keep stopwords inside quoted phrases in `arabic_tsquery` so the exact phrase matches (#2, thanks @cyber-suraj).

### Added
- `CONTRIBUTING.md`: how to set up, change a rule, add test cases and run the tests.
- The Python helper is now marked as typed (`py.typed`), so type checkers use its type hints (#4, thanks @elmehdibajji45-lang).

## 0.2.0 (2026-12-22)

### Fixed
- `مسؤول` and `مسئول` now match, and so do other accepted hamza spellings before waw: `شؤون` / `شئون`, `رؤوف` / `رءوف`.
- A final hamza after yeh is unified: `شيء` / `شئ`, `سيء` / `سيئ`, `بطيء` / `بطئ`.
- Phone-typed words without hamza still match (`سوال` finds `سؤال`).

### Changed
- Normalized text changes for these words, so rebuild indexes that use `arabic_normalize`, `arabic_tsvector` or the trigram recipe after updating (`REINDEX INDEX your_index;`).

## 0.1.0 (2026-12-22)

First release.

### Added
- `sql/arabic_search.sql`: plain SQL functions for any PostgreSQL 13+ database (UTF8), no extension needed:
  `arabic_normalize`, `arabic_strip_tashkeel`, `arabic_search_terms`, `arabic_tsvector`, `arabic_tsquery`, `arabic_prefix_tsquery`.
- Folds hamza and madda forms of alef, alef maqsura, teh marbuta, hamza seats, Persian letters, Arabic-Indic and Persian digits, Arabic punctuation; removes tashkeel, tatweel and invisible marks; fixes PDF presentation forms (NFKC).
- Full-text search with Postgres's built-in `arabic` stemmer, web-search syntax, Arabic and Egyptian stopwords, and search-as-you-type.
- Works with `pg_trgm` for typo-tolerant search.
- JavaScript/TypeScript and Python helpers with exactly the same rules, generated from `rules/rules.json`.
- Shared test cases for SQL, JavaScript and Python, end-to-end search tests, and CI on PostgreSQL 13, 14, 15, 16 and 17.

### Known limits
- `مسؤول` and `مسئول` do not match each other yet.
- `على` and the name `علي` normalize to the same word.
- Broken plurals (`مطاعم` / `مطعم`) are not stemmed together.
