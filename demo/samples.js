// The ads people search on the page. All made up. Each example search below is checked by
// test.mjs, so after a change run: bash demo/build.sh && node demo/test.mjs
export const rows = [
  "مطعم سمك على البحر، ميامي إسكندرية",
  "مطعم مشويات للبيع بالمعدات، فيصل",
  "توريد خضار لكل المطاعم والكافيهات",
  "مستشفى أطفال خاص، طوارئ ٢٤ ساعة",
  "مستشفي خاص، مطلوب ممرضات",
  "مسؤول مبيعات بخبرة سنتين",
  "مطلوب مسئول مخزن، مدينة نصر",
  "شقة ١٢٠ متر بالهرم، سوبر لوكس",
  "شقة ۱۲۰ متر بحري، فيو مفتوح",
  "آلات موسيقية مستعملة، عود وكمان",
  "صفيحة زيت زيتون سيوة، ١٢٫٥ كيلو",
  "تغيير أنبوبة بوتاجاز 12.5 كيلو",
  "مدرسة لغات بالتجمع تطلب سواقين",
  "دروس لكل المدارس، ابتدائي وإعدادي",
  "مُعَلِّم سيراميك، شغل نضيف",
  "ﺧﺪﻣﺔ ﺗﻮﺻﻴﻞ ﺳﺮﻳﻌﺔ",
  "خدمة توصيل داخل القاهرة والجيزة",
  "كتاب الوزارة للصف الثالث الثانوي",
  "تصليح أي شئ كهربا في البيت",
  "غسالة ١٠ كيلو، استعمال خفيف",
  "عربية ملاكي موديل ٢٠١٥، رخصة سنتين",
  "مكتب خشب زان بحالة ممتازة",
];

// expect: "more" = arabic-search finds lines Postgres misses, "same" = both
// find the same lines, "none" = both miss a line you'd want.
// plurals: the result needs the plurals add-on.
export const examples = [
  { q: "مطاعم", expect: "more", plurals: true, why: "مطاعم is the plural of مطعم, and Postgres doesn’t connect the two." },
  { q: "مستشفي", expect: "more", why: "Many people type ي where the word ends in ى. Postgres sees two different words." },
  { q: "مسئول", expect: "more", why: "مسئول and مسؤول are two spellings of the same word." },
  { q: "شقة 120 متر", expect: "more", why: "One ad uses Persian digits. They only look the same." },
  { q: "مدرسه لغات", expect: "same", why: "The search has ه instead of ة. Postgres already handles this one." },
  { q: "كتب", expect: "none", why: "There’s an ad for a كتاب, but this plural isn’t in the word list yet.", link: ["Add it", "https://github.com/Sherifelshryf/arabic-search/blob/main/rules/synonyms.csv"] },
];
