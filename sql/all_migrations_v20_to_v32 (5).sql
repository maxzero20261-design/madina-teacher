-- =====================================================================
-- madina-all-migrations-v20-v32.sql
-- مدينة العلم — كل ترقيات قاعدة البيانات من v20 لحد v32 في ملف واحد
-- المصدر: ريبو maxzero20261-design/madina-teacher
-- اتجمّع في: ٢٠٢٦-١٢-٢٣
-- =====================================================================
--
-- ده تجميع بس. مفيش سطر SQL اتعدّل، ومفيش كومنت اتشال، ومفيش ترتيب اتغيّر.
-- كل ملف جوه قسم لوحده ومحتواه منقول حرف بحرف — نفس البايتات بالظبط.
--
-- عدد الملفات: 13
-- إجمالي أسطر الـSQL الأصلية: 2497 سطر
-- إجمالي بايتات الـSQL الأصلية: 104168 بايت
--
-- ملحوظتين لازم تعرفهم قبل ما تشغّل:
--   ١) الملف ده مش بديل عن schema.sql. schema.sql هو المخطط الكامل المصدَّر من
--      القاعدة الحية (تصدير ٢٠٢٦-١٢-٢٢)، والملف ده ترقيات بتتنفذ فوقه بالترتيب.
--      نسخة schema.sql المرفوعة مفيهاش جداول v32 (missions, mission_runs,
--      daily_assignments, xp_events, player_profiles) — الملف ده هو اللي بيضيفها.
--   ٢) ملف migration_v27_space_report (2).sql مش داخل هنا: هو نسخة مكررة
--      بايت ببايت من migration_v27_space_report.sql (نفس الـsha256)، وتشغيله
--      كان هيكرر نفس الـSQL بلا فايدة.
--
-- =====================================================================
-- الفهرس
-- =====================================================================
--
-- | #  | الملف | أسطر | إيه اللي بيعمله | Idempotent |
-- |----|-------|------|-----------------|------------|
-- | 01 | migration_v20_device_lock.sql | 261 | قفل الجهاز: كود الطالب يتقفل على جهاز واحد بشكل دائم. نقل الكود لجهاز جديد بتأكيد رقم ولي الأمر المسجّل (٣ محاولات في اليوم)، والمعلم يقدر يفك القفل بإيده. كمان توحيد شكل أرقام الموبايل (norm_phone). | أيوه |
-- | 02 | migration_v21_codes_phone.sql | 60 | teacher_class_codes بقت ترجّع رقم ولي الأمر وهل الكود مربوط بجهاز، عشان لوحة المعلم تعرض الحالة وتعبّي خانة الرقم. | أيوه |
-- | 03 | migration_v22_student_phone.sql | 92 | الطالب بيكتب رقم موبايله بنفسه أول دخول (student_set_phone)، والرقم يظهر في لوحة المعلم وقايمة طلاب الأدمن. | أيوه |
-- | 04 | migration_v23_subscription_requests.sql | 213 | طلبات الباقات: رقم تواصل إجباري، وطلب معلّق واحد بس لكل معلم (الطلب الأعلى بيرقّي المعلّق بدل ما يعمل طلب جديد)، والأدمن يقدر يحذف طلب أو باقة مش مستخدمة. | أيوه |
-- | 05 | migration_v24_move_student.sql | 151 | جدول إعدادات عامة (app_settings) فيها حدود يغيّرها الأدمن من غير كود، ودالة admin_move_student لنقل طالب لفصل معلم تاني مع الحفاظ على كل تقدمه (محاولات + إتقان + حالة) وتسجيل النقل. | أيوه |
-- | 06 | migration_v25_limits.sql | 179 | الحدود بتتطبق جوه القاعدة نفسها: أقصى عدد فصول للمعلم، أقصى عدد طلاب للفصل، و٣٠ كود لكل فصل افتراضيًا بدل ٢٥. | أيوه |
-- | 07 | migration_v26_grants_fix.sql | 122 | إصلاح لوحة الأدمن بعد v22–v25: إعادة بناء admin_students_list (كانت بتفشل بخطأ 42702)، وإعادة منح التنفيذ لكل الدوال اللي اتعملت من جديد، وتحديث كاش PostgREST. | أيوه |
-- | 08 | migration_v27_space_report.sql | 113 | admin_space_report: تقدير المساحة اللي واخدها كل معلم من صفوف Postgres (تقديري — مش شامل الفهارس ولا WAL ولا جداول المنهج المشتركة). | أيوه |
-- | 09 | migration_v28_admin_delete.sql | 86 | الأدمن يقدر يحذف طالب أو فصل (admin_delete_student / admin_delete_class)؛ قبل كده الحذف المرن كان بيعرف الوثائق والأسئلة والوحوش والمدارس والمعلمين بس. | أيوه |
-- | 10 | migration_v29_active_students.sql | 160 | سعة الفصل بقت تحسب الطلاب النشطين بس (اللي ليهم اسم أو دخلوا مرة على الأقل)، فصفوف الأكواد الفاضية اللي teacher_generate_codes بتعملها مش بتاخد مكان. | أيوه |
-- | 11 | migration_v30_book_covers.sql | 139 | أغلفة الكتب: عمود cover_url على الكتاب + bucket تخزين عام اسمه covers + سياساته، والغلاف بيوصل للعبة (curriculum_public) وللوحة. | أيوه |
-- | 12 | migration_v31_space_storage.sql | 80 | عدّاد المساحة بقى يحسب التخزين كمان (bucket covers) مع حدود الخطة المجانية، والإجمالي = قاعدة بيانات + تخزين. | أيوه |
-- | 13 | migration_v32_solo_phase1.sql | 841 | المرحلة الأولى من نظام المستويات الفردي: البوابة، مهمة اليوم، مهمة التعويض، والزنزانة الفورية. XP على السيرفر بس (مش من student_state)، والذهب مقفول على صفر في المرحلة دي عن قصد. | أيوه |
--
-- كل الملفات idempotent: كلها ملفوفة في begin;/commit;، وبتستخدم
-- create or replace / if not exists / drop ... if exists / on conflict.
-- يعني تشغيلها مرتين مش بيكسر حاجة. الحاجة الوحيدة اللي بتغيّر بيانات:
-- v23 بتحذف طلبات الباقة المكرّرة (آمنة عند إعادة التشغيل — مش هتلاقي حاجة تحذفها).
--
-- =====================================================================
-- إزاي تشغّل
-- =====================================================================
--
-- ١) Supabase → SQL Editor → New query.
-- ٢) الصق الملف كله مرة واحدة واضغط Run. الترتيب مهم — متغيّرش ترتيب الأقسام:
--    كل ملف بيعتمد على اللي قبله (v21 بيستخدم norm_phone من v20، وv25 بيستخدم
--    app_settings من v24، وهكذا).
-- ٣) كل قسم ملفوف في transaction لوحده (begin;/commit; جوه الملف الأصلي)، فلو
--    قسم وقع، اللي قبله بيفضل متسجل ومش محتاج تعيده.
-- ٤) في آخر كل قسم فيه استعلامات تحقق (select) — اقرأ نتيجتها قبل ما تعدّي.
-- ٥) لو ظهر خطأ، اسم الملف اللي وقع مكتوب في أول القسم.
-- ٦) بعد التنفيذ: v26 بيعمل reload لكاش PostgREST. لو اللوحة لسه مش شايفة دالة
--    جديدة، اعمل reload يدوي من Settings → API.
--
-- ملاحظة: لو بتعيد بناء القاعدة من الصفر، الترتيب هو:
--   schema.sql ← migration_v2.sql ← … ← migration_v19b ← الملف ده (v20→v32).
--

-- =====================================================================
-- [01/13]  migration_v20_device_lock.sql
-- إيه اللي بيعمله: قفل الجهاز: كود الطالب يتقفل على جهاز واحد بشكل دائم. نقل الكود لجهاز جديد بتأكيد رقم ولي الأمر المسجّل (٣ محاولات في اليوم)، والمعلم يقدر يفك القفل بإيده. كمان توحيد شكل أرقام الموبايل (norm_phone).
-- Idempotent: أيوه
-- =====================================================================


-- =====================================================================
-- [02/13]  migration_v21_codes_phone.sql
-- إيه اللي بيعمله: teacher_class_codes بقت ترجّع رقم ولي الأمر وهل الكود مربوط بجهاز، عشان لوحة المعلم تعرض الحالة وتعبّي خانة الرقم.
-- Idempotent: أيوه
-- =====================================================================


-- =====================================================================
-- [03/13]  migration_v22_student_phone.sql
-- إيه اللي بيعمله: الطالب بيكتب رقم موبايله بنفسه أول دخول (student_set_phone)، والرقم يظهر في لوحة المعلم وقايمة طلاب الأدمن.
-- Idempotent: أيوه
-- =====================================================================


-- =====================================================================
-- [04/13]  migration_v23_subscription_requests.sql
-- إيه اللي بيعمله: طلبات الباقات: رقم تواصل إجباري، وطلب معلّق واحد بس لكل معلم (الطلب الأعلى بيرقّي المعلّق بدل ما يعمل طلب جديد)، والأدمن يقدر يحذف طلب أو باقة مش مستخدمة.
-- Idempotent: أيوه
-- =====================================================================


-- =====================================================================
-- [05/13]  migration_v24_move_student.sql
-- إيه اللي بيعمله: جدول إعدادات عامة (app_settings) فيها حدود يغيّرها الأدمن من غير كود، ودالة admin_move_student لنقل طالب لفصل معلم تاني مع الحفاظ على كل تقدمه (محاولات + إتقان + حالة) وتسجيل النقل.
-- Idempotent: أيوه
-- =====================================================================


-- =====================================================================
-- [06/13]  migration_v25_limits.sql
-- إيه اللي بيعمله: الحدود بتتطبق جوه القاعدة نفسها: أقصى عدد فصول للمعلم، أقصى عدد طلاب للفصل، و٣٠ كود لكل فصل افتراضيًا بدل ٢٥.
-- Idempotent: أيوه
-- =====================================================================


-- =====================================================================
-- [07/13]  migration_v26_grants_fix.sql
-- إيه اللي بيعمله: إصلاح لوحة الأدمن بعد v22–v25: إعادة بناء admin_students_list (كانت بتفشل بخطأ 42702)، وإعادة منح التنفيذ لكل الدوال اللي اتعملت من جديد، وتحديث كاش PostgREST.
-- Idempotent: أيوه
-- =====================================================================


-- =====================================================================
-- [08/13]  migration_v27_space_report.sql
-- إيه اللي بيعمله: admin_space_report: تقدير المساحة اللي واخدها كل معلم من صفوف Postgres (تقديري — مش شامل الفهارس ولا WAL ولا جداول المنهج المشتركة).
-- Idempotent: أيوه
-- =====================================================================


-- =====================================================================
-- [09/13]  migration_v28_admin_delete.sql
-- إيه اللي بيعمله: الأدمن يقدر يحذف طالب أو فصل (admin_delete_student / admin_delete_class)؛ قبل كده الحذف المرن كان بيعرف الوثائق والأسئلة والوحوش والمدارس والمعلمين بس.
-- Idempotent: أيوه
-- =====================================================================


-- =====================================================================
-- [10/13]  migration_v29_active_students.sql
-- إيه اللي بيعمله: سعة الفصل بقت تحسب الطلاب النشطين بس (اللي ليهم اسم أو دخلوا مرة على الأقل)، فصفوف الأكواد الفاضية اللي teacher_generate_codes بتعملها مش بتاخد مكان.
-- Idempotent: أيوه
-- =====================================================================


-- =====================================================================
-- [11/13]  migration_v30_book_covers.sql
-- إيه اللي بيعمله: أغلفة الكتب: عمود cover_url على الكتاب + bucket تخزين عام اسمه covers + سياساته، والغلاف بيوصل للعبة (curriculum_public) وللوحة.
-- Idempotent: أيوه
-- =====================================================================


-- =====================================================================
-- [12/13]  migration_v31_space_storage.sql
-- إيه اللي بيعمله: عدّاد المساحة بقى يحسب التخزين كمان (bucket covers) مع حدود الخطة المجانية، والإجمالي = قاعدة بيانات + تخزين.
-- Idempotent: أيوه
-- =====================================================================


-- =====================================================================
-- [13/13]  migration_v32_solo_phase1.sql
-- إيه اللي بيعمله: المرحلة الأولى من نظام المستويات الفردي: البوابة، مهمة اليوم، مهمة التعويض، والزنزانة الفورية. XP على السيرفر بس (مش من student_state)، والذهب مقفول على صفر في المرحلة دي عن قصد.
-- Idempotent: أيوه
-- =====================================================================
-- migration_v20_device_lock.sql
-- One student code = one device, permanently.
--   1) student_login refuses a second device instead of allowing it.
--   2) student_transfer_device lets the student move the code to a new phone
--      by confirming the guardian phone number already saved on the student.
--      Limit: 3 attempts per student code per day.
--   3) teacher_release_device lets the teacher free the code by hand.
--   4) teacher_set_guardian_phone saves / corrects the guardian phone.
-- Uses the existing public.students.phone column as the guardian phone.
-- Requires migration_v19b_teacher_guard_fix.sql (teacher_guard) and is_admin().
begin;

-- ------------------------------------------------------- phone normalisation
create or replace function public.norm_phone(p_phone text)
 returns text
 language sql
 immutable
as $function$
  select case
    when d = '' then ''
    when left(d, 4) = '0020' then right(d, length(d) - 4)
    when left(d, 2) = '20' and length(d) >= 11 then right(d, length(d) - 2)
    when left(d, 1) = '0' then right(d, length(d) - 1)
    else d
  end
  from (
    select regexp_replace(coalesce(p_phone, ''), '[^0-9]', '', 'g') as d
  ) s;
$function$;

