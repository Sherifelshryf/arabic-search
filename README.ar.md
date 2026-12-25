# arabic-search

[English](README.md)

بحث عربي يعمل مباشرة في PostgreSQL، مع دوال مساعدة بنفس القواعد في JavaScript/TypeScript وPython.

الناس تكتب العربية بطرق مختلفة. واحد يبحث عن `مستشفي الامل` وقاعدة البيانات عندك فيها `مستشفى الأمل`. وآخر يلصق نصًا من ملف PDF فتأتي الحروف بأشكال العرض مثل `ﺍﻟﺴﻼﻡ`. والأسعار مكتوبة `١٢٫٥` في صف و`12.5` في الصف الذي بعده. البحث العادي بـ`LIKE` يعامل كل هذه الصور ككلمات مختلفة. وبحث PostgreSQL العربي المدمج يعالج بعضها، لكنه يفوّت غيرها مثل `ى` و`ي`، فتكون النتيجة «لا توجد نتائج».

`arabic-search` ملف SQL واحد فيه دوال عادية (لا إضافة تحتاج إلى تجميع، ولا شيء مدفوع) يصلح هذا. والقواعد نفسها منشورة أيضًا لـJavaScript/TypeScript وPython، ومولّدة من ملف واحد، فتتفق واجهة تطبيقك مع قاعدة بياناتك دائمًا.

