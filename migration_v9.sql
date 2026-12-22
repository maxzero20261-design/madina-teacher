-- =====================================================================
-- مدينة العلم — ترقية ٩: تشديد الصلاحيات + دالة الدور للواجهة الموحّدة
-- =====================================================================

-- ١) دوال اختبار اتسيبت في القاعدة وبتتنفذ من anon — تتشال
drop function if exists public.__diag();
drop function if exists public.__v7_test();

-- ٢) دوال إدارية/مساعدة كانت مفتوحة لـanon
revoke execute on function public.admin_teachers_list() from anon;
revoke execute on function public.teacher_active_plan(uuid) from anon, authenticated;
revoke execute on function public.teacher_over_limit(uuid) from anon, authenticated;
revoke execute on function public.teacher_student_count(uuid) from anon, authenticated;
revoke execute on function public.mk_student_code() from anon, authenticated;
revoke execute on function public.student_public(public.students, public.classes) from anon, authenticated;

-- ٣) دالة الدور: الواجهة بتعرف بيها مين داخل (أدمن/معلم) قبل ما ترسم التنقل
create or replace function public.whoami()
returns jsonb language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  uid uuid := auth.uid();
  t public.teachers;
  em text;
begin
  if uid is null then
    raise exception 'not_signed_in' using errcode = '28000';
  end if;
  select * into t from public.teachers where user_id = uid;
  select email into em from auth.users where id = uid;
  return jsonb_build_object(
    'user_id', uid,
    'email', em,
    'admin', public.is_admin(),
    'teacher_uid', t.uid,
    'teacher_name', t.full_name,
    'teacher_disabled', coalesce(t.disabled, false),
    'has_teacher_row', t.user_id is not null
  );
end $$;
revoke all on function public.whoami() from public, anon;
grant execute on function public.whoami() to authenticated;

-- ٤) فحص: كل دالة اسمها admin_* لازم تتحقق من الدور جوه القاعدة
do $$
declare
  f record;
  missing text[] := '{}';
begin
  for f in
    select p.oid, p.proname
      from pg_proc p join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public' and p.prokind = 'f' and p.proname like 'admin\_%'
  loop
    if f.proname <> 'admin_guard' and f.proname <> 'admin_create_student'
       and pg_get_functiondef(f.oid) not ilike '%admin_guard%' then
      missing := missing || f.proname;
    end if;
  end loop;
  if array_length(missing, 1) is not null then
    raise exception 'admin functions without guard: %', array_to_string(missing, ', ');
  end if;
end $$;

select 'ok' as hardened;