-- ------------------------------------------------------- transfer attempts log
create table if not exists public.device_transfer_attempts (
  id bigserial primary key,
  student_id uuid not null references public.students(id) on delete cascade,
  ok boolean not null default false,
  created_at timestamp with time zone not null default now()
);
create index if not exists device_transfer_attempts_student_idx
  on public.device_transfer_attempts (student_id, created_at desc);
alter table public.device_transfer_attempts enable row level security;
revoke all on public.device_transfer_attempts from anon, authenticated;

-- ---------------------------------------------------------------- 1) login
create or replace function public.student_login(p_code text, p_device_id text default null)
 returns jsonb
 language plpgsql
 security definer
 set search_path to 'public', 'extensions', 'pg_temp'
as $function$
declare
  v_code text := public.norm_student_code(p_code);
  v_dev text := btrim(coalesce(p_device_id, ''));
  v_key text := 'code:' || public.norm_student_code(p_code);
  v_hash text;
  v_guard text;
  st public.students;
  c public.classes;
  v_token text;
begin
  if char_length(v_code) < 6 then
    return jsonb_build_object('ok', false, 'error', 'invalid_code');
  end if;
  if char_length(v_dev) < 8 then
    return jsonb_build_object('ok', false, 'error', 'device_required');
  end if;

  v_guard := public.rate_guard(v_key);
  if v_guard is not null then
    return jsonb_build_object('ok', false, 'error', v_guard);
  end if;

  select * into st from public.students
   where code_hash = public.token_hash(v_code) and deleted_at is null
   limit 1;
  if st.id is null then
    perform public.rate_record(v_key, false);
    return jsonb_build_object('ok', false, 'error', 'invalid_code');
  end if;
  perform public.rate_record(v_key, true);

  v_hash := public.token_hash(v_dev);

  if st.device_hash is null then
    update public.students
       set device_hash = v_hash, device_bound_at = now(), last_seen = now()
     where id = st.id
     returning * into st;
  elsif st.device_hash <> v_hash then
    insert into public.device_conflicts (student_id) values (st.id);
    update public.students set last_seen = now() where id = st.id;
    return jsonb_build_object(
      'ok', false,
      'error', 'device_taken',
      'can_transfer', (public.norm_phone(st.phone) <> '')
    );
  else
    update public.students set last_seen = now() where id = st.id;
  end if;

  select * into c from public.classes where id = st.class_id;
  v_token := encode(gen_random_bytes(24), 'hex');
  update public.students set token_hash = public.token_hash(v_token) where id = st.id;

  return jsonb_build_object('ok', true, 'token', v_token, 'student', public.student_public(st, c));
end $function$;

grant execute on function public.student_login(text, text) to anon, authenticated;

-- --------------------------------------------------- 2) student moves device
create or replace function public.student_transfer_device(
  p_code text,
  p_phone text,
  p_device_id text default null
)
 returns jsonb
 language plpgsql
 security definer
 set search_path to 'public', 'extensions', 'pg_temp'
as $function$
declare
  v_code text := public.norm_student_code(p_code);
  v_dev text := btrim(coalesce(p_device_id, ''));
  v_tries int;
  st public.students;
  c public.classes;
  v_token text;
begin
  if char_length(v_code) < 6 then
    return jsonb_build_object('ok', false, 'error', 'invalid_code');
  end if;
  if char_length(v_dev) < 8 then
    return jsonb_build_object('ok', false, 'error', 'device_required');
  end if;

  select * into st from public.students
   where code_hash = public.token_hash(v_code) and deleted_at is null
   limit 1;
  if st.id is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_code');
  end if;

  if public.norm_phone(st.phone) = '' then
    return jsonb_build_object('ok', false, 'error', 'no_phone');
  end if;

  select count(*) into v_tries
    from public.device_transfer_attempts a
   where a.student_id = st.id and a.created_at > now() - interval '1 day';
  if v_tries >= 3 then
    return jsonb_build_object('ok', false, 'error', 'too_many_attempts');
  end if;

  if public.norm_phone(p_phone) = '' or public.norm_phone(p_phone) <> public.norm_phone(st.phone) then
    insert into public.device_transfer_attempts (student_id, ok) values (st.id, false);
    return jsonb_build_object('ok', false, 'error', 'phone_mismatch');
  end if;

  insert into public.device_transfer_attempts (student_id, ok) values (st.id, true);
  delete from public.device_conflicts where student_id = st.id;

  v_token := encode(gen_random_bytes(24), 'hex');
  update public.students
     set device_hash = public.token_hash(v_dev),
         device_bound_at = now(),
         last_seen = now(),
         token_hash = public.token_hash(v_token)
   where id = st.id
   returning * into st;

  select * into c from public.classes where id = st.class_id;
  return jsonb_build_object('ok', true, 'token', v_token, 'student', public.student_public(st, c));
end $function$;

grant execute on function public.student_transfer_device(text, text, text) to anon, authenticated;

-- ------------------------------------------------------- 3) teacher releases
create or replace function public.teacher_release_device(p_student_id uuid)
 returns jsonb
 language plpgsql
 security definer
 set search_path to 'public', 'pg_temp'
as $function$
declare
  v_uid uuid := public.teacher_guard();
  v_ok boolean := false;
begin
  select true into v_ok
    from public.students s
    join public.classes c on c.id = s.class_id
   where s.id = p_student_id
     and s.deleted_at is null
     and (c.teacher_id = v_uid or public.is_admin());
  if not coalesce(v_ok, false) then
    raise exception 'not_your_student' using errcode = '42501';
  end if;

  update public.students
     set device_hash = null, device_bound_at = null
   where id = p_student_id;
  delete from public.device_conflicts where student_id = p_student_id;

  return jsonb_build_object('ok', true, 'student_id', p_student_id);
end $function$;

revoke all on function public.teacher_release_device(uuid) from public, anon;
grant execute on function public.teacher_release_device(uuid) to authenticated;

-- ------------------------------------------------ 4) teacher saves the phone
create or replace function public.teacher_set_guardian_phone(p_student_id uuid, p_phone text)
 returns jsonb
 language plpgsql
 security definer
 set search_path to 'public', 'pg_temp'
as $function$
declare
  v_uid uuid := public.teacher_guard();
  v_ok boolean := false;
  v_phone text := public.norm_phone(p_phone);
begin
  select true into v_ok
    from public.students s
    join public.classes c on c.id = s.class_id
   where s.id = p_student_id
     and s.deleted_at is null
     and (c.teacher_id = v_uid or public.is_admin());
  if not coalesce(v_ok, false) then
    raise exception 'not_your_student' using errcode = '42501';
  end if;

  if v_phone <> '' and char_length(v_phone) < 10 then
    raise exception 'bad_phone' using errcode = '22023';
  end if;

  update public.students set phone = nullif(v_phone, '') where id = p_student_id;
  return jsonb_build_object('ok', true, 'phone', v_phone);
end $function$;

revoke all on function public.teacher_set_guardian_phone(uuid, text) from public, anon;
grant execute on function public.teacher_set_guardian_phone(uuid, text) to authenticated;

-- ---------------------------------------------------------------- 5) verify
select 'fn student_login' as check, count(*) as n from pg_proc where proname = 'student_login'
union all
select 'fn student_transfer_device', count(*) from pg_proc where proname = 'student_transfer_device'
union all
select 'fn teacher_release_device', count(*) from pg_proc where proname = 'teacher_release_device'
union all
select 'fn teacher_set_guardian_phone', count(*) from pg_proc where proname = 'teacher_set_guardian_phone'
union all
select 'fn norm_phone', count(*) from pg_proc where proname = 'norm_phone'
union all
select 'table device_transfer_attempts', count(*) from information_schema.tables
 where table_schema = 'public' and table_name = 'device_transfer_attempts'
union all
select 'students.phone column', count(*) from information_schema.columns
 where table_schema = 'public' and table_name = 'students' and column_name = 'phone'
union all
select 'norm_phone tests ok', case when public.norm_phone('0100 123-4567') = public.norm_phone('+201001234567')
        and public.norm_phone('00201001234567') = public.norm_phone('01001234567') then 1 else 0 end;

commit;

-- migration_v21_codes_phone.sql
-- teacher_class_codes now returns the guardian phone and whether a device is bound,
-- so the dashboard can prefill the phone field and show when a code needs releasing.
-- Run AFTER migration_v20_device_lock.sql (uses public.norm_phone).
begin;

drop function if exists public.teacher_class_codes(uuid);

create or replace function public.teacher_class_codes(p_class_id uuid)
returns table (
  code text,
  student_name text,
  used boolean,
  last_seen timestamp with time zone,
  student_id uuid,
  phone text,
  device_bound boolean
)
language plpgsql
security definer
set search_path to 'public', 'extensions', 'pg_temp'
as $function$
declare
  uid uuid := auth.uid();
  c public.classes;
begin
  if uid is null then
    raise exception 'not_signed_in' using errcode = '28000';
  end if;
  select * into c from public.classes where id = p_class_id;
  if c.id is null then
    raise exception 'class_not_found' using errcode = 'P0002';
  end if;
  if c.teacher_id <> uid and not public.is_admin() then
    raise exception 'not_your_class' using errcode = '42501';
  end if;
  return query
    select coalesce(s.code_plain, '—')::text,
           s.display_name,
           (s.last_seen is not null),
           s.last_seen,
           s.id,
           coalesce(public.norm_phone(s.phone), '')::text,
           (s.device_hash is not null)
      from public.students s
     where s.class_id = c.id and s.deleted_at is null
     order by (s.code_plain is null), s.code_plain nulls last, s.joined_at;
end $function$;

revoke all on function public.teacher_class_codes(uuid) from public;
grant execute on function public.teacher_class_codes(uuid) to authenticated;

select 'fn teacher_class_codes' as check, count(*) as n
  from pg_proc where proname = 'teacher_class_codes'
union all
select 'returns phone', count(*) from pg_proc
 where proname = 'teacher_class_codes'
   and pg_get_function_result(oid) like '%phone%';

commit;

-- migration_v22_student_phone.sql
-- The student types their own mobile number on first login; it is saved on the student
-- and shows in the teacher dashboard and the admin students list.
--  1) student_set_phone(p_token, p_phone, p_device_id) - the signed-in device saves the number.
--  2) admin_students_list now returns phone and device_bound.
-- Run after migration_v20_device_lock.sql and migration_v21_codes_phone.sql.
begin;

-- ------------------------------------------------ 1) student saves own number
create or replace function public.student_set_phone(
  p_token text,
  p_phone text,
  p_device_id text default null
)
 returns jsonb
 language plpgsql
 security definer
 set search_path to 'public', 'extensions', 'pg_temp'
as $function$
declare
  v_tok text := btrim(coalesce(p_token, ''));
  v_dev text := btrim(coalesce(p_device_id, ''));
  v_phone text := public.norm_phone(p_phone);
  st public.students;
begin
  if char_length(v_tok) < 16 then
    return jsonb_build_object('ok', false, 'error', 'not_signed_in');
  end if;

  select * into st from public.students
   where token_hash = public.token_hash(v_tok) and deleted_at is null
   limit 1;
  if st.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_signed_in');
  end if;

  if v_dev <> '' and st.device_hash is not null and st.device_hash <> public.token_hash(v_dev) then
    return jsonb_build_object('ok', false, 'error', 'device_taken');
  end if;

  if public.norm_phone(st.phone) <> '' then
    return jsonb_build_object('ok', true, 'already', true, 'phone', public.norm_phone(st.phone));
  end if;

  if char_length(v_phone) < 10 then
    return jsonb_build_object('ok', false, 'error', 'bad_phone');
  end if;

  update public.students set phone = v_phone where id = st.id;
  return jsonb_build_object('ok', true, 'already', false, 'phone', v_phone);
end $function$;

grant execute on function public.student_set_phone(text, text, text) to anon, authenticated;

-- ------------------------------------------------ 2) admin list with the number
drop function if exists public.admin_students_list(integer);

create or replace function public.admin_students_list(p_limit integer default 300)
returns table (
  student_id uuid, display_name text, class_id uuid, class_code text, class_name text,
  teacher_name text, attempts bigint, correct bigint, last_seen timestamptz, joined_at timestamptz, mastered bigint,
  phone text, device_bound boolean
)
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform public.admin_guard();
  return query
    select s.id, s.display_name, s.class_id, c.code, c.name, t.full_name,
           coalesce(a.n, 0), coalesce(a.ok, 0), s.last_seen, s.joined_at, coalesce(m.n, 0),
           coalesce(public.norm_phone(s.phone), '')::text, (s.device_hash is not null)
      from public.students s
      join public.classes c on c.id = s.class_id
      left join public.teachers t on t.user_id = c.teacher_id
      left join (select student_id, count(*) n, count(*) filter (where ok) ok
                   from public.attempts group by 1) a on a.student_id = s.id
      left join (select student_id, count(*) n from public.mastery
                  where stamped group by 1) m on m.student_id = s.id
     where s.deleted_at is null
     order by coalesce(s.last_seen, s.joined_at) desc
     limit greatest(1, least(coalesce(p_limit, 300), 1000));
end $$;

revoke all on function public.admin_students_list(integer) from public, anon;
grant execute on function public.admin_students_list(integer) to authenticated;

-- ------------------------------------------------ 3) verify
select 'fn student_set_phone' as check, count(*) as n from pg_proc where proname = 'student_set_phone'
union all
select 'admin_students_list has phone', count(*) from pg_proc
 where proname = 'admin_students_list' and pg_get_function_result(oid) like '%phone%';

commit;

-- migration_v23_subscription_requests.sql
-- 1) A plan request carries a contact phone (required).
-- 2) One pending request per teacher: a repeat of the same or a lower plan is refused,
--    a higher plan upgrades the pending request in place.
-- 3) Admin can delete a subscription request, and delete a plan that nobody uses.
-- Plan ranking = price_egp, then sort, then created_at (highest wins).
-- Run after migration_v22_student_phone.sql.
begin;

