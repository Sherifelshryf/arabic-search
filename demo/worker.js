// Runs Postgres off the main thread, so the page stays smooth.
import { PGlite } from "./pglite/index.js";
import { setup, addLine, search } from "./engine.js";
import { rows } from "./samples.js";

const text = async (url) => {
  const r = await fetch(url);
  if (!r.ok) throw new Error(`${url}: ${r.status}`);
  return r.text();
};

let db;
let got = 0;

async function bytes(name, total) {
  const r = await fetch(`./pglite/${name}`);
  if (!r.ok) throw new Error(`${name}: ${r.status}`);
  const parts = [];
  const reader = r.body.getReader();
  for (;;) {
    const { done, value } = await reader.read();
    if (done) break;
    parts.push(value);
    got += value.length;
    postMessage({ type: "progress", got: Math.min(got, total), total });
  }
  const blob = new Blob(parts);
  // Some servers unpack .gz files on the way, so look at the first two bytes.
  const head = new Uint8Array(await blob.slice(0, 2).arrayBuffer());
  if (head[0] !== 0x1f || head[1] !== 0x8b) return blob;
  return new Response(blob.stream().pipeThrough(new DecompressionStream("gzip"))).blob();
}

const compile = async (blob) => WebAssembly.compile(await blob.arrayBuffer());

async function start() {
  const files = JSON.parse(await text("./pglite/files.json"));
  const total = Object.values(files).reduce((a, b) => a + b, 0);
  const [wasm, initdb, data, ...sql] = await Promise.all([
    bytes("pglite.wasm.gz", total),
    bytes("initdb.wasm.gz", total),
    bytes("pglite.data.gz", total),
    text("./sql/arabic_search.sql"),
    text("./sql/arabic_search_plurals.sql"),
  ]);
  postMessage({ type: "starting" });
  db = await PGlite.create({
    pgliteWasmModule: await compile(wasm),
    initdbWasmModule: await compile(initdb),
    fsBundle: data,
  });
  postMessage({ type: "ready", version: await setup(db, sql, rows) });
}

const ready = start();
ready.catch((e) => postMessage({ type: "failed", message: String(e?.message ?? e) }));

onmessage = async ({ data: m }) => {
  try {
    await ready;
    if (m.add) await addLine(db, m.add);
    postMessage({ type: "results", n: m.n, ...(await search(db, m.q, m.plurals)) });
  } catch (e) {
    postMessage({ type: "error", n: m.n, message: String(e?.message ?? e) });
  }
};
