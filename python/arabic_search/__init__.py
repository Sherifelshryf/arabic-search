"""arabic-search: the same Arabic search normalization as the SQL functions,
for Python. No dependencies.

Use normalize_arabic() on both stored text and the user's query.
"""
import re
import unicodedata

from ._rules import CONTEXT, DELETE_CHARS, MAP_FROM, MAP_TO, RULES_VERSION, STOPWORD_EDGE_PUNCTUATION, STOPWORDS, STRIP_CHARS

__all__ = ["normalize_arabic", "strip_tashkeel", "search_terms", "STOPWORDS", "RULES_VERSION"]

_MAP = {ord(a): b for a, b in zip(MAP_FROM, MAP_TO)}
_DELETE = {ord(c): None for c in DELETE_CHARS}
_CONTEXT = [(re.compile(p), r) for p, r in CONTEXT]
_STRIP = {ord(c): None for c in STRIP_CHARS}
_ASCII_LOWER = {c: c + 32 for c in range(ord("A"), ord("Z") + 1)}


def normalize_arabic(text: str) -> str:
    """Fold Arabic spelling variants so that equivalent words compare equal."""
    s = unicodedata.normalize("NFKC", text).translate(_DELETE)
    for pattern, replacement in _CONTEXT:
        s = pattern.sub(replacement, s)
    s = s.translate(_MAP)
    while "  " in s:
        s = s.replace("  ", " ")
    return s.strip(" ").translate(_ASCII_LOWER)


def strip_tashkeel(text: str) -> str:
    """Remove harakat, Quranic marks and tatweel only."""
    return text.translate(_STRIP)


def search_terms(query: str) -> list[str]:
    """Normalized query words with common Arabic and Egyptian stopwords removed."""
    return [
        w for w in normalize_arabic(query).split(" ")
        if w and w.strip(STOPWORD_EDGE_PUNCTUATION) not in STOPWORDS
    ]