-- ------------------------------------------------------- 1) contact phone
alter table public.teacher_subscriptions add column if not exists contact_phone text;

-- ------------------------------------------------------- 2) keep one pending
-- Remove duplicate pending requests per teacher, keeping the newest one.
-- Print how many rows will be removed BEFORE removing them.
select 'pending duplicates to remove' as check, count(*)::text as n
  from (
    select id, row_number() over (partition by teacher_id order by created_at desc, id desc) as rn
      from public.teacher_subscriptions where status = 'pending'
  ) t where t.rn > 1;

select 'pending kept (one per teacher)' as check, count(*)::text as n
  from public.teacher_subscriptions where status = 'pending';

with ranked as (
  select id,
         row_number() over (partition by teacher_id order by created_at desc, id desc) as rn
    from public.teacher_subscriptions
   where status = 'pending'
)
delete from public.teacher_subscriptions ts
 using ranked r
 where ts.id = r.id and r.rn > 1;

create unique index if not exists subs_one_pending_per_teacher
  on public.teacher_subscriptions (teacher_id)
  where status = 'pending';

-- ------------------------------------------------------- 3) request a plan
drop function if exists public.teacher_request_plan(uuid);

create or replace function public.teacher_request_plan(p_plan_id uuid, p_phone text default null)
returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  uid uuid := auth.uid();
  p public.plans;
  pend public.teacher_subscriptions;
  oldp public.plans;
  v_phone text := public.norm_phone(p_phone);
  s public.teacher_subscriptions;
begin
  if uid is null then
    raise exception 'not_signed_in' using errcode = '28000';
  end if;

  select * into p from public.plans where id = p_plan_id and active;
  if p.id is null then
    raise exception 'plan_not_found' using errcode = 'P0002';
  end if;

  if char_length(v_phone) < 10 then
    raise exception 'phone_required' using errcode = '22023';
  end if;

  select * into pend from public.teacher_subscriptions
   where teacher_id = uid and status = 'pending'
   order by created_at desc limit 1;

  if pend.id is null then
    insert into public.teacher_subscriptions (teacher_id, plan_id, status, amount_egp, created_by, contact_phone)
    values (uid, p.id, 'pending', p.price_egp, uid, v_phone)
    returning * into s;
    return jsonb_build_object('ok', true, 'upgraded', false, 'subscription_id', s.id,
                              'plan_name', p.name, 'amount_egp', s.amount_egp);
  end if;

  select * into oldp from public.plans where id = pend.plan_id;

  -- higher plan only: compare (price_egp, sort, created_at)
  if (p.price_egp, p.sort, p.created_at) > (coalesce(oldp.price_egp, 0), coalesce(oldp.sort, 0), coalesce(oldp.created_at, now())) then
    update public.teacher_subscriptions
       set plan_id = p.id, amount_egp = p.price_egp, contact_phone = v_phone
     where id = pend.id
     returning * into s;
    return jsonb_build_object('ok', true, 'upgraded', true, 'subscription_id', s.id,
                              'plan_name', p.name, 'amount_egp', s.amount_egp,
                              'previous_plan', coalesce(oldp.name, ''));
  end if;

  return jsonb_build_object('ok', false, 'error', 'pending_exists',
                            'pending_plan', coalesce(oldp.name, ''), 'subscription_id', pend.id);
end $$;

revoke all on function public.teacher_request_plan(uuid, text) from public, anon;
grant execute on function public.teacher_request_plan(uuid, text) to authenticated;

-- ------------------------------------------------------- 4) admin: delete request
create or replace function public.admin_subscription_delete(p_sub_id uuid)
returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  perform public.admin_guard();
  delete from public.teacher_subscriptions where id = p_sub_id;
  if not found then
    raise exception 'subscription_not_found' using errcode = 'P0002';
  end if;
  return jsonb_build_object('ok', true, 'deleted', p_sub_id);
end $$;

revoke all on function public.admin_subscription_delete(uuid) from public, anon;
grant execute on function public.admin_subscription_delete(uuid) to authenticated;

-- ------------------------------------------------------- 5) admin: delete plan
create or replace function public.admin_plan_delete(p_plan_id uuid)
returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_teachers int;
  v_name text;
begin
  perform public.admin_guard();
  select name into v_name from public.plans where id = p_plan_id;
  if v_name is null then
    raise exception 'plan_not_found' using errcode = 'P0002';
  end if;

  select count(distinct ts.teacher_id) into v_teachers
    from public.teacher_subscriptions ts
   where ts.plan_id = p_plan_id;

  if v_teachers > 0 then
    raise exception 'plan_in_use:%', v_teachers using errcode = '23503';
  end if;

  delete from public.plans where id = p_plan_id;
  return jsonb_build_object('ok', true, 'deleted', p_plan_id, 'name', v_name);
end $$;

revoke all on function public.admin_plan_delete(uuid) from public, anon;
grant execute on function public.admin_plan_delete(uuid) to authenticated;

-- ------------------------------------------------------- 6) admin plan list
create or replace function public.admin_plans_list()
returns table (
  plan_id uuid, name text, max_students integer, max_classes integer,
  price_egp integer, duration_days integer, active boolean, sort integer,
  subscribers bigint, created_at timestamptz
)
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform public.admin_guard();
  return query
    select p.id, p.name, p.max_students, p.max_classes, p.price_egp, p.duration_days,
           p.active, p.sort,
           (select count(distinct ts.teacher_id) from public.teacher_subscriptions ts where ts.plan_id = p.id),
           p.created_at
      from public.plans p
     order by p.price_egp, p.sort, p.created_at;
end $$;

revoke all on function public.admin_plans_list() from public, anon;
grant execute on function public.admin_plans_list() to authenticated;

-- ------------------------------------------------------- 7) request list + phone
drop function if exists public.admin_subscriptions_list();

create or replace function public.admin_subscriptions_list()
returns table (
  subscription_id uuid, teacher_id uuid, teacher_name text, teacher_uid text,
  plan_id uuid, plan_name text, status text, amount_egp integer,
  starts_at timestamptz, expires_at timestamptz, days_left integer,
  students integer, max_students integer, created_at timestamptz, contact_phone text
)
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform public.admin_guard();
  return query
    select ts.id, ts.teacher_id, t.full_name, t.uid,
           ts.plan_id, p.name, ts.status, ts.amount_egp,
           ts.starts_at, ts.expires_at,
           case when ts.expires_at is null then null
                else greatest(0, ceil(extract(epoch from (ts.expires_at - now())) / 86400))::int end,
           public.teacher_student_count(ts.teacher_id), p.max_students, ts.created_at,
           coalesce(public.norm_phone(ts.contact_phone), '')::text
      from public.teacher_subscriptions ts
      left join public.teachers t on t.user_id = ts.teacher_id
      left join public.plans p on p.id = ts.plan_id
     order by ts.created_at desc;
end $$;

revoke all on function public.admin_subscriptions_list() from public, anon;
grant execute on function public.admin_subscriptions_list() to authenticated;

-- ------------------------------------------------------- 8) verify
select 'pending rows after cleanup' as check, count(*)::text as n
  from public.teacher_subscriptions where status = 'pending'
union all
select 'teachers with >1 pending', count(*)::text from (
  select teacher_id from public.teacher_subscriptions where status = 'pending' group by 1 having count(*) > 1
) x
union all
select 'unique pending index', count(*)::text from pg_indexes
 where indexname = 'subs_one_pending_per_teacher'
union all
select 'contact_phone column', count(*)::text from information_schema.columns
 where table_schema = 'public' and table_name = 'teacher_subscriptions' and column_name = 'contact_phone'
union all
select 'fn admin_plan_delete', count(*)::text from pg_proc where proname = 'admin_plan_delete'
union all
select 'fn admin_subscription_delete', count(*)::text from pg_proc where proname = 'admin_subscription_delete';

commit;

-- migration_v24_move_student.sql
-- Moving a student to another teacher's class keeps every bit of progress:
-- attempts, mastery and student_state are all keyed by student_id only.
--   1) app_settings: general limits the admin can change.
--   2) admin_move_student: admin-only move, capacity checked, logged.
-- Run after migration_v23_subscription_requests.sql.
begin;

-- ------------------------------------------------------- 1) settings
create table if not exists public.app_settings (
  key text primary key,
  value integer not null,
  updated_at timestamp with time zone not null default now(),
  updated_by uuid
);
alter table public.app_settings enable row level security;
revoke all on public.app_settings from anon, authenticated;

insert into public.app_settings (key, value) values
  ('max_classes_per_teacher', 0),
  ('max_students_per_class', 30),
  ('codes_per_class', 30)
on conflict (key) do nothing;

create or replace function public.setting_int(p_key text, p_default integer)
returns integer
language sql stable security definer set search_path to 'public', 'pg_temp' as $$
  select coalesce((select s.value from public.app_settings s where s.key = p_key), p_default);
$$;
revoke all on function public.setting_int(text, integer) from public, anon;
grant execute on function public.setting_int(text, integer) to authenticated;

create or replace function public.admin_settings_get()
returns jsonb
language plpgsql stable security definer set search_path to 'public', 'pg_temp' as $$
begin
  perform public.admin_guard();
  return jsonb_build_object(
    'max_classes_per_teacher', public.setting_int('max_classes_per_teacher', 0),
    'max_students_per_class', public.setting_int('max_students_per_class', 30),
    'codes_per_class', public.setting_int('codes_per_class', 30)
  );
end $$;
revoke all on function public.admin_settings_get() from public, anon;
grant execute on function public.admin_settings_get() to authenticated;

create or replace function public.admin_settings_set(p_key text, p_value integer)
returns jsonb
language plpgsql security definer set search_path to 'public', 'pg_temp' as $$
begin
  perform public.admin_guard();
  if p_key not in ('max_classes_per_teacher', 'max_students_per_class', 'codes_per_class') then
    raise exception 'unknown_setting' using errcode = '22023';
  end if;
  if p_value < 0 or p_value > 10000 then
    raise exception 'bad_value' using errcode = '22023';
  end if;
  insert into public.app_settings (key, value, updated_at, updated_by)
  values (p_key, p_value, now(), auth.uid())
  on conflict (key) do update set value = excluded.value, updated_at = now(), updated_by = auth.uid();
  return jsonb_build_object('ok', true, 'key', p_key, 'value', p_value);
end $$;
revoke all on function public.admin_settings_set(text, integer) from public, anon;
grant execute on function public.admin_settings_set(text, integer) to authenticated;

-- ------------------------------------------------------- 2) move log
create table if not exists public.student_moves (
  id bigserial primary key,
  student_id uuid not null references public.students(id) on delete cascade,
  from_class_id uuid,
  to_class_id uuid,
  moved_by uuid,
  moved_at timestamp with time zone not null default now()
);
alter table public.student_moves enable row level security;
revoke all on public.student_moves from anon, authenticated;

-- ------------------------------------------------------- 3) the move
create or replace function public.admin_move_student(p_student_id uuid, p_to_class_id uuid)
returns jsonb
language plpgsql security definer set search_path to 'public', 'pg_temp' as $$
declare
  v_from uuid;
  v_from_teacher uuid;
  v_to_teacher uuid;
  v_to_name text;
  v_count int;
  v_cap int;
begin
  perform public.admin_guard();

  select s.class_id into v_from
    from public.students s
   where s.id = p_student_id and s.deleted_at is null;
  if v_from is null then
    raise exception 'student_not_found' using errcode = 'P0002';
  end if;
  if v_from = p_to_class_id then
    raise exception 'same_class' using errcode = '22023';
  end if;

  select c.teacher_id, c.name into v_to_teacher, v_to_name
    from public.classes c
   where c.id = p_to_class_id and c.archived = false;
  if v_to_teacher is null then
    raise exception 'class_not_found' using errcode = 'P0002';
  end if;

  select c.teacher_id into v_from_teacher from public.classes c where c.id = v_from;
  if v_from_teacher = v_to_teacher then
    raise exception 'same_teacher' using errcode = '22023';
  end if;

  v_cap := public.setting_int('max_students_per_class', 30);
  if v_cap > 0 then
    select count(*) into v_count
      from public.students s
     where s.class_id = p_to_class_id and s.deleted_at is null;
    if v_count >= v_cap then
      raise exception 'class_full:%', v_cap using errcode = '23514';
    end if;
  end if;

  update public.students set class_id = p_to_class_id where id = p_student_id;

  insert into public.student_moves (student_id, from_class_id, to_class_id, moved_by)
  values (p_student_id, v_from, p_to_class_id, auth.uid());

  return jsonb_build_object('ok', true, 'student_id', p_student_id,
                            'from_class', v_from, 'to_class', p_to_class_id,
                            'to_class_name', v_to_name);
end $$;

revoke all on function public.admin_move_student(uuid, uuid) from public, anon;
grant execute on function public.admin_move_student(uuid, uuid) to authenticated;

-- ------------------------------------------------------- 4) verify
select 'fn admin_move_student' as check, count(*)::text as n from pg_proc where proname = 'admin_move_student'
union all
select 'table student_moves', count(*)::text from information_schema.tables
 where table_schema = 'public' and table_name = 'student_moves'
union all
select 'settings rows', count(*)::text from public.app_settings
union all
select 'students', count(*)::text from public.students where deleted_at is null
union all
select 'attempts rows', count(*)::text from public.attempts
union all
select 'mastery rows', count(*)::text from public.mastery;

commit;

-- migration_v25_limits.sql
-- General limits enforced in the database, plus 30 codes per class.
--   1) create_class: respects app_settings.max_classes_per_teacher (0 = no limit)
--   2) teacher_create_student: respects app_settings.max_students_per_class
--   3) teacher_generate_codes: default 30 codes instead of 25
-- Run after migration_v24_move_student.sql (app_settings + setting_int).
begin;

