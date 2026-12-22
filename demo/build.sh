#!/usr/bin/env bash
# Puts the demo page together in demo/_site: the page, the SQL files from this
# repo, and PGlite (Postgres for the browser, Apache-2.0) from npm.
#   bash demo/build.sh
#   python3 -m http.server -d demo/_site 8000     then open http://localhost:8000
set -euo pipefail
cd "$(dirname "$0")"
VERSION=0.6.2
SHA256=98ae7bdf3c1bfa9157a0130b46457587d6ed777101e5af316e4fa24944180976

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
(cd "$TMP" && npm pack --silent "@electric-sql/pglite@$VERSION" >/dev/null)
TGZ="$TMP/electric-sql-pglite-$VERSION.tgz"
echo "$SHA256  $TGZ" | sha256sum -c --quiet
tar -xzf "$TGZ" -C "$TMP"
PKG="$TMP/package"

rm -rf _site
mkdir -p _site/pglite _site/sql
cp index.html style.css app.js worker.js engine.js samples.js icon.svg share.png _site/
cp -r fonts _site/
cp ../sql/arabic_search.sql ../sql/arabic_search_plurals.sql _site/sql/
cp "$PKG"/dist/index.js "$PKG"/dist/chunk-*.js "$PKG"/LICENSE _site/pglite/
# The big files are packed here, so the download is small on any host.
for f in pglite.wasm pglite.data initdb.wasm; do gzip -9nc "$PKG/dist/$f" > "_site/pglite/$f.gz"; done
node -e '
  const fs = require("fs"), d = "_site/pglite/";
  const sizes = Object.fromEntries(fs.readdirSync(d).filter(f => f.endsWith(".gz")).map(f => [f, fs.statSync(d + f).size]));
  fs.writeFileSync(d + "files.json", JSON.stringify(sizes));
  console.log("Built demo/_site,", (Object.values(sizes).reduce((a, b) => a + b) / 1e6).toFixed(1), "MB of Postgres files");'
