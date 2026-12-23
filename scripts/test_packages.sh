#!/usr/bin/env bash
# Builds the npm and Python packages, installs them in an empty folder
# and calls them. No database needed.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

cp -r "$ROOT/js" "$TMP/js"
rm -rf "$TMP/js/dist" "$TMP/js/node_modules"
mkdir "$TMP/app"
(cd "$TMP/js" && npm install --no-audit --no-fund --silent && rm -rf dist && npm pack --silent --pack-destination "$TMP/app" >/dev/null)
cd "$TMP/app"
tar -tzf arabic-search-*.tgz | sort > files.txt
for f in dist/index.js dist/index.d.ts README.md LICENSE; do
  grep -qx "package/$f" files.txt || { echo "npm package is missing $f"; exit 1; }
done
echo '{"private":true,"type":"module"}' > package.json
npm install --no-audit --no-fund --silent ./arabic-search-*.tgz
node -e 'import("arabic-search").then(m => { if (m.normalizeArabic("مُسْتَشْفَى") !== "مستشفي") process.exit(1) })'
echo "ok   npm package"

cp -r "$ROOT/python" "$TMP/python"
python3 -m venv "$TMP/venv"
"$TMP/venv/bin/pip" install -q "$TMP/python"
"$TMP/venv/bin/python" -I -c '
import arabic_search, pathlib
assert arabic_search.normalize_arabic("مُسْتَشْفَى") == "مستشفي"
assert (pathlib.Path(arabic_search.__file__).parent / "py.typed").exists()'
echo "ok   Python package"