-- ------------------------------------------------------- 1) class limit
CREATE OR REPLACE FUNCTION public.create_class(p_name text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'pg_temp'
AS $function$
declare
  uid uuid := auth.uid();
  c public.classes;
  clean text := btrim(coalesce(p_name, ''));
  v_limit int;
  v_count int;
begin
  if uid is null then
    raise exception 'not_signed_in' using errcode = '28000';
  end if;
  if char_length(clean) < 1 then clean := 'فصل جديد'; end if;

  v_limit := public.setting_int('max_classes_per_teacher', 0);
  if v_limit > 0 then
    select count(*) into v_count
      from public.classes
     where teacher_id = uid and archived = false;
    if v_count >= v_limit then
      raise exception 'classes_limit:%', v_limit using errcode = '23514';
    end if;
  end if;

  insert into public.classes (code, name, teacher_id)
  values (public.mk_class_code(), left(clean, 80), uid)
  returning * into c;

  return jsonb_build_object('class_id', c.id, 'code', c.code, 'name', c.name);
end $function$;

-- ------------------------------------------------------- 2) class capacity
CREATE OR REPLACE FUNCTION public.teacher_create_student(p_class_id uuid, p_name text, p_phone text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'pg_temp'
AS $function$
declare
  uid uuid := auth.uid();
  c public.classes;
  st public.students;
  v_name text := left(regexp_replace(btrim(coalesce(p_name, '')), '\s+', ' ', 'g'), 40);
  v_phone text := public.phone_digits(p_phone);
  v_code text;
  tries int := 0;
  v_cap int;
  v_count int;
begin
  if uid is null then
    raise exception 'not_signed_in' using errcode = '28000';
  end if;
  select * into c from public.classes where id = p_class_id;
  if c.id is null then
    raise exception 'class_not_found' using errcode = 'P0002';
  end if;
  if c.teacher_id <> uid and not public.is_admin() then
    raise exception 'not_your_class' using errcode = '42501';
  end if;
  if char_length(v_name) < 2 then
    raise exception 'bad_name' using errcode = '22023';
  end if;
  if v_phone is not null and char_length(v_phone) < 8 then
    raise exception 'bad_phone' using errcode = '22023';
  end if;

  v_cap := public.setting_int('max_students_per_class', 30);
  if v_cap > 0 then
    select count(*) into v_count
      from public.students
     where class_id = c.id and deleted_at is null;
    if v_count >= v_cap then
      raise exception 'class_full:%', v_cap using errcode = '23514';
    end if;
  end if;

  if exists (select 1 from public.students
              where class_id = c.id and deleted_at is null
                and public.norm_name(display_name) = public.norm_name(v_name)) then
    raise exception 'name_taken' using errcode = '23505';
  end if;

  loop
    tries := tries + 1;
    v_code := public.mk_student_code();
    exit when not exists (select 1 from public.students where code_hash = public.token_hash(v_code));
    if tries > 20 then
      raise exception 'code_exhausted' using errcode = 'P0001';
    end if;
  end loop;

  insert into public.students (class_id, display_name, phone, token_hash, code_hash, code_set_at, last_seen)
  values (c.id, v_name, v_phone, public.token_hash(encode(gen_random_bytes(24), 'hex')),
          public.token_hash(v_code), now(), now())
  returning * into st;

  return jsonb_build_object(
    'ok', true,
    'student_id', st.id,
    'code', v_code,
    'name', st.display_name,
    'phone_last4', case when st.phone is null then null else right(st.phone, 4) end,
    'class', jsonb_build_object('code', c.code, 'name', c.name),
    'over_limit', public.teacher_over_limit(c.teacher_id)
  );
end $function$;

-- ------------------------------------------------------- 3) 30 codes per class
create or replace function public.teacher_generate_codes(p_class_id uuid, p_count int default 30)
returns jsonb
language plpgsql
security definer
set search_path to 'public', 'extensions', 'pg_temp'
as $function$
declare
  uid uuid := auth.uid();
  c public.classes;
  n int := least(greatest(coalesce(p_count, 30), 1), 200);
  i int := 0;
  tries int;
  v_code text;
  v_codes text[] := '{}';
begin
  if uid is null then
    raise exception 'not_signed_in' using errcode = '28000';
  end if;
  select * into c from public.classes where id = p_class_id;
  if c.id is null then
    raise exception 'class_not_found' using errcode = 'P0002';
  end if;
  if c.teacher_id <> uid and not public.is_admin() then
    raise exception 'not_your_class' using errcode = '42501';
  end if;
  while i < n loop
    tries := 0;
    loop
      tries := tries + 1;
      v_code := public.mk_student_code();
      exit when not exists (select 1 from public.students where code_hash = public.token_hash(v_code));
      if tries > 40 then
        raise exception 'code_exhausted' using errcode = 'P0001';
      end if;
    end loop;
    insert into public.students (class_id, display_name, token_hash, code_hash, code_plain, code_set_at)
    values (c.id, null, public.token_hash(encode(gen_random_bytes(24), 'hex')),
            public.token_hash(v_code), v_code, now());
    v_codes := v_codes || v_code;
    i := i + 1;
  end loop;
  return jsonb_build_object('ok', true, 'count', n, 'codes', to_jsonb(v_codes));
end $function$;

-- ------------------------------------------------------- 4) verify
select 'setting max_students_per_class' as check, public.setting_int('max_students_per_class', 30)::text as n
union all
select 'setting max_classes_per_teacher', public.setting_int('max_classes_per_teacher', 0)::text
union all
select 'setting codes_per_class', public.setting_int('codes_per_class', 30)::text
union all
select 'create_class has limit', case when position('classes_limit' in pg_get_functiondef('public.create_class(text)'::regprocedure)) > 0 then '1' else '0' end
union all
select 'create_student has cap', case when position('class_full' in pg_get_functiondef('public.teacher_create_student(uuid,text,text)'::regprocedure)) > 0 then '1' else '0' end
union all
select 'generate_codes default 30', case when pg_get_function_arguments('public.teacher_generate_codes(uuid,integer)'::regprocedure) like '%30%' then '1' else '0' end;

commit;

-- migration_v26_grants_fix.sql
-- Fixes the admin dashboard after v22-v25:
--   1) admin_students_list was broken: plpgsql could not tell a column from an
--      OUT parameter (42702). Rebuilt with #variable_conflict use_column.
--   2) Re-grants execute on every function that was dropped and recreated,
--      so the dashboard can call all of them again.
--   3) Reloads the PostgREST schema cache.
begin;

-- ------------------------------------------------------- 1) fixed function
create or replace function public.admin_students_list(p_limit integer default 300)
returns table (
  student_id uuid, display_name text, class_id uuid, class_code text, class_name text,
  teacher_name text, attempts bigint, correct bigint, last_seen timestamptz, joined_at timestamptz, mastered bigint,
  phone text, device_bound boolean
)
language plpgsql stable security definer set search_path = public, pg_temp as $$
#variable_conflict use_column
begin
  perform public.admin_guard();
  return query
    select s.id, s.display_name, s.class_id, c.code, c.name, t.full_name,
           coalesce(a.n, 0), coalesce(a.ok, 0), s.last_seen, s.joined_at, coalesce(m.n, 0),
           coalesce(public.norm_phone(s.phone), '')::text, (s.device_hash is not null)
      from public.students s
      join public.classes c on c.id = s.class_id
      left join public.teachers t on t.user_id = c.teacher_id
      left join (select student_id, count(*) n, count(*) filter (where ok) ok
                   from public.attempts group by 1) a on a.student_id = s.id
      left join (select student_id, count(*) n from public.mastery
                  where stamped group by 1) m on m.student_id = s.id
     where s.deleted_at is null
     order by coalesce(s.last_seen, s.joined_at) desc
     limit greatest(1, least(coalesce(p_limit, 300), 1000));
end $$;

-- ------------------------------------------------------- 2) grants, all at once
do $$
declare
  sig text;
  sigs text[] := array[
    'public.admin_students_list(integer)',
    'public.admin_subscriptions_list()',
    'public.admin_plans_list()',
    'public.admin_plan_save(uuid,text,integer,integer,integer,boolean,integer)',
    'public.admin_plan_delete(uuid)',
    'public.admin_subscription_delete(uuid)',
    'public.admin_activate_subscription(uuid,integer)',
    'public.admin_classes_list()',
    'public.admin_teachers_list()',
    'public.admin_schools_list()',
    'public.admin_stats()',
    'public.admin_settings_get()',
    'public.admin_settings_set(text,integer)',
    'public.admin_move_student(uuid,uuid)',
    'public.teacher_class_codes(uuid)',
    'public.teacher_curriculum(uuid)',
    'public.teacher_release_device(uuid)',
    'public.teacher_set_guardian_phone(uuid,text)',
    'public.teacher_request_plan(uuid,text)',
    'public.teacher_generate_codes(uuid,integer)',
    'public.teacher_create_student(uuid,text,text)',
    'public.create_class(text)',
    'public.setting_int(text,integer)'
  ];
begin
  foreach sig in array sigs loop
    begin
      execute format('grant execute on function %s to authenticated', sig);
    exception when undefined_function then
      raise notice 'skip missing %', sig;
    end;
  end loop;

  -- anon-callable student entry points
  begin execute 'grant execute on function public.student_login(text,text) to anon'; exception when undefined_function then null; end;
  begin execute 'grant execute on function public.student_set_phone(text,text,text) to anon'; exception when undefined_function then null; end;
  begin execute 'grant execute on function public.student_transfer_device(text,text,text) to anon'; exception when undefined_function then null; end;
  begin execute 'grant execute on function public.plans_list() to anon'; exception when undefined_function then null; end;
end $$;

-- ------------------------------------------------------- 3) reload the API cache
notify pgrst, 'reload schema';

-- ------------------------------------------------------- 4) verify
select 'admin_students_list exec (authenticated)' as check,
       has_function_privilege('authenticated', 'public.admin_students_list(integer)', 'execute')::text as n
union all
select 'admin_subscriptions_list exec',
       has_function_privilege('authenticated', 'public.admin_subscriptions_list()', 'execute')::text
union all
select 'admin_plans_list exec',
       has_function_privilege('authenticated', 'public.admin_plans_list()', 'execute')::text
union all
select 'admin_move_student exec',
       has_function_privilege('authenticated', 'public.admin_move_student(uuid,uuid)', 'execute')::text
union all
select 'admin_plan_delete exec',
       has_function_privilege('authenticated', 'public.admin_plan_delete(uuid)', 'execute')::text
union all
select 'admin_subscription_delete exec',
       has_function_privilege('authenticated', 'public.admin_subscription_delete(uuid)', 'execute')::text
union all
select 'admin_settings_get exec',
       has_function_privilege('authenticated', 'public.admin_settings_get()', 'execute')::text
union all
select 'teacher_class_codes exec',
       has_function_privilege('authenticated', 'public.teacher_class_codes(uuid)', 'execute')::text
union all
select 'create_class exec',
       has_function_privilege('authenticated', 'public.create_class(text)', 'execute')::text
union all
select 'teacher_create_student exec',
       has_function_privilege('authenticated', 'public.teacher_create_student(uuid,text,text)', 'execute')::text
union all
select 'teacher_generate_codes exec',
       has_function_privilege('authenticated', 'public.teacher_generate_codes(uuid,integer)', 'execute')::text
union all
select 'student_set_phone exec (anon)',
       has_function_privilege('anon', 'public.student_set_phone(text,text,text)', 'execute')::text;

commit;

-- migration_v27_space_report.sql
-- Estimated space per teacher (admin only).
-- Storage today holds nothing (book PDFs live on Google Drive, covers are not built yet),
-- so the only real usage is Postgres rows. This sums the row bytes of each teacher's
-- students and their progress rows. It is an ESTIMATE: it does not include indexes,
-- WAL, or the shared curriculum tables (docs/questions belong to nobody).
-- Run after migration_v26_grants_fix.sql.
begin;

create or replace function public.admin_space_report()
returns table (
  teacher_id uuid,
  teacher_name text,
  teacher_uid text,
  students bigint,
  student_bytes bigint,
  attempt_bytes bigint,
  state_bytes bigint,
  mastery_bytes bigint,
  total_bytes bigint
)
language plpgsql stable security definer set search_path to 'public', 'pg_temp' as $$
#variable_conflict use_column
begin
  perform public.admin_guard();
  return query
  with mine as (
    select s.id as sid, c.teacher_id as tid
      from public.students s
      join public.classes c on c.id = s.class_id
     where s.deleted_at is null
  ),
  sb as (
    select m.tid, count(*) as n, coalesce(sum(pg_column_size(s)), 0) as b
      from mine m join public.students s on s.id = m.sid
     group by 1
  ),
  ab as (
    select m.tid, coalesce(sum(pg_column_size(a)), 0) as b
      from mine m join public.attempts a on a.student_id = m.sid
     group by 1
  ),
  stb as (
    select m.tid, coalesce(sum(pg_column_size(x)), 0) as b
      from mine m join public.student_state x on x.student_id = m.sid
     group by 1
  ),
  mb as (
    select m.tid, coalesce(sum(pg_column_size(y)), 0) as b
      from mine m join public.mastery y on y.student_id = m.sid
     group by 1
  )
  select t.user_id,
         t.full_name,
         t.uid,
         coalesce(sb.n, 0)::bigint,
         coalesce(sb.b, 0)::bigint,
         coalesce(ab.b, 0)::bigint,
         coalesce(stb.b, 0)::bigint,
         coalesce(mb.b, 0)::bigint,
         (coalesce(sb.b, 0) + coalesce(ab.b, 0) + coalesce(stb.b, 0) + coalesce(mb.b, 0))::bigint
    from public.teachers t
    left join sb on sb.tid = t.user_id
    left join ab on ab.tid = t.user_id
    left join stb on stb.tid = t.user_id
    left join mb on mb.tid = t.user_id
   where t.deleted_at is null
   order by 9 desc;
end $$;

revoke all on function public.admin_space_report() from public, anon;
grant execute on function public.admin_space_report() to authenticated;