**[جرّبه في متصفحك](https://sherifelshryf.github.io/arabic-search/)**: اكتب بحثًا وقارنه ببحث PostgreSQL العادي، من غير تثبيت أي شيء.

## ما الذي يضيفه فوق بحث PostgreSQL العربي؟

يأتي PostgreSQL بإعداد بحث نصي اسمه `arabic`. قارنّا على PostgreSQL 16 بين `to_tsvector('arabic', …) @@ websearch_to_tsquery('arabic', …)` وبين هذه الحزمة:

| النص المخزّن / ما كتبه المستخدم | Postgres `arabic` | arabic-search |
| --- | --- | --- |
| `الأمل` / `الامل`، `مدرسة` / `مدرسه` | يطابق | يطابق |
| التشكيل والتطويل وأشكال عرض PDF و`١٢٣` / `123` | يطابق | يطابق |
| `مستشفى` / `مستشفي`، `القرآن` / `القران`، `ٱلرحمن` / `الرحمن` | لا يطابق | يطابق |
| `مسؤول` / `مسئول`، `شؤون` / `شئون`، `شيء` / `شئ` | لا يطابق | يطابق |
| الفارسية `ک` و`ی` والأرقام `۱۲۳`، والفاصلة العشرية `١٢٫٥` / `12.5` | لا يطابق | يطابق |
| علامة عدم الوصل (ZWNJ) داخل كلمة | لا يطابق | يطابق |
| كتب `مطاعم في القاهرة` والنص المخزّن بلا `في` | لا يطابق | يطابق |
| عبارة بين علامتي تنصيص `"مدرسة في القاهرة"` | يطابق | يطابق |

أما `LIKE` العادي فلم يطابق أيًّا من هذه الأزواج إلا النص المتطابق تمامًا.

## ما الذي يوحّده؟

| قد ترى | يصبح | لماذا |
| --- | --- | --- |
| `أ إ آ ٱ` | `ا` | صور الهمزة والمدة على الألف |
| `ى` | `ي` | الألف المقصورة |
| `ة` | `ه` | التاء المربوطة |
| `ؤ` / `ئ` | `و` / `ي` | كراسي الهمزة، فتجد `سوال` المكتوبة من الهاتف كلمة `سؤال` |
| `مسئول` `شئ` | `مسوول` `شي` | توحيد صور الهمزة المقبولة: `مسئول` = `مسؤول`، و`شئ` = `شيء` |
| `مُحَمَّدٌ` | `محمد` | حذف الحركات وعلامات المصحف |
| `كتــــاب` | `كتاب` | حذف التطويل |
| `ﺍﻟﺴﻼﻡ` `ﻻ` `ﷲ` | `السلام` `لا` `الله` | أشكال عرض PDF والروابط الحرفية (Unicode NFKC) |
| `٠١٢٣` `۰۱۲۳` | `0123` | الأرقام العربية المشرقية والفارسية |
| `، ؛ ؟ ٪ ٫ « »` | `, ; ? % . " "` | علامات الترقيم العربية |
| `ک ی` | `ك ي` | الكاف والياء الفارسيتان |
| `ڤ پ` | `ف ب` | حرفان لصوتي v وp الأجنبيين، فتجد `فيديو` كلمة `ڤيديو` |
| علامات غير مرئية ومسافات زائدة | تُحذف / مسافة واحدة | علامات العرض الصفري والاتجاه والتابات والأسطر الجديدة |
| `iPhone` | `iphone` | تحويل الحروف اللاتينية إلى صغيرة |

القائمة الكاملة في [`rules/rules.json`](rules/rules.json).

## التثبيت (Postgres)

يحتاج PostgreSQL 13 أو أحدث وقاعدة بيانات بترميز UTF8. شغّل الملف مرة واحدة:

```bash
psql -d yourdb -f sql/arabic_search.sql
```

وعلى Postgres مستضاف (Supabase أو Neon أو RDS وغيرها) الصق الملف في محرر SQL وشغّله. لا تحتاج صلاحيات المشرف العام. ولإزالة كل شيء شغّل `sql/uninstall.sql`.

## الاستخدام

### البحث النصي الكامل

```sql
-- مرة واحدة: أنشئ فهرسًا على العمود
CREATE INDEX places_name_fts ON places USING gin (arabic_tsvector(name));

-- في كل بحث
SELECT id, name
FROM places
WHERE arabic_tsvector(name) @@ arabic_tsquery('مستشفي الامل')
ORDER BY ts_rank(arabic_tsvector(name), arabic_tsquery('مستشفي الامل')) DESC;
```

تفهم `arabic_tsquery` صيغة بحث الويب (`"عبارة مطابقة"` و`or` و`-استبعاد`) وتحذف كلمات الوقف العربية الشائعة، ومنها المصرية والشامية والخليجية والمغربية، خارج العبارات المقتبسة فقط، فلا يتطلب بحث `مطاعم في القاهرة` وجود كلمة `في`. وتستخدم محلّل الجذور العربي المدمج في Postgres. وللنص المختلط عربيًا وإنجليزيًا من غير تحليل جذور، مرّر `'simple'` وسيطًا ثانيًا إلى `arabic_tsvector` و`arabic_tsquery` معًا.

### البحث أثناء الكتابة

```sql
SELECT id, name FROM places
WHERE arabic_tsvector(name) @@ arabic_prefix_tsquery('المدر');   -- يجد المدرسة
```

### إبراز الكلمات المطابقة

دالة `ts_headline` في Postgres لا تعرف قواعد الإملاء هذه، فالبحث عن `مستشفي الامل` يجعل `الأمل` عريضة ويُغفل `مستشفى`. قسّم النص المخزّن إلى كلمات بدلًا من ذلك، واجعل كل كلمة يشارك `arabic_tsvector` الخاص بها كلمةً مع الاستعلام عريضة. هكذا يرى الناس الإملاء كما خُزّن تمامًا:

```sql
WITH terms AS (
  SELECT array_agg(replace(m[1], '''''', '''')) AS t
  FROM regexp_matches(arabic_tsquery('مستشفي الامل')::text,
                      '''((?:[^'']|'''')+)''', 'g') AS m
)
SELECT string_agg(
         CASE WHEN coalesce(tsvector_to_array(arabic_tsvector(w.word)) && terms.t, false)
              THEN '<b>' || w.word || '</b>'
              ELSE w.word END,
         ' ' ORDER BY w.n) AS highlighted
FROM terms,
     regexp_split_to_table('مستشفى الأمل التخصصي', '\s+')
       WITH ORDINALITY AS w(word, n);
-- <b>مستشفى</b> <b>الأمل</b> التخصصي
```

في جدول حقيقي، استبدل النص الحرفي بعمودك والاستعلام الحرفي بما كتبه المستخدم، ومرّره كمعامل (`arabic_tsquery($1)`). وهرّب كل كلمة قبل أن تصل إلى صفحة ويب، حتى لا يضيف النص المخزّن HTML خاصًا به؛ وحدها وسوم `<b>` التي تضيفها يجب أن تصل إلى الصفحة.

### الأخطاء الإملائية (اختياري، يحتاج إضافة `pg_trgm` المجانية)

```sql
CREATE EXTENSION IF NOT EXISTS pg_trgm;

CREATE INDEX places_name_trgm ON places USING gin (arabic_normalize(name) gin_trgm_ops);

SELECT id, name FROM places
WHERE arabic_normalize(name) % arabic_normalize('مستشقى الامال')
ORDER BY similarity(arabic_normalize(name), arabic_normalize('مستشقى الامال')) DESC
LIMIT 5;
```

أبقِ سطر `WHERE ... %`، فهو ما يجعل Postgres يستخدم الفهرس؛ وبـ`ORDER BY similarity(...)` وحده يُفحص كل صف. وعلامة `%` تُبقي الصفوف المتشابهة بنسبة 0.3 على الأقل؛ غيّر ذلك بـ`SET pg_trgm.similarity_threshold`.

### مطابقة بسيطة من غير بحث نصي كامل

```sql
SELECT * FROM products WHERE arabic_normalize(title) LIKE '%' || arabic_normalize($1) || '%';
```

يمكن أن يستخدم هذا فهرس trigram مثل الذي بالأعلى (على `arabic_normalize(title)`) عندما يكون نص البحث 3 حروف أو أكثر.

### السرعة: متى يُوحَّد النص؟

مع الفهرس، يوحّد Postgres كل صف مرة واحدة عند كتابته. والبحث يوحّد ما كتبه المستخدم فقط ثم يبحث عنه. ومن غير فهرس، يوحّد كل بحث كلَّ الصفوف.

على جدول اختبار فيه مليون اسم قصير (PostgreSQL 16) أخذ البحث النصي الكامل نفسه نحو 3 مللي ثانية بالفهرس و13 ثانية من غيره.

الفهارس بالأعلى تكفي أغلب الجداول. وإن كنت ترتّب نتائج كثيرة بـ`ts_rank` فيمكنك أيضًا تخزين النتيجة في عمود حتى لا تُحسب من جديد مع كل نتيجة:

```sql
ALTER TABLE places ADD COLUMN name_search tsvector
  GENERATED ALWAYS AS (arabic_tsvector(name)) STORED;

CREATE INDEX places_name_search ON places USING gin (name_search);

SELECT id, name FROM places
WHERE name_search @@ arabic_tsquery('مستشفي الامل');
```

### الجموع (اختياري)

محلّل جذور Postgres لا يعرف جموع التكسير، فلا تجد `مطاعم` كلمة `مطعم`. إضافة الجموع تصلح ذلك بقائمة أزواج من المفرد والجمع. وهي تغيّر الاستعلام فقط، فتبقى بياناتك وفهارسك كما هي.

```bash
psql -d yourdb -f sql/arabic_search_plurals.sql   # بعد sql/arabic_search.sql
```

ثم استخدم `arabic_plural_tsquery` حيث كنت تستخدم `arabic_tsquery`، وبالفهرس نفسه:

```sql
SELECT id, name FROM places
WHERE arabic_tsvector(name) @@ arabic_plural_tsquery('مطاعم القاهرة');

--  1 | مطعم القاهرة
--  2 | مطاعم القاهرة الكبرى
```

أضف كلماتك في أي وقت:

```sql
INSERT INTO arabic_search_plurals VALUES ('دكان', 'دكاكين');
```

- تعمل على الكلمات الكاملة والعبارات و`-` و`or`. أما البحث أثناء الكتابة (`arabic_prefix_tsquery`) فلا يُوسَّع.
- الكلمة تجد فقط الكلمات الأخرى في أزواجها هي. `شيخ` تجد `شيوخ` و`مشايخ`، لكن `شيوخ` و`مشايخ` لا تجد إحداهما الأخرى إلا إن أضفت هذا الزوج أيضًا.
- الكلمات من الجذر نفسه قد تطابق بعضها، بالإضافة أو من غيرها، لأن محلّل Postgres يعطيها الجذر نفسه. فمثلًا `مكتب` تجد `مكتبة` أصلًا، و`صيدلي` تجد `صيدلية`.
- عندما يشترك زوجان في جذر، تجد كلمة بهذا الجذر الزوجين معًا. فمثلًا `مكتب` و`مكتبة` يشتركان في جذر في Postgres أصلًا، فتجد `مكتبة` أيضًا `مكاتب`. و`SELECT * FROM arabic_search_plurals` يعرض جذور كل زوج.
- دالة `arabic_plural_tsquery` من نوع `STABLE` لا `IMMUTABLE` لأنها تقرأ القائمة. هذا مناسب في شرط `WHERE`، لكن لا تستخدمها داخل فهرس.
- بعد تحديث `sql/arabic_search.sql` شغّل `sql/arabic_search_plurals.sql` من جديد. سيحتفظ بالكلمات التي أضفتها.

## الدوال

| الدالة | تُرجع |
| --- | --- |
| `arabic_normalize(text)` | النص الموحّد؛ أساس كل شيء آخر |
| `arabic_strip_tashkeel(text)` | النص بعد حذف الحركات والتطويل فقط؛ الحروف كما هي |
| `arabic_search_terms(text)` | كلمات الاستعلام الموحّدة من غير كلمات الوقف |
| `arabic_tsvector(text, config = 'arabic')` | ما تُنشئ عليه الفهرس |
| `arabic_tsquery(text, config = 'arabic')` | استعلام مما كتبه المستخدم؛ و`NULL` إن لم يكتب إلا كلمات وقف غير مقتبسة |
| `arabic_prefix_tsquery(text, config = 'arabic')` | استعلام بادئة للبحث أثناء الكتابة؛ و`NULL` إن لم يتبقَّ شيء |

كل الدوال `IMMUTABLE` و`STRICT` و`PARALLEL SAFE`، فتصلح للاستخدام في الفهارس.

## JavaScript / TypeScript

القواعد نفسها، بلا اعتماديات، وتعمل في المتصفح وNode وDeno وBun وبيئات edge.

```bash
npm install arabic-search
```

```ts
import { normalizeArabic, stripTashkeel, searchTerms } from "arabic-search";

normalizeArabic("مُسْتَشْفَى الأمل");   // "مستشفي الامل"

searchTerms("مطاعم في القاهرة");          // ["مطاعم", "القاهره"]
```

استخدمها على بياناتك وعلى الاستعلام معًا قبل تمريرهما إلى Fuse.js أو MiniSearch أو أي مرشّح في جهة العميل.

## Python

```bash
pip install arabic-search
```

```python
from arabic_search import normalize_arabic, search_terms

normalize_arabic("مُسْتَشْفَى الأمل")   # "مستشفي الامل"
```

## حدود معروفة

- تصبح `على` واسم `علي` الكلمة نفسها. ولهذا ليست `على` في قائمة كلمات الوقف.
- محلّل `arabic` في Postgres لا يحلّل جموع التكسير، فلا تجد `مطاعم` كلمة `مطعم`. و[إضافة الجموع](#الجموع-اختياري) تغطي الكلمات في قائمتها.
- تُحوَّل الحروف اللاتينية (ASCII) فقط إلى صغيرة، فتعطي كل لغة النتيجة نفسها تمامًا.
- بعد التحديث إلى إصدار جديد أعد بناء الفهارس التي تستخدم هذه الدوال (`REINDEX`)، لأن النص الموحّد قد يتغير بين الإصدارات. وإن كنت تخزّن النتيجة في عمود فحدّثه أيضًا: `UPDATE places SET name = name;`.

## تغيير القواعد

حرّر `rules/rules.json` ثم شغّل:

```bash
python3 scripts/generate.py
```

هذا يعيد كتابة `sql/arabic_search.sql` وجداول القواعد لـJavaScript وPython، فلا تنحرف عن بعضها أبدًا.

قائمة الجموع هي `rules/synonyms.csv`: زوج `singular,plural` واحد في كل سطر، بلا سطر عناوين. والأمر نفسه يحوّلها إلى `sql/arabic_search_plurals.sql`.

## الاختبارات

كل لغة تشغّل الحالات نفسها من [`tests/cases.json`](tests/cases.json)، ويفحص `tests/search_test.sql` عمليات بحث حقيقية من أولها لآخرها داخل Postgres، بما فيها استخدام الفهرس.

```bash
bash scripts/test.sh "-h localhost -U postgres"   # يحتاج psql وnode 18+ وpython 3.9+
```

## المساهمة

القواعد الجديدة وحالات الاختبار من نص عربي حقيقي وتقارير الأخطاء كلها مرحّب بها. انظر [CONTRIBUTING.md](CONTRIBUTING.md) للبدء.

## الرخصة

MIT
