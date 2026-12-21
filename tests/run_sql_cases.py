#!/usr/bin/env python3
"""Runs tests/cases.json against the SQL functions through psql.
Usage: python3 -I tests/run_sql_cases.py "psql connection args..."
Example: python3 -I tests/run_sql_cases.py "-h localhost -U postgres -d test"
"""
import json, pathlib, shlex, subprocess, sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
cases = json.loads((ROOT / "tests" / "cases.json").read_text(encoding="utf-8"))
conn = shlex.split(sys.argv[1]) if len(sys.argv) > 1 else []


def q(lit):
    return "'" + lit.replace("'", "''") + "'"


def run(sql):
    out = subprocess.run(["psql", *conn, "-X", "-At", "-v", "ON_ERROR_STOP=1", "-c", sql],
                         capture_output=True, text=True, encoding="utf-8")
    if out.returncode:
        sys.exit(out.stderr)
    return out.stdout


fails = total = 0
for inp, want, why in cases["normalize"]:
    total += 1
    got = run(f"SELECT json_build_object('v', arabic_normalize({q(inp)}))")
    got = json.loads(got)["v"]
    if got != want:
        fails += 1; print(f"FAIL normalize [{why}]: {inp!r} -> {got!r}, want {want!r}")
for inp, want in cases["strip_tashkeel"]:
    total += 1
    got = json.loads(run(f"SELECT json_build_object('v', arabic_strip_tashkeel({q(inp)}))"))["v"]
    if got != want:
        fails += 1; print(f"FAIL strip_tashkeel: {inp!r} -> {got!r}, want {want!r}")
for inp, want in cases["search_terms"]:
    total += 1
    got = json.loads(run(f"SELECT json_build_object('v', arabic_search_terms({q(inp)}))"))["v"]
    if got != want:
        fails += 1; print(f"FAIL search_terms: {inp!r} -> {got!r}, want {want!r}")
print(f"SQL cases: {total - fails}/{total} passed")
sys.exit(1 if fails else 0)