create or replace function public.admin_space_total()
returns jsonb
language plpgsql stable security definer set search_path to 'public', 'pg_temp' as $$
declare
  v_db bigint;
  v_students bigint;
  v_attempts bigint;
begin
  perform public.admin_guard();
  select pg_database_size(current_database()) into v_db;
  select coalesce(sum(pg_column_size(s)), 0) into v_students
    from public.students s where s.deleted_at is null;
  select coalesce(sum(pg_column_size(a)), 0) into v_attempts from public.attempts a;
  return jsonb_build_object(
    'db_bytes', v_db,
    'students_bytes', v_students,
    'attempts_bytes', v_attempts,
    'free_plan_db_limit_bytes', 524288000
  );
end $$;

revoke all on function public.admin_space_total() from public, anon;
grant execute on function public.admin_space_total() to authenticated;

select 'fn admin_space_report' as check, count(*)::text as n
  from pg_proc where proname = 'admin_space_report'
union all
select 'fn admin_space_total', count(*)::text from pg_proc where proname = 'admin_space_total'
union all
select 'report exec (authenticated)',
       has_function_privilege('authenticated', 'public.admin_space_report()', 'execute')::text
union all
select 'total exec (authenticated)',
       has_function_privilege('authenticated', 'public.admin_space_total()', 'execute')::text
union all
select 'students rows', count(*)::text from public.students where deleted_at is null
union all
select 'attempts rows', count(*)::text from public.attempts;

commit;

-- migration_v28_admin_delete.sql
-- The admin had no way to delete a student or a class (admin_soft_delete only knows
-- doc / question / monster / school / teacher). This adds both, with guards.
-- Run after migration_v27_space_report.sql.
begin;

-- ------------------------------------------------------- 1) delete a student
create or replace function public.admin_delete_student(p_student_id uuid)
returns jsonb
language plpgsql security definer set search_path to 'public', 'pg_temp' as $$
#variable_conflict use_column
declare
  st public.students;
begin
  perform public.admin_guard();
  select * into st from public.students where id = p_student_id and deleted_at is null;
  if st.id is null then
    raise exception 'student_not_found' using errcode = 'P0002';
  end if;
  update public.students
     set deleted_at = now(),
         device_hash = null,
         device_bound_at = null
   where id = p_student_id;
  delete from public.device_conflicts where student_id = p_student_id;
  return jsonb_build_object('ok', true, 'deleted', p_student_id, 'name', st.display_name);
end $$;

revoke all on function public.admin_delete_student(uuid) from public, anon;
grant execute on function public.admin_delete_student(uuid) to authenticated;

-- ------------------------------------------------------- 2) delete a class
create or replace function public.admin_delete_class(p_class_id uuid, p_force boolean default false)
returns jsonb
language plpgsql security definer set search_path to 'public', 'pg_temp' as $$
#variable_conflict use_column
declare
  c public.classes;
  v_students int;
begin
  perform public.admin_guard();
  select * into c from public.classes where id = p_class_id;
  if c.id is null then
    raise exception 'class_not_found' using errcode = 'P0002';
  end if;

  select count(*) into v_students from public.students
   where class_id = p_class_id and deleted_at is null;

  if v_students > 0 and not coalesce(p_force, false) then
    raise exception 'class_not_empty:%', v_students using errcode = '23503';
  end if;

  if v_students > 0 then
    update public.students
       set deleted_at = now(), device_hash = null, device_bound_at = null
     where class_id = p_class_id and deleted_at is null;
    delete from public.device_conflicts
     where student_id in (select id from public.students where class_id = p_class_id);
  end if;

  update public.classes set archived = true where id = p_class_id;

  return jsonb_build_object('ok', true, 'class_id', p_class_id, 'name', c.name,
                            'students_deleted', v_students);
end $$;

revoke all on function public.admin_delete_class(uuid, boolean) from public, anon;
grant execute on function public.admin_delete_class(uuid, boolean) to authenticated;

-- ------------------------------------------------------- 3) verify
select 'fn admin_delete_student' as check, count(*)::text as n from pg_proc where proname = 'admin_delete_student'
union all
select 'fn admin_delete_class', count(*)::text from pg_proc where proname = 'admin_delete_class'
union all
select 'delete_student exec',
       has_function_privilege('authenticated', 'public.admin_delete_student(uuid)', 'execute')::text
union all
select 'delete_class exec',
       has_function_privilege('authenticated', 'public.admin_delete_class(uuid,boolean)', 'execute')::text
union all
select 'students now', count(*)::text from public.students where deleted_at is null
union all
select 'classes now', count(*)::text from public.classes where archived = false;

commit;

-- migration_v29_active_students.sql
-- The class capacity now counts ACTIVE students only: a student who has a name or
-- has logged in at least once. Empty code rows (placeholders created by
-- teacher_generate_codes) no longer fill the class.
-- Affects: teacher_create_student (add), admin_move_student (target class).
-- Run after migration_v28_admin_delete.sql.
begin;

-- ------------------------------------------------------- 1) add a student
CREATE OR REPLACE FUNCTION public.teacher_create_student(p_class_id uuid, p_name text, p_phone text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'pg_temp'
AS $function$
declare
  uid uuid := auth.uid();
  c public.classes;
  st public.students;
  v_name text := left(regexp_replace(btrim(coalesce(p_name, '')), '\s+', ' ', 'g'), 40);
  v_phone text := public.phone_digits(p_phone);
  v_code text;
  tries int := 0;
  v_cap int;
  v_count int;
begin
  if uid is null then
    raise exception 'not_signed_in' using errcode = '28000';
  end if;
  select * into c from public.classes where id = p_class_id;
  if c.id is null then
    raise exception 'class_not_found' using errcode = 'P0002';
  end if;
  if c.teacher_id <> uid and not public.is_admin() then
    raise exception 'not_your_class' using errcode = '42501';
  end if;
  if char_length(v_name) < 2 then
    raise exception 'bad_name' using errcode = '22023';
  end if;
  if v_phone is not null and char_length(v_phone) < 8 then
    raise exception 'bad_phone' using errcode = '22023';
  end if;

  v_cap := public.setting_int('max_students_per_class', 30);
  if v_cap > 0 then
    select count(*) into v_count
      from public.students s
     where s.class_id = c.id
       and s.deleted_at is null
       and (coalesce(btrim(s.display_name), '') <> '' or s.last_seen is not null);
    if v_count >= v_cap then
      raise exception 'class_full:%', v_cap using errcode = '23514';
    end if;
  end if;

  if exists (select 1 from public.students
              where class_id = c.id and deleted_at is null
                and public.norm_name(display_name) = public.norm_name(v_name)) then
    raise exception 'name_taken' using errcode = '23505';
  end if;

  loop
    tries := tries + 1;
    v_code := public.mk_student_code();
    exit when not exists (select 1 from public.students where code_hash = public.token_hash(v_code));
    if tries > 20 then
      raise exception 'code_exhausted' using errcode = 'P0001';
    end if;
  end loop;

  insert into public.students (class_id, display_name, phone, token_hash, code_hash, code_set_at, last_seen)
  values (c.id, v_name, v_phone, public.token_hash(encode(gen_random_bytes(24), 'hex')),
          public.token_hash(v_code), now(), now())
  returning * into st;

  return jsonb_build_object(
    'ok', true,
    'student_id', st.id,
    'code', v_code,
    'name', st.display_name,
    'phone_last4', case when st.phone is null then null else right(st.phone, 4) end,
    'class', jsonb_build_object('code', c.code, 'name', c.name),
    'over_limit', public.teacher_over_limit(c.teacher_id)
  );
end $function$;

-- ------------------------------------------------------- 2) move a student
create or replace function public.admin_move_student(p_student_id uuid, p_to_class_id uuid)
returns jsonb
language plpgsql security definer set search_path to 'public', 'pg_temp' as $$
#variable_conflict use_column
declare
  v_from uuid;
  v_from_teacher uuid;
  v_to_teacher uuid;
  v_to_name text;
  v_count int;
  v_cap int;
begin
  perform public.admin_guard();

  select s.class_id into v_from
    from public.students s
   where s.id = p_student_id and s.deleted_at is null;
  if v_from is null then
    raise exception 'student_not_found' using errcode = 'P0002';
  end if;
  if v_from = p_to_class_id then
    raise exception 'same_class' using errcode = '22023';
  end if;

  select c.teacher_id, c.name into v_to_teacher, v_to_name
    from public.classes c
   where c.id = p_to_class_id and c.archived = false;
  if v_to_teacher is null then
    raise exception 'class_not_found' using errcode = 'P0002';
  end if;

  select c.teacher_id into v_from_teacher from public.classes c where c.id = v_from;
  if v_from_teacher = v_to_teacher then
    raise exception 'same_teacher' using errcode = '22023';
  end if;

  v_cap := public.setting_int('max_students_per_class', 30);
  if v_cap > 0 then
    select count(*) into v_count
      from public.students s
     where s.class_id = p_to_class_id
       and s.deleted_at is null
       and (coalesce(btrim(s.display_name), '') <> '' or s.last_seen is not null);
    if v_count >= v_cap then
      raise exception 'class_full:%', v_cap using errcode = '23514';
    end if;
  end if;

  update public.students set class_id = p_to_class_id where id = p_student_id;

  insert into public.student_moves (student_id, from_class_id, to_class_id, moved_by)
  values (p_student_id, v_from, p_to_class_id, auth.uid());

  return jsonb_build_object('ok', true, 'student_id', p_student_id,
                            'from_class', v_from, 'to_class', p_to_class_id,
                            'to_class_name', v_to_name);
end $$;

-- ------------------------------------------------------- 3) verify
select 'create_student counts active only' as check,
       case when position('btrim(s.display_name)' in pg_get_functiondef('public.teacher_create_student(uuid,text,text)'::regprocedure)) > 0 then '1' else '0' end as n
union all
select 'move_student counts active only',
       case when position('btrim(s.display_name)' in pg_get_functiondef('public.admin_move_student(uuid,uuid)'::regprocedure)) > 0 then '1' else '0' end
union all
select 'setting max_students_per_class', public.setting_int('max_students_per_class', 30)::text
union all
select 'active students now', count(*)::text from public.students
 where deleted_at is null and (coalesce(btrim(display_name), '') <> '' or last_seen is not null)
union all
select 'all students now', count(*)::text from public.students where deleted_at is null;

commit;

-- migration_v30_book_covers.sql
-- Book cover images: a public Storage bucket + a cover_url column on the book,
-- exposed to the game (curriculum_public) and to the admin curriculum editor.
-- Upload path in Storage: covers/<book_id>/<timestamp>.webp (written by the dashboard).
-- Run after migration_v29_active_students.sql.
begin;

-- ------------------------------------------------------- 1) column
alter table public.curriculum_books add column if not exists cover_url text;

-- ------------------------------------------------------- 2) bucket + policies
insert into storage.buckets (id, name, public)
values ('covers', 'covers', true)
on conflict (id) do update set public = true;

drop policy if exists covers_public_read on storage.objects;
create policy covers_public_read on storage.objects
  for select to anon, authenticated
  using (bucket_id = 'covers');

drop policy if exists covers_auth_insert on storage.objects;
create policy covers_auth_insert on storage.objects
  for insert to authenticated
  with check (bucket_id = 'covers');

drop policy if exists covers_auth_update on storage.objects;
create policy covers_auth_update on storage.objects
  for update to authenticated
  using (bucket_id = 'covers')
  with check (bucket_id = 'covers');

drop policy if exists covers_auth_delete on storage.objects;
create policy covers_auth_delete on storage.objects
  for delete to authenticated
  using (bucket_id = 'covers');

-- ------------------------------------------------------- 3) setter (admin only)
create or replace function public.admin_book_cover_set(p_book_id text, p_url text)
returns jsonb
language plpgsql security definer set search_path to 'public', 'pg_temp' as $$
declare
  v_id text := btrim(coalesce(p_book_id, ''));
  v_url text := nullif(btrim(coalesce(p_url, '')), '');
begin
  perform public.admin_guard();
  if not exists (select 1 from public.curriculum_books where id = v_id) then
    raise exception 'book_not_found' using errcode = 'P0002';
  end if;
  update public.curriculum_books set cover_url = v_url, updated_at = now() where id = v_id;
  return jsonb_build_object('ok', true, 'book_id', v_id, 'cover_url', v_url);
end $$;

revoke all on function public.admin_book_cover_set(text, text) from public, anon;
grant execute on function public.admin_book_cover_set(text, text) to authenticated;

-- ------------------------------------------------------- 4) game payload
CREATE OR REPLACE FUNCTION public.curriculum_public()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', t.id, 'name', t.name, 'sub', t.sub, 'icon', t.icon, 'sort', t.sort,
           'books', coalesce((
              select jsonb_agg(jsonb_build_object(
                       'id', b.id, 'name', b.name, 'sub', b.sub, 'icon', b.icon,
                       'note', b.note, 'is_ref', b.is_ref, 'sort', b.sort,
                       'cover_url', b.cover_url,
                       'docs', coalesce((
                          select jsonb_agg(l.doc_id order by l.position)
                            from public.curriculum_book_docs l
                            join public.docs d on d.slug = l.doc_id
                             and d.deleted_at is null and d.status = 'published' and d.review_state = 'approved'
                           where l.book_id = b.id), '[]'::jsonb))
                    order by b.sort, b.name)
               from public.curriculum_books b where b.tab_id = t.id and b.active), '[]'::jsonb))
         order by t.sort, t.name), '[]'::jsonb)
    from public.curriculum_tabs t
   where t.active;
$function$;

grant execute on function public.curriculum_public() to anon, authenticated;

