// Runs every example search on the built demo and checks it does what the page
// says. Run demo/build.sh first, then: node demo/test.mjs
import { readFile } from "node:fs/promises";
import { gunzipSync } from "node:zlib";
import { setup, addLine, search } from "./_site/engine.js";
import { rows, examples } from "./_site/samples.js";
import { PGlite } from "./_site/pglite/index.js";

const file = (name) => readFile(new URL("./_site/" + name, import.meta.url));
const gz = async (name) => gunzipSync(await file(`pglite/${name}.gz`));
const db = await PGlite.create({
  pgliteWasmModule: await WebAssembly.compile(await gz("pglite.wasm")),
  initdbWasmModule: await WebAssembly.compile(await gz("initdb.wasm")),
  fsBundle: new Blob([await gz("pglite.data")]),
});
const sql = ["sql/arabic_search.sql", "sql/arabic_search_plurals.sql"];
const version = await setup(db, await Promise.all(sql.map(async (f) => (await file(f)).toString())), rows);
console.log("PostgreSQL", version);

let fails = 0;
const check = (label, ok) => { if (!ok) fails++; console.log(ok ? "ok  " : "FAIL", label); };
const text = (r) => r.words.map(([w]) => w).join(" ");
for (const { q, expect } of examples) {
  const { stock, ours } = await search(db, q, true);
  const a = stock.map((r) => r.id), b = ours.map((r) => r.id);
  const keeps = a.every((id) => b.includes(id));
  const same = keeps && a.length === b.length;
  const ok = expect === "more" ? keeps && b.length > a.length : expect === "same" ? same && a.length > 0 : !a.length && !b.length;
  check(`${q}: Postgres ${a.length}, arabic-search ${b.length} (${expect})`, ok);
  check(`${q}: every line has a marked word`, [...stock, ...ours].every((r) => r.words.some(([, hit]) => hit)));
  if (process.argv.includes("-v")) for (const [k, l] of [["pg  ", stock], ["ours", ours]]) for (const r of l) console.log("    ", k, text(r), "<", r.words.filter((w) => w[1]).map((w) => w[0]).join(" "));
}
check("plurals off: مطاعم finds one line", (await search(db, "مطاعم", false)).ours.length === 1);
for (const q of ["", "   ", "في", "'\"", "a' OR 1=1 --", "\\ : & | ! ( )", "-مطعم"]) {
  check(`odd input ${JSON.stringify(q)}`, await search(db, q, true).then(() => true, (e) => (console.log(e.message), false)));
}
await addLine(db, "قلم رصاص <b>جديد</b>");
check("an added line is found", (await search(db, "قلم", true)).ours.length === 1);
console.log(fails ? `${fails} failed` : "all passed");
process.exit(fails ? 1 : 0);
