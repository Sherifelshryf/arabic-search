#!/usr/bin/env bash
# Runs every test. Argument: psql connection options for a server you can
# create a scratch database on, e.g.  scripts/test.sh "-h localhost -U postgres"
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CONN="${1:-}"
DB="arabic_search_test_$$"

python3 -I "$ROOT/scripts/generate.py"
if git -C "$ROOT" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  git -C "$ROOT" diff --quiet -- sql js/src python || { echo "generated files are out of date: run scripts/generate.py and commit"; exit 1; }
fi

psql $CONN -X -q -c "CREATE DATABASE $DB"
trap 'psql $CONN -X -q -c "DROP DATABASE IF EXISTS $DB"' EXIT
psql $CONN -d "$DB" -X -q -v ON_ERROR_STOP=1 -f "$ROOT/sql/arabic_search.sql"
python3 -I "$ROOT/tests/run_sql_cases.py" "$CONN -d $DB"
psql $CONN -d "$DB" -X -v ON_ERROR_STOP=1 -f "$ROOT/tests/search_test.sql" 2>&1 | grep -E "ok |skip|FAIL|passed"
psql $CONN -d "$DB" -X -q -v ON_ERROR_STOP=1 -f "$ROOT/sql/arabic_search_plurals.sql"
psql $CONN -d "$DB" -X -v ON_ERROR_STOP=1 -f "$ROOT/tests/plurals_test.sql" 2>&1 | grep -E "ok |skip|FAIL|passed"
psql $CONN -d "$DB" -X -q -v ON_ERROR_STOP=1 -f "$ROOT/sql/uninstall.sql"

python3 -I "$ROOT/python/test_cases.py"
(cd "$ROOT/js" && npm install --no-audit --no-fund --silent && npm test --silent 2>&1 | grep -E "^# (pass|fail)")