-- ------------------------------------------------------- 5) admin editor payload
CREATE OR REPLACE FUNCTION public.admin_curriculum()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  perform public.admin_guard();
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', t.id, 'name', t.name, 'sub', t.sub, 'icon', t.icon,
             'sort', t.sort, 'active', t.active,
             'books', coalesce((
                select jsonb_agg(jsonb_build_object(
                         'id', b.id, 'tab', b.tab_id, 'name', b.name, 'sub', b.sub,
                         'icon', b.icon, 'note', b.note, 'is_ref', b.is_ref,
                         'sort', b.sort, 'active', b.active, 'cover_url', b.cover_url,
                         'docs', coalesce((
                            select jsonb_agg(jsonb_build_object(
                                     'slug', l.doc_id,
                                     'title', d.title,
                                     'exists', d.id is not null)
                                   order by l.position)
                              from public.curriculum_book_docs l
                              left join public.docs d on d.slug = l.doc_id and d.deleted_at is null
                             where l.book_id = b.id), '[]'::jsonb))
                       order by b.sort, b.name)
                from public.curriculum_books b where b.tab_id = t.id), '[]'::jsonb))
           order by t.sort, t.name)
      from public.curriculum_tabs t), '[]'::jsonb);
end $function$;

revoke all on function public.admin_curriculum() from public, anon;
grant execute on function public.admin_curriculum() to authenticated;

-- ------------------------------------------------------- 6) verify
select 'cover_url column' as check, count(*)::text as n
  from information_schema.columns
 where table_schema = 'public' and table_name = 'curriculum_books' and column_name = 'cover_url'
union all
select 'bucket covers', count(*)::text from storage.buckets where id = 'covers'
union all
select 'policies on covers', count(*)::text from pg_policies
 where schemaname = 'storage' and tablename = 'objects' and policyname like 'covers_%'
union all
select 'fn admin_book_cover_set', count(*)::text from pg_proc where proname = 'admin_book_cover_set'
union all
select 'curriculum_public has cover_url',
       case when position('cover_url' in pg_get_functiondef('public.curriculum_public()'::regprocedure)) > 0 then '1' else '0' end
union all
select 'admin_curriculum has cover_url',
       case when position('cover_url' in pg_get_functiondef('public.admin_curriculum()'::regprocedure)) > 0 then '1' else '0' end;

commit;

-- migration_v31_space_storage.sql
-- Include Storage usage in the admin space counter.
-- Until now admin_space_total() measured only Postgres rows; book covers live in the
-- Storage bucket "covers", which has its own 1 GB quota on the free plan.
-- This adds storage_bytes / storage_objects / storage_limit_bytes / storage_buckets
-- and total_used_bytes (database + storage). Still an ESTIMATE for the database part:
-- no indexes, no WAL, no shared curriculum tables.
-- Run after migration_v30_book_covers.sql.
begin;

create or replace function public.admin_space_total()
returns jsonb
language plpgsql stable security definer set search_path to 'public', 'pg_temp' as $$
declare
  v_db bigint;
  v_students bigint;
  v_attempts bigint;
  v_storage bigint := 0;
  v_objects bigint := 0;
  v_buckets jsonb := '[]'::jsonb;
begin
  perform public.admin_guard();
  select pg_database_size(current_database()) into v_db;
  select coalesce(sum(pg_column_size(s)), 0) into v_students
    from public.students s where s.deleted_at is null;
  select coalesce(sum(pg_column_size(a)), 0) into v_attempts from public.attempts a;
  begin
    select coalesce(sum(case when (o.metadata->>'size') ~ '^[0-9]+$'
                             then (o.metadata->>'size')::bigint else 0 end), 0),
           count(*)
      into v_storage, v_objects
      from storage.objects o
     where o.bucket_id = 'covers';
    select coalesce(jsonb_agg(jsonb_build_object('bucket', x.bucket_id, 'objects', x.n, 'bytes', x.b))
                    order by x.b desc, x.bucket_id), '[]'::jsonb)
      into v_buckets
      from (
        select o.bucket_id,
               count(*) as n,
               coalesce(sum(case when (o.metadata->>'size') ~ '^[0-9]+$'
                                 then (o.metadata->>'size')::bigint else 0 end), 0) as b
          from storage.objects o
         group by 1
      ) x;
  exception when insufficient_privilege then
    v_storage := 0;
    v_objects := 0;
    v_buckets := '[]'::jsonb;
  end;
  return jsonb_build_object(
    'db_bytes', v_db,
    'students_bytes', v_students,
    'attempts_bytes', v_attempts,
    'free_plan_db_limit_bytes', 524288000,
    'storage_bytes', v_storage,
    'storage_objects', v_objects,
    'storage_limit_bytes', 1073741824,
    'storage_buckets', v_buckets,
    'total_used_bytes', v_db + v_storage
  );
end $$;

revoke all on function public.admin_space_total() from public, anon;
grant execute on function public.admin_space_total() to authenticated;

select 'fn admin_space_total' as check, count(*)::text as n
  from pg_proc where proname = 'admin_space_total'
union all
select 'has storage_bytes',
       case when position('storage_bytes' in pg_get_functiondef('public.admin_space_total()'::regprocedure)) > 0
            then '1' else '0' end
union all
select 'exec (authenticated)',
       has_function_privilege('authenticated', 'public.admin_space_total()', 'execute')::text
union all
select 'covers bucket', count(*)::text from storage.buckets where id = 'covers'
union all
select 'cover objects', count(*)::text from storage.objects where bucket_id = 'covers';

commit;

-- migration_v32_solo_phase1.sql
-- Solo-levelling, phase 1: gate + daily mission + compensation mission + instant dungeon.
--
-- Governing rule: nothing here can block studying. Reading, review and teacher
-- homework stay open with no lock. Missions only move XP and the mission wallet
-- (gold). A missed daily never hides content; it opens a compensation mission.
--
-- Gold is NOT awarded in phase 1 (product decision): the game already has a
-- client-side city economy (res.gold) and two wallets in one game confuse the
-- student. missions.gold_reward and xp_events.gold stay in place, always 0,
-- until the city economy moves server-side. Nothing spends gold here.
--
-- XP is server-side only. It is never read from student_state (that jsonb is
-- client-controlled). Every XP/gold change is a row in xp_events, so it can be
-- audited and deleted.
--
-- All new tables carry deleted_at from the start, and every admin action that
-- creates data has a matching delete function.
-- Run after migration_v31_space_storage.sql.

begin;

-- ------------------------------------------------------------------ 1) curve
-- level L starts at 50*(L-1)^2 xp.  L2=50, L3=200, L4=450, L5=800, L10=4050 ...
create or replace function public.solo_level_for_xp(p_xp bigint)
returns integer language sql immutable as $$
  select greatest(1, (floor(sqrt(greatest(coalesce(p_xp, 0), 0)::numeric / 50))::int + 1));
$$;

create or replace function public.solo_xp_for_level(p_level integer)
returns bigint language sql immutable as $$
  select (50::bigint * greatest(coalesce(p_level, 1) - 1, 0)::bigint * greatest(coalesce(p_level, 1) - 1, 0)::bigint);
$$;

-- rank bands: 1-4 E, 5-9 D, 10-14 C, 15-19 B, 20-24 A, 25+ S
create or replace function public.solo_rank_for_level(p_level integer)
returns text language sql immutable as $$
  select case
    when coalesce(p_level, 1) >= 25 then 'S'
    when p_level >= 20 then 'A'
    when p_level >= 15 then 'B'
    when p_level >= 10 then 'C'
    when p_level >= 5  then 'D'
    else 'E' end;
$$;

-- ------------------------------------------------------------- 2) the tables
create table if not exists public.player_profiles (
  student_id uuid primary key references public.students(id) on delete cascade,
  xp bigint not null default 0,
  level integer not null default 1,
  rank text not null default 'E',
  streak_days integer not null default 0,
  best_streak integer not null default 0,
  last_daily_on date,
  gold bigint not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);

create table if not exists public.missions (
  id uuid primary key default gen_random_uuid(),
  slug text not null,
  title text not null,
  sub text,
  kind text not null,
  doc_ids text[] not null default '{}',
  target_correct integer not null default 5,
  time_limit_sec integer,
  xp_reward integer not null default 0,
  gold_reward integer not null default 0,
  level_min integer not null default 1,
  daily_cap integer not null default 1,
  enabled boolean not null default true,
  sort integer not null default 0,
  settings jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  constraint missions_kind_check check (kind in ('daily', 'compensation', 'dungeon', 'gate')),
  constraint missions_target_check check (target_correct >= 1)
);
create unique index if not exists missions_slug_uq
  on public.missions (slug) where deleted_at is null;

create table if not exists public.mission_runs (
  id uuid primary key default gen_random_uuid(),
  mission_id uuid not null references public.missions(id) on delete cascade,
  student_id uuid not null references public.students(id) on delete cascade,
  kind text not null default 'daily',
  status text not null default 'open',
  correct integer not null default 0,
  wrong integer not null default 0,
  started_at timestamptz not null default now(),
  ends_at timestamptz,
  finished_at timestamptz,
  xp_awarded integer not null default 0,
  gold_awarded integer not null default 0,
  comp_day date,
  meta jsonb not null default '{}'::jsonb,
  deleted_at timestamptz,
  constraint mission_runs_status_check check (status in ('open', 'passed', 'failed', 'expired', 'canceled'))
);
create index if not exists mission_runs_student_idx
  on public.mission_runs (student_id, started_at desc);
create index if not exists mission_runs_open_idx
  on public.mission_runs (student_id, status) where status = 'open';
create unique index if not exists mission_runs_comp_uq
  on public.mission_runs (student_id, mission_id, comp_day)
  where comp_day is not null and deleted_at is null;

create table if not exists public.daily_assignments (
  student_id uuid not null references public.students(id) on delete cascade,
  day date not null,
  mission_id uuid not null references public.missions(id) on delete cascade,
  status text not null default 'assigned',
  run_id uuid,
  xp_awarded integer not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  primary key (student_id, day),
  constraint daily_assignments_status_check check (status in ('assigned', 'passed', 'failed', 'compensated', 'expired'))
);

create table if not exists public.xp_events (
  id bigint generated always as identity primary key,
  student_id uuid not null references public.students(id) on delete cascade,
  kind text not null,
  xp integer not null default 0,
  gold integer not null default 0,
  ref_id uuid,
  note text,
  at timestamptz not null default now(),
  deleted_at timestamptz
);
create index if not exists xp_events_student_idx
  on public.xp_events (student_id, at desc);
create unique index if not exists xp_events_once_uq
  on public.xp_events (student_id, kind, ref_id)
  where ref_id is not null and deleted_at is null;

-- ------------------------------------------------------------------ 3) rls
alter table public.player_profiles enable row level security;
alter table public.missions enable row level security;
alter table public.mission_runs enable row level security;
alter table public.daily_assignments enable row level security;
alter table public.xp_events enable row level security;

-- -------------------------------------------------- 4) internal helpers
-- create the profile row on first touch; returns it
create or replace function public.solo_ensure_profile(p_student uuid)
returns public.player_profiles
language plpgsql security definer set search_path to 'public', 'pg_temp' as $$
declare
  p public.player_profiles;
begin
  select * into p from public.player_profiles where student_id = p_student;
  if p.student_id is null then
    insert into public.player_profiles (student_id) values (p_student) returning * into p;
  end if;
  return p;
end $$;

-- recompute level + rank from the ledger total (single source of truth)
create or replace function public.solo_recalc(p_student uuid)
returns public.player_profiles
language plpgsql security definer set search_path to 'public', 'pg_temp' as $$
declare
  v_xp bigint;
  v_gold bigint;
  v_lvl integer;
  p public.player_profiles;
begin
  perform public.solo_ensure_profile(p_student);
  select coalesce(sum(xp), 0), coalesce(sum(gold), 0)
    into v_xp, v_gold
    from public.xp_events
   where student_id = p_student and deleted_at is null;
  v_xp := greatest(v_xp, 0);
  v_lvl := public.solo_level_for_xp(v_xp);
  update public.player_profiles
     set xp = v_xp,
         gold = greatest(v_gold, 0),
         level = v_lvl,
         rank = public.solo_rank_for_level(v_lvl),
         updated_at = now()
   where student_id = p_student
   returning * into p;
  return p;
end $$;

-- today's mission for a student, created on demand (deterministic per day)
create or replace function public.solo_daily_row(p_student uuid, p_day date)
returns public.daily_assignments
language plpgsql security definer set search_path to 'public', 'pg_temp' as $$
declare
  d public.daily_assignments;
  v_mission uuid;
  v_n integer;
  v_off integer;
begin
  select * into d from public.daily_assignments
   where student_id = p_student and day = p_day;
  if d.student_id is not null then
    return d;
  end if;

  select count(*) into v_n from public.missions
   where kind = 'daily' and enabled and deleted_at is null;
  if v_n = 0 then
    return null;
  end if;
  v_off := (p_day - date '2026-01-01') % v_n;
  select m.id into v_mission
    from public.missions m
   where m.kind = 'daily' and m.enabled and m.deleted_at is null
   order by m.sort, m.slug
   offset v_off limit 1;
  if v_mission is null then
    return null;
  end if;

  insert into public.daily_assignments (student_id, day, mission_id)
  values (p_student, p_day, v_mission)
  on conflict (student_id, day) do nothing;

  select * into d from public.daily_assignments
   where student_id = p_student and day = p_day;
  return d;
end $$;

-- ------------------------------------------------- 5) student-facing RPCs
create or replace function public.solo_status(p_token text)
returns jsonb
language plpgsql security definer set search_path to 'public', 'pg_temp' as $$
declare
  st public.students;
  p public.player_profiles;
  d public.daily_assignments;
  v_m public.missions;
  v_next bigint;
  v_gates jsonb;
  v_dungeons jsonb;
  v_comp jsonb;
  v_today date := (now() at time zone 'Africa/Cairo')::date;
