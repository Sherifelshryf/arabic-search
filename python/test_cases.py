"""Runs tests/cases.json against the Python helper.  python3 -I python/test_cases.py"""
import json, pathlib, sys

HERE = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from arabic_search import normalize_arabic, search_terms, strip_tashkeel  # noqa: E402

cases = json.loads((HERE.parent / "tests" / "cases.json").read_text(encoding="utf-8"))
fails = total = 0
for inp, want, why in cases["normalize"]:
    total += 1
    if normalize_arabic(inp) != want:
        fails += 1; print("FAIL normalize", why, repr(normalize_arabic(inp)), repr(want))
for inp, want in cases["strip_tashkeel"]:
    total += 1
    if strip_tashkeel(inp) != want:
        fails += 1; print("FAIL strip_tashkeel", repr(inp))
for inp, want in cases["search_terms"]:
    total += 1
    if search_terms(inp) != want:
        fails += 1; print("FAIL search_terms", repr(inp), search_terms(inp))
print(f"Python cases: {total - fails}/{total} passed")
sys.exit(1 if fails else 0)
