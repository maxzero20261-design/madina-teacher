# قاعدة مدينة العلم — إزاي تتبني من الصفر

الملفات في الريبو ده كافية تبني القاعدة كاملة على مشروع Supabase فاضي، بالترتيب ده:

| # | الملف | بيعمل إيه |
|---|-------|-----------|
| 1 | `madina_full_db_bundle.sql` | **الحزمة الكاملة** — بتعمل كل حاجة تحت في ملف واحد |
| 2 | `schema.sql` | المخطط الأساسي: ٣١ جدول + دوال الريبو (v2 → v36) |
| 3 | `migration_reviews_asks.sql` | جدولا `reviews` و`asks` + دوال المراجعة المتباعدة و«مش فاهم» |
| 4 | `migration_v35_state_sync_lww.sql` | مزامنة حالة الطالب (LWW) — **لسه ما اتنفذتش على الحي** |
| 5 | `migration_v36_internal_fn_grants.sql` | تثبيت سحب صلاحيات الدوال الداخلية |
| 6 | `migration_v38_week_contest.sql` | مسابقة الفصول الأسبوعية: `week_awards` + دوال القراءة والتوزيع |

خطوات اللي برّه الريبو (v33 أكواد المنح، v34/v34b الإشعارات، `08` إشعارات الطالب والمعلم، `12` اقتصاد السيرفر، `13` تعديل كود المنحة، `14` سقوف المكافآت) مالهاش ملفات منفصلة في الريبو — كلها متجمّعة جوه `madina_full_db_bundle.sql` بالترتيب ده. لو شغّلت الحزمة مش محتاج تشغّلهم تاني.

كمان `migration_reviews_asks.sql` (الجدولين اللي كانوا ناقصين) دخل الحزمة كخطوة 0.5 قبل `08` و`12`، لأن دول بيضيفوا أعمدة وtriggers عليهم.

## البناء من الصفر

1. شغّل `madina_full_db_bundle.sql` (الملف الأول) على مشروع فاضي.
   بيّني: ٣٧ جدول، ١٨٤ دالة، ١٤ trigger، ٨٣ فهرس، ٩ سياسات — من غير أي خطأ
   (متحقق على PostgreSQL 16 بقاعدة فاضية تمامًا).
2. شغّل `migration_v35_state_sync_lww.sql` بعدها (دالة جديدة، مش بتلمس القديمة).
3. شغّل `migration_v36_internal_fn_grants.sql` في الآخر.

## خطوات يدوية / اعتماديات برّه الريبو

- **`public.asks` و`public.reviews`** — بقوا جوه الحزمة (خطوة 0.5) عن طريق
  `migration_reviews_asks.sql`. الملف ده اتبعت من محمد ٢٣ ديسمبر واتظبط في حاجتين:
  ١) `student_id_by_token` كان بيقرا `students.token` والعمود ده مش موجود
  (الجدول فيه `token_hash`) فبقى يستخدم `public.token_hash()`.
  ٢) `teacher_student_reviews` و`student_id_by_token` اتسحب منهم EXECUTE من
  public/anon (security definer، وPostgres بيدي EXECUTE لـPUBLIC افتراضيًا).
  على القاعدة الحية الجدولين موجودين أصلًا، فالحزمة بتتخطاهم بـ`if not exists`؛
  الدوال الخمسة مش موجودة هناك (اتأكدنا) فهتتعمل لأول مرة.
- **مفاتيح Supabase**: `assets/config.js` فيه `projectUrl` و`anonKey` (publishable).
  مفيش أي مفتاح سري في الريبو.
- **PostgREST**: الميجريشنز بتنادي `notify pgrst, 'reload schema'` في آخرها.

## ملاحظات على ملفات المصدر

- `migration_v34` و`migration_v34b` الأصليين كانوا بيفتحوا جسم الدالة بـ`$$`
  ويقفلوه بـ`$function$` (وسم مش متطابق) فما كانوش بيتنفذوا. التصحيح مطبّق
  في `madina_full_db_bundle.sql` ومكتوب في تعليق جوه الملف.
- `migration_v31_space_storage.sql` فيه خطأ صياغة (`order by` برّه أقواس
  `jsonb_agg`) — مصحّح في `schema.sql` بتعليق.
- `v32` كان فيه ٣ دوال معرّفة مرتين — `schema.sql` فيه تعريف واحد لكل واحدة.

## العميل

`madina-city/assets/app1.js` فيه patch المزامنة الجديدة (`student_state_push`)
مع fallback تلقائي للدالة القديمة. الباتش لسه مش مرفوع على ريبو اللعبة.
