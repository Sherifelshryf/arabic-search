# arabic-search

Arabic search normalization for Python. It folds the spellings people mix up (أ/ا, ى/ي, ة/ه, tashkeel, Arabic digits), so the same word always matches. No dependencies.

```python
from arabic_search import normalize_arabic, search_terms

normalize_arabic("مُسْتَشْفَى الأمل")   # "مستشفي الامل"
search_terms("مطاعم في القاهرة")          # ["مطاعم", "القاهره"]
```

Use it on both your data and the query. It gives the same result as the SQL functions for PostgreSQL in the [main project](https://github.com/Sherifelshryf/arabic-search#readme), which also lists the rules and known limits.