begin
  st := public.auth_student(p_token);
  p := public.solo_recalc(st.id);
  d := public.solo_daily_row(st.id, v_today);
  if d.mission_id is not null then
    select * into v_m from public.missions where id = d.mission_id;
  end if;
  v_next := public.solo_xp_for_level(p.level + 1);

  select coalesce(jsonb_agg(jsonb_build_object(
           'id', m.id, 'slug', m.slug, 'title', m.title, 'sub', m.sub,
           'target_correct', m.target_correct, 'time_limit_sec', m.time_limit_sec,
           'xp_reward', m.xp_reward, 'gold_reward', m.gold_reward,
           'level_min', m.level_min, 'doc_ids', m.doc_ids) order by m.sort, m.slug), '[]'::jsonb)
    into v_gates
    from public.missions m
   where m.kind = 'gate' and m.enabled and m.deleted_at is null
     and m.level_min <= p.level;

  select coalesce(jsonb_agg(jsonb_build_object(
           'id', m.id, 'slug', m.slug, 'title', m.title, 'sub', m.sub,
           'target_correct', m.target_correct, 'time_limit_sec', m.time_limit_sec,
           'xp_reward', m.xp_reward, 'gold_reward', m.gold_reward,
           'left_today', greatest(m.daily_cap - (
              select count(*) from public.mission_runs r
               where r.student_id = st.id and r.mission_id = m.id
                 and r.deleted_at is null
                 and r.started_at >= (v_today::timestamp at time zone 'Africa/Cairo')), 0)) order by m.sort, m.slug), '[]'::jsonb)
    into v_dungeons
    from public.missions m
   where m.kind = 'dungeon' and m.enabled and m.deleted_at is null
     and m.level_min <= p.level;

  select coalesce(jsonb_agg(jsonb_build_object('day', a.day, 'mission_id', a.mission_id, 'title', mm.title)), '[]'::jsonb)
    into v_comp
    from public.daily_assignments a
    join public.missions mm on mm.id = a.mission_id
   where a.student_id = st.id
     and a.day < v_today and a.day >= v_today - 3
     and a.status in ('assigned', 'failed', 'expired')
     and a.deleted_at is null
     and not exists (select 1 from public.mission_runs r
                      where r.student_id = st.id and r.comp_day = a.day and r.deleted_at is null);

  return jsonb_build_object(
    'ok', true,
    'profile', jsonb_build_object(
      'xp', p.xp, 'level', p.level, 'rank', p.rank,
      'streak_days', p.streak_days, 'best_streak', p.best_streak,
      'gold', p.gold, 'xp_next', v_next, 'last_daily_on', p.last_daily_on),
    'today', case when d.mission_id is null then null else jsonb_build_object(
      'day', d.day, 'status', d.status, 'mission_id', d.mission_id, 'title', v_m.title,
      'sub', v_m.sub, 'target_correct', v_m.target_correct, 'time_limit_sec', v_m.time_limit_sec,
      'xp_reward', v_m.xp_reward, 'gold_reward', v_m.gold_reward, 'doc_ids', v_m.doc_ids) end,
    'gates', v_gates,
    'dungeons', v_dungeons,
    'compensation', v_comp,
    'open_runs', coalesce((
      select jsonb_agg(jsonb_build_object('id', r.id, 'mission_id', r.mission_id, 'kind', r.kind,
                                          'ends_at', r.ends_at, 'correct', r.correct, 'wrong', r.wrong))
        from public.mission_runs r
       where r.student_id = st.id and r.status = 'open' and r.deleted_at is null), '[]'::jsonb)
  );
end $$;

-- start a run. p_day only for a compensation run.
create or replace function public.solo_start(p_token text, p_mission_id uuid, p_day date default null)
returns jsonb
language plpgsql security definer set search_path to 'public', 'pg_temp' as $$
declare
  st public.students;
  p public.player_profiles;
  m public.missions;
  d public.daily_assignments;
  r public.mission_runs;
  v_today date := (now() at time zone 'Africa/Cairo')::date;
  v_used integer;
  v_ends timestamptz;
begin
  st := public.auth_student(p_token);
  p := public.solo_recalc(st.id);
  select * into m from public.missions where id = p_mission_id and deleted_at is null;
  if m.id is null or not m.enabled then
    raise exception 'mission_not_found' using errcode = 'P0002';
  end if;
  if m.level_min > p.level then
    raise exception 'level_too_low' using errcode = '42501';
  end if;

  if p_day is not null then
    select * into d from public.daily_assignments
     where student_id = st.id and day = p_day and deleted_at is null;
    if d.student_id is null then
      raise exception 'no_missed_daily' using errcode = 'P0002';
    end if;
    if d.status not in ('assigned', 'failed', 'expired') then
      raise exception 'not_compensable' using errcode = '22023';
    end if;
    if exists (select 1 from public.mission_runs x
                where x.student_id = st.id and x.comp_day = p_day and x.deleted_at is null) then
      raise exception 'already_compensated' using errcode = '23505';
    end if;
  elsif m.kind = 'daily' then
    d := public.solo_daily_row(st.id, v_today);
    if d.mission_id is distinct from m.id then
      raise exception 'not_todays_mission' using errcode = '22023';
    end if;
    if d.status = 'passed' then
      raise exception 'daily_done' using errcode = '23505';
    end if;
  else
    select count(*) into v_used from public.mission_runs x
     where x.student_id = st.id and x.mission_id = m.id and x.deleted_at is null
       and x.started_at >= (v_today::timestamp at time zone 'Africa/Cairo');
    if v_used >= greatest(m.daily_cap, 0) then
      raise exception 'daily_cap_reached' using errcode = '23505';
    end if;
  end if;

  -- a mission with nothing to answer cannot start (clear message, not an empty run)
  if not exists (
       select 1 from public.questions q
         join public.docs d on d.id = q.doc_id
        where q.deleted_at is null and q.status = 'published'
          and (coalesce(array_length(m.doc_ids, 1), 0) = 0 or d.slug = any (m.doc_ids))) then
    raise exception 'no_questions' using errcode = 'P0002';
  end if;

  v_ends := case when m.time_limit_sec is null then null
                 else now() + make_interval(secs => m.time_limit_sec) end;

  insert into public.mission_runs (mission_id, student_id, kind, ends_at, comp_day)
  values (m.id, st.id, case when p_day is null then m.kind else 'compensation' end, v_ends, p_day)
  returning * into r;

  if p_day is null and m.kind = 'daily' then
    update public.daily_assignments set run_id = r.id, updated_at = now()
     where student_id = st.id and day = v_today;
  end if;

  return jsonb_build_object('ok', true, 'run_id', r.id, 'ends_at', r.ends_at,
    'target_correct', m.target_correct, 'time_limit_sec', m.time_limit_sec,
    'doc_ids', m.doc_ids, 'title', m.title);
end $$;

-- one answer inside a run. the server checks the answer itself.
create or replace function public.solo_answer(p_token text, p_run_id uuid, p_question_id uuid, p_choice integer, p_ms integer default null)
returns jsonb
language plpgsql security definer set search_path to 'public', 'pg_temp' as $$
declare
  st public.students;
  r public.mission_runs;
  m public.missions;
  q public.questions;
  v_slug text;
  v_ok boolean;
  v_ai integer;
  v_choices jsonb;
begin
  st := public.auth_student(p_token);
  select * into r from public.mission_runs
   where id = p_run_id and student_id = st.id and deleted_at is null;
  if r.id is null then
    raise exception 'run_not_found' using errcode = 'P0002';
  end if;
  if r.status <> 'open' then
    raise exception 'run_closed' using errcode = '22023';
  end if;
  if r.ends_at is not null and now() > r.ends_at then
    update public.mission_runs set status = 'expired', finished_at = now() where id = r.id;
    return jsonb_build_object('ok', false, 'status', 'expired', 'correct', r.correct, 'wrong', r.wrong);
  end if;

  select * into m from public.missions where id = r.mission_id;
  select qq.* into q from public.questions qq
   where qq.id = p_question_id and qq.deleted_at is null and qq.status = 'published';
  if q.id is null then
    raise exception 'question_not_found' using errcode = 'P0002';
  end if;
  select d.slug into v_slug from public.docs d where d.id = q.doc_id;
  if coalesce(array_length(m.doc_ids, 1), 0) > 0 and not (v_slug = any (m.doc_ids)) then
    raise exception 'question_not_in_mission' using errcode = '22023';
  end if;

  v_choices := coalesce(q.choices, '[]'::jsonb);
  v_ai := q.answer_index;
  v_ok := (v_ai is not null and p_choice = v_ai);

  insert into public.attempts (student_id, doc_id, question_id, ok, ms, client_id)
  values (st.id, coalesce(v_slug, ''), q.id::text, v_ok, p_ms,
          'solo:' || r.id::text || ':' || q.id::text)
  on conflict (student_id, client_id) do nothing;

  if found then
    insert into public.mastery (student_id, doc_id, attempts, correct, updated_at)
    values (st.id, coalesce(v_slug, ''), 1, case when v_ok then 1 else 0 end, now())
    on conflict (student_id, doc_id) do update
      set attempts = public.mastery.attempts + 1,
          correct = public.mastery.correct + case when v_ok then 1 else 0 end,
          updated_at = now();
    update public.mission_runs
       set correct = correct + case when v_ok then 1 else 0 end,
           wrong = wrong + case when v_ok then 0 else 1 end
     where id = r.id
     returning * into r;
  end if;

  return jsonb_build_object('ok', true, 'correct_answer', v_ok, 'answer_index', v_ai,
    'correct', r.correct, 'wrong', r.wrong, 'target_correct', m.target_correct);
end $$;

-- close a run: award xp/gold once, update level, streak, daily row
create or replace function public.solo_finish(p_token text, p_run_id uuid)
returns jsonb
language plpgsql security definer set search_path to 'public', 'pg_temp' as $$
declare
  st public.students;
  r public.mission_runs;
  m public.missions;
  p public.player_profiles;
  v_today date := (now() at time zone 'Africa/Cairo')::date;
  v_pass boolean;
  v_xp integer := 0;
  v_gold integer := 0;
  v_factor numeric := 1;
  v_pen integer := 0;
  v_next bigint;
begin
  st := public.auth_student(p_token);
  select * into r from public.mission_runs
   where id = p_run_id and student_id = st.id and deleted_at is null;
  if r.id is null then
    raise exception 'run_not_found' using errcode = 'P0002';
  end if;
  if r.status <> 'open' then
    raise exception 'run_closed' using errcode = '22023';
  end if;
  select * into m from public.missions where id = r.mission_id;

  v_pass := (r.correct >= m.target_correct)
            and (r.ends_at is null or now() <= r.ends_at);

  if v_pass then
    v_factor := case when r.kind = 'compensation'
                     then coalesce((m.settings->>'comp_factor')::numeric, 0.5)
                     else 1 end;
    v_xp := greatest(round(m.xp_reward * v_factor)::int, 0);
    -- phase 1: XP only. gold_reward is kept for later and never paid out.
    v_gold := 0;
  else
    -- failing never blocks study; the penalty is opt-in per mission, default 0
    v_pen := greatest(coalesce((m.settings->>'xp_penalty_on_fail')::int, 0), 0);
    v_xp := -v_pen;
    v_gold := 0;
  end if;

  update public.mission_runs
     set status = case when v_pass then 'passed' else 'failed' end,
         finished_at = now(),
         xp_awarded = v_xp,
         gold_awarded = v_gold
   where id = r.id
   returning * into r;

  if v_xp <> 0 or v_gold <> 0 then
    insert into public.xp_events (student_id, kind, xp, gold, ref_id, note)
    values (st.id, case when r.kind = 'compensation' then 'compensation'
                        when m.kind = 'gate' then 'gate'
                        when m.kind = 'dungeon' then 'dungeon'
                        else 'daily' end,
            v_xp, v_gold, r.id, m.slug)
    on conflict (student_id, kind, ref_id) where ref_id is not null and deleted_at is null
    do nothing;
  end if;

  if r.kind = 'daily' or r.kind = 'compensation' then
    update public.daily_assignments
       set status = case when v_pass and r.kind = 'daily' then 'passed'
                         when v_pass then 'compensated'
                         else 'failed' end,
           xp_awarded = v_xp,
           updated_at = now()
     where student_id = st.id and day = coalesce(r.comp_day, v_today);
  end if;

  p := public.solo_recalc(st.id);

  if v_pass and r.kind = 'daily' then
    update public.player_profiles
       set streak_days = case
             when last_daily_on = v_today then streak_days
             when last_daily_on = v_today - 1 then streak_days + 1
             else 1 end,
           best_streak = greatest(best_streak,
             case when last_daily_on = v_today then streak_days
                  when last_daily_on = v_today - 1 then streak_days + 1
                  else 1 end),
           last_daily_on = v_today,
           updated_at = now()
     where student_id = st.id
     returning * into p;
  end if;

  v_next := public.solo_xp_for_level(p.level + 1);
  return jsonb_build_object('ok', true, 'status', r.status, 'passed', v_pass,
    'correct', r.correct, 'wrong', r.wrong, 'target_correct', m.target_correct,
    'xp', v_xp, 'gold', v_gold,
    'profile', jsonb_build_object('xp', p.xp, 'level', p.level, 'rank', p.rank,
      'streak_days', p.streak_days, 'best_streak', p.best_streak, 'gold', p.gold, 'xp_next', v_next));
end $$;


-- questions for an open run: prompt + choices only, never answer_index
create or replace function public.solo_questions(p_token text, p_run_id uuid, p_limit integer default 20)
returns table (question_id uuid, doc_id text, prompt text, choices jsonb, ord integer)
language plpgsql security definer set search_path to 'public', 'pg_temp' as $$
#variable_conflict use_column
declare
  st public.students;
  r public.mission_runs;
  m public.missions;
