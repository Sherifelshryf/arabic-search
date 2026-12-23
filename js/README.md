# arabic-search

Arabic search normalization for JavaScript and TypeScript. It folds the spellings people mix up (أ/ا, ى/ي, ة/ه, tashkeel, Arabic digits), so the same word always matches. No dependencies.

```ts
import { normalizeArabic, stripTashkeel, searchTerms } from "arabic-search";

normalizeArabic("مُسْتَشْفَى الأمل");   // "مستشفي الامل"
searchTerms("مطاعم في القاهرة");          // ["مطاعم", "القاهره"]
```

Use it on both your data and the query. It gives the same result as the SQL functions for PostgreSQL in the [main project](https://github.com/Sherifelshryf/arabic-search#readme), which also lists the rules and known limits.
