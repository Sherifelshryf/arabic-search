# Changelog

All notable changes to this project are listed here. Versions follow [Semantic Versioning](https://semver.org/).

## Unreleased

### Fixed
- An `or` left dangling when the word next to it is a stopword is now dropped instead of being searched as the English word "or", so `مطعم or في` and `في or مطعم` find `مطعم`, and `مطعم or من or كافيه` finds either. A quoted `"this or that"` is unchanged (#73). Only the query changes; no index rebuild is needed.
- `arabic_tsquery` now returns `NULL` when only a quote or a minus has been typed (`"`, `""`, `-`), instead of an empty query with a Postgres notice (#14).
- `arabic_tsquery` and `arabic_plural_tsquery` now also return `NULL` when only other punctuation has been typed (such as `/` or `- . / !`), instead of an empty query.

### Upgrading
- Run `sql/arabic_search.sql` again. If your text has `چ`, rebuild the indexes that use `arabic_tsvector` or `arabic_normalize` (`REINDEX INDEX your_index;`). If you store their result in a column, refresh it too (`UPDATE places SET name = name;` for a generated column). Until then, searches for words with this letter miss rows. If your text doesn't have `چ`, there is nothing to rebuild for this change.
- If your text has `ىء` or `یء` (as in `شىء`), rebuild the indexes that use `arabic_tsvector` or `arabic_normalize` (`REINDEX INDEX your_index;`). If you store their result in a column, refresh it too (`UPDATE places SET name = name;` for a generated column). Until then, searches for those words miss rows. If your text doesn't have them, there is nothing to rebuild.
- If your text has numbers stuck to Arabic words (as in `1500جنيه` or `١٢٠م`), rebuild the indexes that use `arabic_tsvector` (`REINDEX INDEX your_index;`), and refresh a column that stores its result. Until then, searches for those words miss rows. `arabic_normalize` gives the same text as before.
- If your text comes from PDFs, it may have isolated tashkeel forms (`U+FC5E` to `U+FC63`, `U+FE70` to `U+FE7E`). Rebuild the same indexes and refresh the same columns for those too.
- JavaScript and Python: if you saved normalized text that had `چ` or isolated tashkeel forms, normalize it again.
- If your text has curly single quotes (`‘` or `’`), rebuild the indexes that use `arabic_tsvector` or `arabic_normalize` (`REINDEX INDEX your_index;`). If you store their result in a column, refresh it too (`UPDATE places SET name = name;` for a generated column). Until then, full-text and normalized searches for those words can miss rows. If your text doesn't have them, there is nothing to rebuild. JavaScript and Python: if you saved normalized text with curly single quotes, normalize it again.
- If your text has numbers with a thousands separator (`١٬٢٥٠`, `1,250` or `١،٢٥٠`), rebuild the indexes that use `arabic_tsvector` or `arabic_normalize` (`REINDEX INDEX your_index;`). If you store their result in a column, refresh it too (`UPDATE places SET name = name;` for a generated column). Until then, searches for those numbers miss rows. If your text doesn't have them, there is nothing to rebuild. JavaScript and Python: if you saved normalized text with such numbers, normalize it again.
- If your text has honorific signs above names (`U+0610` to `U+061A`, as in `محمدؐ`), rebuild the indexes that use `arabic_tsvector` or `arabic_normalize` (`REINDEX INDEX your_index;`). If you store their result in a column, refresh it too (`UPDATE places SET name = name;` for a generated column). Until then, searches for those names miss rows. If your text doesn't have them, there is nothing to rebuild. JavaScript and Python: if you saved normalized text with these signs, normalize it again.

### Added
- `چ` now matches `ج`, so `جينز` finds `چينز`.
- Plurals add-on: dual forms for `غرفة`, `شقة`, `سنة`, `شهر`, `يوم`, `ساعة`, `محل`, `دور`, `باب` and `سيارة` now find their singular and vice versa (#39).
- Plurals add-on: school and work words such as `درس`, `مدير`, `خبير` and `وظيفة` now find their plurals and the other way round (#66). Run `sql/arabic_search_plurals.sql` again to get them.
- `scripts/test.py`: run every test on Windows without bash, Git Bash or WSL (#3, #8, thanks @haosonqw1322-arch).
- Question words `أين`, `كيف`, `لماذا`, `ليه` and `ازاي`, and the `بتوع`, `بتاعي`, `بتاعك` and `بتاعنا` forms of `بتاع`, are now skipped like the other stopwords, so `أين مطعم سمك` and `ازاي مطعم سمك` both find `مطعم سمك` (#53).

### Fixed
- Names written joined or split now find each other: `عبدالرحمن` finds `عبد الرحمن` and `عبد الله` finds `عبدالله` (#69). If your text has names like these, rebuild the indexes that use `arabic_tsvector` or `arabic_normalize` (`REINDEX INDEX your_index;`) and refresh a column that stores their result; JavaScript and Python: normalize saved text again.
- Curly single quotes (`‘` and `’`, as phones type) now normalize to a plain apostrophe, so `Levi’s` matches `Levi's` (#68).
- `arabic_strip_tashkeel`, `stripTashkeel` and `strip_tashkeel` join a letter with a hamza mark stored after it (Unicode NFC) before removing the marks, so `آمال أحمد` saved that way, as some file names from a Mac and some copied text are, keeps its `آ` and `أ` (#54).
- `شىء`, `سىء` and `شیء` now normalize like `شيء` and `سيء`, so `شيء` finds `أي شىء` and `سيء` finds `عمل سىء` (#52).
- Isolated tashkeel forms from PDFs, such as `U+FC60` (shadda with fatha), no longer split a word in two, so `محمد` finds a `محمد` that has one inside it (#61).
- `إيه` and `امتى` are not stopwords: they normalize to `ايه` and `امتي`, the same words as `آية` and `أمتي`, so searching `آية الكرسي` no longer drops its first word and `امتى` still finds `أمتي` (#53).
- A hamza after `ى`/`ی`/`ي` is no longer treated as final when the next letter is one the letter map folds (`ک`, `ہ`, `ھ`, `ٱ`-`ٳ`, `پ`, `چ`, `ڤ`, `ۀ`, `ە`): `شىءک` now normalizes like `شيءك` instead of dropping the hamza (#52).
- A number stuck to an Arabic word is now searched as two words, so `1500` finds `السعر ١٥٠٠جنيه`, `120متر` finds `١٢٠ متر` and `ايفون 15` finds `ايفون15`. Latin letters stay with their number: `ABC123` is still one word (#51).
- Search-as-you-type now finds `سيارات` from `سيار` and `فواتير` from `فوات` (#43). It tries dropping the first letter only if at least three Arabic letters remain, so `سعر` does not match `عرض`. Only the query changes; no additional index rebuild is needed.
- Search-as-you-type now splits words at punctuation and no longer glues them together, so `12.5` finds `شاشة 12.5 بوصة`, `شقة/مكتب` finds `شقة/مكتب للايجار`, and `wi-fi`, `covid-19` and `010-1234567` find themselves (#67). Only the query changes; no index rebuild is needed.
- A number with a thousands separator is one word, so `1250`, `1,250`, `١،٢٥٠` and `١٬٢٥٠` all find each other. `٬` is removed between any two digits, and a comma (`,` or `،`) only before exactly three digits, so `12,5` stays as it is. A list without spaces such as `10,200` is read as one number (#15).
- Honorific signs written above a name (`U+0610` to `U+061A`, as in `محمدؐ`) are removed like tashkeel, so `محمد` finds the name. `arabic_strip_tashkeel`, `stripTashkeel` and `strip_tashkeel` remove them too (#76).

## 0.6.0 (2026-12-29)

### Upgrading
- Run `sql/arabic_search.sql` again. The plurals add-on hasn't changed, so its file doesn't need to run again.
- If your text has `ھ` (Urdu heh doachashmee, U+06BE), rebuild the indexes that use `arabic_tsvector` or `arabic_normalize` (`REINDEX INDEX your_index;`). If you store their result in a column, refresh it too (`UPDATE places SET name = name;` for a generated column). Until then, searches for words with this letter miss rows, even ones 0.5.0 found.
- If your text doesn't have `ھ`, there is nothing to rebuild. The `ال` fix only changes the query.
- JavaScript and Python: if you saved normalized text that had `ھ`, normalize it again. The `ال` fix is in the SQL file, not in these packages.

### Added
- `ھ` now matches `ه`, so `زهرة` finds `زھرة` (#28, #34, thanks @zeyadsleem).
- Demo page: searching only a very common word such as `في` or `من` now says arabic-search skips it and asks for another word, instead of looking broken (#24, #35, thanks @zeyadsleem).
- CI now runs the tests on PostgreSQL 18 and 19 as well (#23, #36, thanks @Vivekbhamboo7).

### Fixed
- `شركة` now finds `الشركة`, and the other way round. Many common words, like `مدرسة`, `سيارة` and `فندق`, were missed when only one side had `ال`. `arabic_tsquery` and `arabic_prefix_tsquery` now look for both stems (#37).

## 0.5.0 (2026-12-26)

### Upgrading
- Run `sql/arabic_search.sql` again. If you use the plurals add-on, run `sql/arabic_search_plurals.sql` again after it.
- If your text has `ڤ` or `پ`, rebuild the indexes that use `arabic_tsvector` or `arabic_normalize` (`REINDEX INDEX your_index;`). If you store their result in a column, refresh it too (`UPDATE places SET name = name;` for a generated column). Until then, searches for words with these letters miss rows, even ones 0.4.1 found.
- If your text has neither letter, there is nothing to rebuild. The other changes only affect the query.
- JavaScript and Python: if you saved normalized text that had `ڤ` or `پ`, normalize it again.

### Added
- `ڤ` now matches `ف` and `پ` matches `ب`, so `فيديو` finds `ڤيديو` and `بيتزا` finds `پيتزا` (#10, #31, thanks @mohmad-dev).
- Moroccan, Levantine and Gulf stopwords such as `ديال`, `شو`, `وين` and `الحين`, so `وين مطعم` finds `مطعم` (#29, #30, thanks @mohmad-dev). Like the other stopwords, they are ignored while typing too: `شو` alone finds nothing, `شور` finds `شوربة`.
- Arabic README (`README.ar.md`), linked from `README.md` (#11, #21, thanks @zeyadsleem).
- README: how to highlight the words that matched, keeping the stored spelling (#27, #33, thanks @zeyadsleem).
- The JavaScript and Python packages are on npm and PyPI: `npm install arabic-search`, `pip install arabic-search`.

### Fixed
- `arabic_prefix_tsquery` now finds `الصيدلية` as soon as you type `الص` (#22, #32, thanks @jeremyjpj0916).
- The Python package no longer uses a license setting that setuptools stops supporting in February 2027.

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
