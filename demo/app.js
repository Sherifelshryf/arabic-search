import { rows, examples } from "./samples.js";
import { SQL } from "./engine.js";

const $ = (id) => document.getElementById(id);
const el = (tag, props = {}, ...kids) => {
  const e = Object.assign(document.createElement(tag), props);
  e.append(...kids);
  return e;
};
// Right to left when the first letter is Arabic.
const dirOf = (t) => (/^[^A-Za-z]*[\u0620-\u08ff\ufb50-\ufefc]/.test(t) ? "rtl" : "ltr");
const lines = [...rows];
let ready = false;
let failed = false;
let asked = 0;

for (const x of examples) {
  const b = el("button", { type: "button", lang: "ar", dir: dirOf(x.q), textContent: x.q });
  b.onclick = () => { $("q").value = x.q; go(); };
  $("examples").append(b);
}

// Highlights the words that matched. Words next to each other share one
// highlight, and commas stay outside it.
function highlight(words) {
  const out = [];
  let run = [];
  const close = () => {
    if (!run.length) return;
    const [, text, tail] = run.join(" ").match(/^(.*?)([،,.؛:!؟?)]*)$/);
    out.push(el("mark", { textContent: text }), tail);
    run = [];
  };
  for (const [word, hit] of words) {
    if (hit) { if (!run.length && out.length) out.push(" "); run.push(word); continue; }
    close();
    out.push(out.length ? " " : "", word);
  }
  close();
  return out;
}

function drawAds() {
  $("ads").replaceChildren(...lines.map((t) => el("li", { dir: dirOf(t), textContent: t })));
  $("total").textContent = lines.length;
}

// Long lists start short, so on a phone the second list stays close.
const SHORT = 5;

function drawList(id, found, isNew = () => false) {
  $(id + "-count").textContent = found.length === 1 ? "1 result" : `${found.length} results`;
  $(id).replaceChildren(...(found.length
    ? found.map((r) => {
        const li = el("li", { dir: dirOf(r.words.map(([w]) => w).join(" ")), lang: "ar" }, ...highlight(r.words));
        if (isNew(r.id)) {
          li.className = "new";
          li.append(el("span", { className: "sr", lang: "en", textContent: " (Postgres missed this)" }));
        }
        return li;
      })
    : [el("li", { className: "none", textContent: "No results" })]));
  const rest = found.length > SHORT + 1 ? [...$(id).children].slice(SHORT) : [];
  for (const li of rest) li.hidden = true;
  const all = $(id + "-all");
  all.hidden = !rest.length;
  all.textContent = `Show all ${found.length}`;
  all.onclick = () => { for (const li of rest) li.hidden = false; all.hidden = true; };
}

function say(title, why = "", link) {
  $("title").textContent = title;
  $("why").replaceChildren(why, ...(link ? [" ", el("a", { textContent: link[0], href: link[1] })] : []));
}

function clear(title, why) {
  for (const id of ["pg", "as"]) { $(id).replaceChildren(); $(id + "-count").textContent = ""; $(id + "-all").hidden = true; }
  $("key").hidden = true;
  say(title, why);
}

const idle = () => clear("Type a word to search the ads.");
const ads = (n) => (n === 1 ? "1 ad" : `${n} ads`);

function show(m) {
  const q = $("q").value.trim();
  if (m.n !== asked || !q) return;
  const pg = new Set(m.stock.map((r) => r.id));
  const as = new Set(m.ours.map((r) => r.id));
  const missed = m.ours.filter((r) => !pg.has(r.id)).length;
  const extra = m.stock.filter((r) => !as.has(r.id)).length;
  drawList("pg", m.stock);
  drawList("as", m.ours, (id) => !pg.has(id));
  $("key").hidden = !missed;
  const x = examples.find((x) => x.q === q && (!x.plurals || $("plurals").checked));
  // Nothing was left to search for: every word typed is one arabic-search
  // skips. Say so instead of "left out", which looks like a bug. (Quotes or
  // punctuation alone are also empty, but they are not common words.)
  if (m.empty && /[\u0620-\u08ff]/.test(q)) {
    say(`Nothing left to search for in “${q}”: arabic-search skips very common words. Add another word.`);
    return;
  }
  say(missed ? `Postgres missed ${ads(missed)}.`
    : extra ? `arabic-search left out ${ads(extra)}.`
    : pg.size ? "Both found the same ads."
    : "Neither found anything.", x?.why, x?.link);
}

