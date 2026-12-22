// The database side of the demo. Used by worker.js in the browser and by
// test.mjs in Node, so what is tested is what people see.
export const SQL = {
  stock: `SELECT id, body FROM lines
WHERE to_tsvector('arabic', body) @@ websearch_to_tsquery('arabic', $1)
ORDER BY ts_rank(to_tsvector('arabic', body), websearch_to_tsquery('arabic', $1)) DESC, id`,
  ours: `SELECT id, body FROM lines
WHERE arabic_tsvector(body) @@ arabic_tsquery($1)
ORDER BY ts_rank(arabic_tsvector(body), arabic_tsquery($1)) DESC, id`,
};
SQL.plurals = SQL.ours.replaceAll("arabic_tsquery", "arabic_plural_tsquery");

// Marks the words that made a line match, using the same functions as the search.
const marks = (vector, query) => `
  WITH terms AS (
    SELECT array_agg(replace(m[1], '''''', '''')) AS t
    FROM regexp_matches(${query}::text, '''((?:[^'']|'''')+)''', 'g') AS m)
  SELECT l.id, w.word, coalesce(tsvector_to_array(${vector}) && terms.t, false) AS hit
  FROM lines l, terms, string_to_table(l.body, ' ') WITH ORDINALITY AS w(word, n)
  WHERE l.id = ANY ($2::int[])
  ORDER BY l.id, w.n`;
const MARKS = {
  stock: marks("to_tsvector('arabic', w.word)", "websearch_to_tsquery('arabic', $1)"),
  ours: marks("arabic_tsvector(w.word)", "arabic_tsquery($1)"),
  plurals: marks("arabic_tsvector(w.word)", "arabic_plural_tsquery($1)"),
};

export async function setup(db, sqlFiles, rows) {
  for (const sql of sqlFiles) await db.exec(sql);
  await db.exec("CREATE TABLE lines (id int GENERATED ALWAYS AS IDENTITY PRIMARY KEY, body text NOT NULL)");
  await db.query("INSERT INTO lines (body) SELECT unnest($1::text[])", [rows]);
  return (await db.query("SHOW server_version")).rows[0].server_version;
}

export async function addLine(db, body) {
  await db.query("INSERT INTO lines (body) VALUES ($1)", [body]);
}

async function run(db, kind, q) {
  const { rows } = await db.query(SQL[kind], [q]);
  if (!rows.length) return [];
  const words = (await db.query(MARKS[kind], [q, rows.map((r) => r.id)])).rows;
  return rows.map((r) => ({ id: r.id, words: words.filter((w) => w.id === r.id).map((w) => [w.word, w.hit]) }));
}

export async function search(db, q, plurals) {
  return { stock: await run(db, "stock", q), ours: await run(db, plurals ? "plurals" : "ours", q) };
}