begin
  st := public.auth_student(p_token);
  select * into r from public.mission_runs
   where id = p_run_id and student_id = st.id and deleted_at is null;
  if r.id is null then
    raise exception 'run_not_found' using errcode = 'P0002';
  end if;
  select * into m from public.missions where id = r.mission_id;
  return query
    select q.id, d.slug, q.prompt, coalesce(q.choices, '[]'::jsonb), q.order_index
      from public.questions q
      join public.docs d on d.id = q.doc_id
     where q.deleted_at is null and q.status = 'published'
       and (coalesce(array_length(m.doc_ids, 1), 0) = 0 or d.slug = any (m.doc_ids))
     order by q.order_index, q.id
     limit greatest(1, least(coalesce(p_limit, 20), 50));
end $$;

-- ------------------------------------------------ 6) admin: missions CRUD
create or replace function public.admin_missions_list()
returns table (id uuid, slug text, title text, sub text, kind text, doc_ids text[],
               target_correct integer, time_limit_sec integer, xp_reward integer,
               gold_reward integer, level_min integer, daily_cap integer,
               enabled boolean, sort integer, settings jsonb, runs bigint)
language plpgsql stable security definer set search_path to 'public', 'pg_temp' as $$
#variable_conflict use_column
begin
  perform public.admin_guard();
  return query
    select m.id, m.slug, m.title, m.sub, m.kind, m.doc_ids, m.target_correct,
           m.time_limit_sec, m.xp_reward, m.gold_reward, m.level_min, m.daily_cap,
           m.enabled, m.sort, m.settings,
           (select count(*) from public.mission_runs r
             where r.mission_id = m.id and r.deleted_at is null)::bigint
      from public.missions m
     where m.deleted_at is null
     order by m.kind, m.sort, m.slug;
end $$;

create or replace function public.admin_mission_save(
  p_id uuid, p_slug text, p_title text, p_sub text, p_kind text,
  p_doc_ids text[], p_target_correct integer, p_time_limit_sec integer,
  p_xp_reward integer, p_gold_reward integer, p_level_min integer,
  p_daily_cap integer, p_enabled boolean, p_sort integer, p_settings jsonb)
returns jsonb
language plpgsql security definer set search_path to 'public', 'pg_temp' as $$
declare
  v_id uuid := p_id;
  v_avail integer := 0;
begin
  perform public.admin_guard();
  if coalesce(btrim(p_slug), '') = '' or coalesce(btrim(p_title), '') = '' then
    raise exception 'slug_and_title_required' using errcode = '22023';
  end if;
  if p_kind not in ('daily', 'compensation', 'dungeon', 'gate') then
    raise exception 'bad_kind' using errcode = '22023';
  end if;
  -- a mission can never be passed if it asks for more correct answers than the
  -- documents it covers actually have. refuse the save instead of shipping a trap.
  if coalesce(array_length(p_doc_ids, 1), 0) > 0 then
    select count(*) into v_avail
      from public.questions q
      join public.docs d on d.id = q.doc_id
     where q.deleted_at is null and q.status = 'published'
       and d.slug = any (p_doc_ids);
    if greatest(coalesce(p_target_correct, 5), 1) > v_avail then
      raise exception 'target_exceeds_questions: the chosen documents have % published questions', v_avail
        using errcode = '22023';
    end if;
  end if;
  if v_id is null then
    insert into public.missions (slug, title, sub, kind, doc_ids, target_correct,
                                 time_limit_sec, xp_reward, gold_reward, level_min,
                                 daily_cap, enabled, sort, settings)
    values (btrim(p_slug), btrim(p_title), p_sub, p_kind, coalesce(p_doc_ids, '{}'),
            greatest(coalesce(p_target_correct, 5), 1), p_time_limit_sec,
            greatest(coalesce(p_xp_reward, 0), 0), 0,  -- gold stays 0 in phase 1
            greatest(coalesce(p_level_min, 1), 1), greatest(coalesce(p_daily_cap, 1), 0),
            coalesce(p_enabled, true), coalesce(p_sort, 0), coalesce(p_settings, '{}'::jsonb))
    returning id into v_id;
  else
    update public.missions
       set slug = btrim(p_slug), title = btrim(p_title), sub = p_sub, kind = p_kind,
           doc_ids = coalesce(p_doc_ids, '{}'),
           target_correct = greatest(coalesce(p_target_correct, 5), 1),
           time_limit_sec = p_time_limit_sec,
           xp_reward = greatest(coalesce(p_xp_reward, 0), 0),
           gold_reward = 0,  -- gold stays 0 in phase 1
           level_min = greatest(coalesce(p_level_min, 1), 1),
           daily_cap = greatest(coalesce(p_daily_cap, 1), 0),
           enabled = coalesce(p_enabled, true),
           sort = coalesce(p_sort, 0),
           settings = coalesce(p_settings, '{}'::jsonb),
           updated_at = now()
     where id = v_id and deleted_at is null;
    if not found then
      raise exception 'mission_not_found' using errcode = 'P0002';
    end if;
  end if;
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;

create or replace function public.admin_mission_delete(p_id uuid)
returns jsonb
language plpgsql security definer set search_path to 'public', 'pg_temp' as $$
declare
  v_n integer;
begin
  perform public.admin_guard();
  update public.missions set deleted_at = now(), updated_at = now(), enabled = false
   where id = p_id and deleted_at is null;
  get diagnostics v_n = row_count;
  if v_n = 0 then
    raise exception 'mission_not_found' using errcode = 'P0002';
  end if;
  return jsonb_build_object('ok', true, 'deleted', v_n);
end $$;

-- delete one student's run (and the xp it produced)
create or replace function public.admin_run_delete(p_id uuid)
returns jsonb
language plpgsql security definer set search_path to 'public', 'pg_temp' as $$
declare
  r public.mission_runs;
  v_n integer;
begin
  perform public.admin_guard();
  select * into r from public.mission_runs where id = p_id and deleted_at is null;
  if r.id is null then
    raise exception 'run_not_found' using errcode = 'P0002';
  end if;
  update public.xp_events set deleted_at = now() where ref_id = r.id and deleted_at is null;
  update public.mission_runs set deleted_at = now(), status = 'canceled' where id = r.id;
  update public.daily_assignments set status = 'assigned', run_id = null, updated_at = now()
   where student_id = r.student_id and day = coalesce(r.comp_day, r.started_at::date)
     and status in ('passed', 'failed', 'compensated');
  perform public.solo_recalc(r.student_id);
  return jsonb_build_object('ok', true, 'student_id', r.student_id);
end $$;

-- manual xp/gold adjustment (positive or negative)
create or replace function public.admin_solo_adjust(p_student_id uuid, p_xp integer, p_gold integer, p_note text)
returns jsonb
language plpgsql security definer set search_path to 'public', 'pg_temp' as $$
declare
  p public.player_profiles;
begin
  perform public.admin_guard();
  if not exists (select 1 from public.students where id = p_student_id and deleted_at is null) then
    raise exception 'student_not_found' using errcode = 'P0002';
  end if;
  insert into public.xp_events (student_id, kind, xp, gold, note)
  values (p_student_id, 'adjust', coalesce(p_xp, 0), coalesce(p_gold, 0), p_note);
  p := public.solo_recalc(p_student_id);
  return jsonb_build_object('ok', true, 'xp', p.xp, 'level', p.level, 'rank', p.rank, 'gold', p.gold);
end $$;

-- wipe a student's solo profile (ledger + runs + dailies), keep study data
create or replace function public.admin_solo_profile_delete(p_student_id uuid)
returns jsonb
language plpgsql security definer set search_path to 'public', 'pg_temp' as $$
declare
  v_runs integer;
  v_xp integer;
begin
  perform public.admin_guard();
  update public.xp_events set deleted_at = now() where student_id = p_student_id and deleted_at is null;
  get diagnostics v_xp = row_count;
  update public.mission_runs set deleted_at = now(), status = 'canceled'
   where student_id = p_student_id and deleted_at is null;
  get diagnostics v_runs = row_count;
  update public.daily_assignments set deleted_at = now() where student_id = p_student_id and deleted_at is null;
  update public.player_profiles set deleted_at = now(), xp = 0, level = 1, rank = 'E',
         streak_days = 0, best_streak = 0, last_daily_on = null, gold = 0, updated_at = now()
   where student_id = p_student_id;
  return jsonb_build_object('ok', true, 'runs_deleted', v_runs, 'xp_rows_deleted', v_xp);
end $$;

-- ------------------------------------------------------------- 7) grants
revoke all on function public.solo_level_for_xp(bigint) from public, anon;
revoke all on function public.solo_xp_for_level(integer) from public, anon;
revoke all on function public.solo_rank_for_level(integer) from public, anon;
grant execute on function public.solo_level_for_xp(bigint) to anon, authenticated;
grant execute on function public.solo_xp_for_level(integer) to anon, authenticated;
grant execute on function public.solo_rank_for_level(integer) to anon, authenticated;

revoke all on function public.solo_ensure_profile(uuid) from public, anon, authenticated;
revoke all on function public.solo_recalc(uuid) from public, anon, authenticated;
revoke all on function public.solo_daily_row(uuid, date) from public, anon, authenticated;

revoke all on function public.solo_status(text) from public;
revoke all on function public.solo_start(text, uuid, date) from public;
revoke all on function public.solo_answer(text, uuid, uuid, integer, integer) from public;
revoke all on function public.solo_finish(text, uuid) from public;
revoke all on function public.solo_questions(text, uuid, integer) from public;
grant execute on function public.solo_status(text) to anon, authenticated;
grant execute on function public.solo_start(text, uuid, date) to anon, authenticated;
grant execute on function public.solo_answer(text, uuid, uuid, integer, integer) to anon, authenticated;
grant execute on function public.solo_finish(text, uuid) to anon, authenticated;
grant execute on function public.solo_questions(text, uuid, integer) to anon, authenticated;

revoke all on function public.admin_missions_list() from public, anon;
revoke all on function public.admin_mission_save(uuid, text, text, text, text, text[], integer, integer, integer, integer, integer, integer, boolean, integer, jsonb) from public, anon;
revoke all on function public.admin_mission_delete(uuid) from public, anon;
revoke all on function public.admin_run_delete(uuid) from public, anon;
revoke all on function public.admin_solo_adjust(uuid, integer, integer, text) from public, anon;
revoke all on function public.admin_solo_profile_delete(uuid) from public, anon;
grant execute on function public.admin_missions_list() to authenticated;
grant execute on function public.admin_mission_save(uuid, text, text, text, text, text[], integer, integer, integer, integer, integer, integer, boolean, integer, jsonb) to authenticated;
grant execute on function public.admin_mission_delete(uuid) to authenticated;
grant execute on function public.admin_run_delete(uuid) to authenticated;
grant execute on function public.admin_solo_adjust(uuid, integer, integer, text) to authenticated;
grant execute on function public.admin_solo_profile_delete(uuid) to authenticated;


-- ------------------------------------------------- 9) starter missions
-- Empty doc_ids means "any published question", so these work before the
-- admin picks documents. Editing them from the panel overwrites these values.
insert into public.missions (slug, title, sub, kind, doc_ids, target_correct,
                             time_limit_sec, xp_reward, gold_reward, level_min,
                             daily_cap, enabled, sort, settings)
select v.slug, v.title, v.sub, v.kind, '{}'::text[], v.target_correct,
       v.time_limit_sec, v.xp_reward, v.gold_reward, v.level_min,
       v.daily_cap, true, v.sort, v.settings::jsonb
  from (values
    ('daily-review', 'مهمة اليوم', 'مراجعة سريعة', 'daily', 5, null::integer, 30, 0, 1, 1, 10, '{}'),
    ('daily-deep',   'مهمة اليوم', 'مراجعة موسّعة', 'daily', 10, null::integer, 60, 0, 1, 1, 20, '{}'),
    ('dungeon-quick','الزنزانة الفورية', '٣ دقايق ضد الوقت', 'dungeon', 8, 180, 40, 0, 1, 2, 30, '{}'),
    ('gate-e1',      'البوابة الأولى', 'تفتح من المستوى ٣', 'gate', 12, 300, 120, 0, 3, 1, 40, '{}')
  ) as v(slug, title, sub, kind, target_correct, time_limit_sec, xp_reward, gold_reward, level_min, daily_cap, sort, settings)
 where not exists (select 1 from public.missions m where m.slug = v.slug and m.deleted_at is null);

-- ------------------------------------------------------- 8) self checks
select 'table player_profiles' as check, count(*)::text as n
  from information_schema.tables where table_schema = 'public' and table_name = 'player_profiles'
union all
select 'table missions', count(*)::text from information_schema.tables
 where table_schema = 'public' and table_name = 'missions'
union all
select 'table mission_runs', count(*)::text from information_schema.tables
 where table_schema = 'public' and table_name = 'mission_runs'
union all
select 'table daily_assignments', count(*)::text from information_schema.tables
 where table_schema = 'public' and table_name = 'daily_assignments'
union all
select 'table xp_events', count(*)::text from information_schema.tables
 where table_schema = 'public' and table_name = 'xp_events'
union all
select 'fn solo_status', count(*)::text from pg_proc where proname = 'solo_status'
union all
select 'fn admin_mission_save', count(*)::text from pg_proc where proname = 'admin_mission_save'
union all
select 'level at 0 xp', public.solo_level_for_xp(0)::text
union all
select 'level at 450 xp', public.solo_level_for_xp(450)::text
union all
select 'rank at level 12', public.solo_rank_for_level(12)
union all
select 'missions now', count(*)::text from public.missions where deleted_at is null
union all
select 'seed daily', count(*)::text from public.missions where kind = 'daily' and deleted_at is null
union all
select 'seed dungeon', count(*)::text from public.missions where kind = 'dungeon' and deleted_at is null
union all
select 'seed gate', count(*)::text from public.missions where kind = 'gate' and deleted_at is null
union all
select 'gold rewards zero', count(*)::text from public.missions where coalesce(gold_reward, 0) <> 0
union all
select 'fn solo_questions', count(*)::text from pg_proc where proname = 'solo_questions'
union all
select 'published questions', count(*)::text from public.questions where deleted_at is null and status = 'published';

commit;