function go(add) {
  const q = $("q").value.trim();
  for (const b of $("examples").querySelectorAll("button")) b.setAttribute("aria-pressed", b.textContent === q);
  $("sql-as").textContent = $("plurals").checked ? SQL.plurals : SQL.ours;
  // After the #, so the search is never sent to the server.
  try { history.replaceState(null, "", q ? "#q=" + encodeURIComponent(q) + ($("plurals").checked ? "" : "&plurals=off") : location.pathname); } catch {}
  if (failed) return;
  asked++;
  worker.postMessage({ n: asked, q, plurals: $("plurals").checked, add });
  if (ready && !q) idle();
}

function fail(message) {
  failed = true;
  document.body.dataset.state = "failed";
  $("error").textContent = message;
}

const mb = (b) => (b / 1e6).toFixed(1);
const on = {
  progress(m) {
    $("bar").max = m.total;
    $("bar").value = m.got;
    $("status").textContent = `Downloading Postgres: ${mb(m.got)} of ${mb(m.total)} MB`;
  },
  starting() { $("status").textContent = "Starting Postgres…"; },
  ready(m) {
    ready = true;
    document.body.dataset.state = "ready";
    $("version").textContent = "PostgreSQL " + m.version;
    if (!$("q").value.trim()) idle();
  },
  results: show,
  error(m) { if (m.n === asked && !failed) clear("That search didn’t work.", m.message); },
  failed(m) { fail(m.message); },
};

let worker = { postMessage() {} };
if (typeof WebAssembly === "undefined" || typeof DecompressionStream === "undefined") {
  fail("This browser is too old.");
} else {
  worker = new Worker(new URL("./worker.js", import.meta.url), { type: "module" });
  worker.onmessage = ({ data }) => on[data.type](data);
  worker.onerror = (e) => { if (!ready) fail(e.message || "A file didn’t load."); };
}

let timer;
$("q").oninput = () => { clearTimeout(timer); timer = setTimeout(go, 120); };
$("form").onsubmit = (e) => {
  e.preventDefault();
  clearTimeout(timer);
  go();
  // On a phone, the Search key puts the keyboard away and shows the results.
  if (touch.matches) { $("q").blur(); $("examples").scrollIntoView({ block: "start" }); }
};

// When a phone keyboard opens, move the search box to the top to leave room
// for the results under it.
const touch = matchMedia("(pointer: coarse)");
const view = window.visualViewport;
let full = view?.height;
view?.addEventListener("resize", () => {
  if (touch.matches && document.activeElement === $("q") && view.height < full * 0.8) $("form").scrollIntoView({ block: "start" });
  full = Math.max(document.activeElement === $("q") ? full : 0, view.height);
});
$("plurals").onchange = () => go();
$("retry").onclick = () => location.reload();
$("add").onsubmit = (e) => {
  e.preventDefault();
  const t = $("line").value.trim().replace(/\s+/g, " ");
  if (!t || !ready) return;
  lines.push(t);
  $("line").value = "";
  $("added").textContent = "Added. Search for a word in it.";
  drawAds();
  go(t);
};

// A link without the plurals setting has them on. An "&" in the search is sent
// as %26, so it can't be taken for the setting.
const fromLink = () => {
  const [, q = "", off] = location.hash.match(/^#q=(.+?)(&plurals=off)?$/) ?? [];
  try { return { q: decodeURIComponent(q), plurals: !off }; } catch { return { q: "", plurals: true }; }
};
addEventListener("hashchange", () => {
  const { q, plurals } = fromLink();
  if (!q || (q === $("q").value.trim() && plurals === $("plurals").checked)) return;
  $("q").value = q;
  $("plurals").checked = plurals;
  go();
});

$("sql-pg").textContent = SQL.stock;
const link = fromLink();
$("q").value = link.q || examples[0].q;
$("plurals").checked = link.plurals;
drawAds();
go();
