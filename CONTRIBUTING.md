# Contributing to arabic-search

Thank you for helping. Arabic is written in many ways, and every rule or test case you add makes search work for more people.

Everything you need is free: Git, Python, Node.js and PostgreSQL. You don't need an account anywhere except GitHub.

## What you need

- **Git**
- **Python 3.9 or newer** (runs the generator and the Python tests; no packages to install)
- **Node.js 18 or newer** (runs the JavaScript tests)
- **PostgreSQL 13 or newer** with a UTF8 database. Any of these works:
  - a local install from [postgresql.org/download](https://www.postgresql.org/download/)
  - Docker: `docker run --rm -e POSTGRES_PASSWORD=postgres -p 5432:5432 postgres:16`
- **bash** for `scripts/test.sh`. On Windows, use Git Bash or WSL for now.

## How the project is laid out

```
rules/rules.json        the rules: the one file you edit to change how text is normalized
scripts/generate.py     turns rules.json into the SQL file and the JS/Python rule tables
sql/arabic_search.sql   GENERATED: the install file people run on their database
rules/synonyms.csv      the plurals list: one singular,plural pair per line
sql/arabic_search_plurals.sql   GENERATED from synonyms.csv: the optional plurals add-on
js/src/index.ts         the JavaScript/TypeScript helper (hand-written)
js/src/rules.generated.ts      GENERATED
python/arabic_search/__init__.py   the Python helper (hand-written)
python/arabic_search/_rules.py     GENERATED
tests/cases.json        shared test cases: SQL, JavaScript and Python must all give these results
tests/search_test.sql   end-to-end search checks inside Postgres
tests/plurals_test.sql  checks for the plurals add-on
scripts/test.sh         runs every test
```

Never edit a GENERATED file by hand. Change `rules/rules.json` or `scripts/generate.py`, then regenerate.

## Get started

```bash
git clone https://github.com/<your-username>/arabic-search.git
cd arabic-search
python3 scripts/generate.py
```

The generator prints a line like `generated v0.4.0: 52 mapped chars, 106 deleted chars, 39 stopwords, 126 plural pairs`. If `git status` then shows no changes, your copy is in sync.

## Run the tests

Give `scripts/test.sh` the `psql` options for a server where you may create a scratch database. With the Docker command above:

```bash
PGPASSWORD=postgres bash scripts/test.sh "-h localhost -U postgres"
```

You should see:

```
SQL cases: 56/56 passed
search_test.sql: all checks passed
Python cases: 56/56 passed
# pass 3
# fail 0
```

(The numbers grow as cases are added.) The script creates a temporary database, installs the SQL file, runs every test, uninstalls, drops the database and runs the JavaScript and Python tests. It never touches your other databases.

You can also run one part at a time:

```bash
python3 python/test_cases.py                         # Python only, no database needed
cd js && npm install && npm test                     # JavaScript only, no database needed
python3 tests/run_sql_cases.py "-h localhost -U postgres -d yourdb"   # SQL cases, after installing sql/arabic_search.sql
bash scripts/test_packages.sh                         # builds and installs both packages, no database needed
```

GitHub runs the same tests on PostgreSQL 13, 14, 15, 16 and 17 for every pull request.

## Change or add a rule

1. Edit `rules/rules.json`:
   - `map`: one character becomes another (for example `ى` becomes `ي`). Code points are written in hex.
   - `tashkeel`, `tatweel`, `delete`: ranges of characters that are removed.
   - `context`: rules that depend on the next character, as regular expressions. Use only syntax that PostgreSQL, JavaScript and Python all understand (character classes, `(?=...)`, `$`), and write Arabic letters as `\uXXXX`.
   - `stopwords`: words a search query ignores. Write them as people type them; the generator normalizes them.
2. Run `python3 scripts/generate.py`.
3. Add test cases (next section) that show the change, and one that shows a word that must **not** change.
4. Run the tests.

A rule change changes the normalized text, so anyone who updates will need to rebuild their indexes. Say so in your pull request and in the changelog.

## Add test cases

`tests/cases.json` has three lists:

```json
"normalize":      [["input", "expected output", "why this case matters"]],
"strip_tashkeel": [["input", "expected output"]],
"search_terms":   [["query", ["expected", "words"]]]
```

Every case runs in SQL, JavaScript and Python, so one line tests all three.

For a real search, add a row to the `places` table in `tests/search_test.sql` and a check like:

```sql
SELECT pg_temp.expect('what this proves', arabic_tsquery('your query'), '{id}');
```

Good test cases come from real text: a spelling you saw on a sign, in a news article, or typed on a phone.

## What a good pull request looks like

- **One change per pull request**, with a title that says what changes, such as "Remove stopwords that have punctuation attached".
- **Tests** that fail before your change and pass after it.
- **Generated files committed.** Run `python3 scripts/generate.py` and commit what it changes.
- **A line in `CHANGELOG.md`** under `## Unreleased`.
- **Arabic examples in the description**: what someone typed, what they expected to find, and what happens now.
- **Trade-offs said out loud.** Folding two spellings together helps some searches and can hurt others (for example, `على` and the name `علي` become one word). Name any word your change could wrongly match.

If you're not sure a rule is right, open an issue first and give examples. Native speakers of any Arabic dialect are very welcome to argue about spelling.

## Start here

Issues labelled **good first issue** are small and come with what to change, where, and how to know it's done. Comment on the issue before you start so two people don't do the same work.

## License

By contributing, you agree that your contribution is released under the project's [MIT License](LICENSE).
