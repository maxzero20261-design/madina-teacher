-- migration_v37_fix_whoami.sql
-- إصلاح: whoami() كانت بتفشل بـ 400 (column reference "uid" is ambiguous)
-- السبب: الدالة بتعرّف متغير اسمه uid، وجدول teachers فيه عمود اسمه uid كمان،
-- فالسطر `where user_id = uid` بقى ملتبس. الحل: اسم المتغير بقى v_uid.
-- آمن: create or replace لدالة قراءة بس، مش بيلمس بيانات.

create or replace function public.whoami()
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $function$
declare
  v_uid uuid := auth.uid();
  t public.teachers;
  em text;
begin
  if v_uid is null then
    raise exception 'not_signed_in' using errcode = '28000';
  end if;
  select * into t from public.teachers where teachers.user_id = v_uid;
  select u.email into em from auth.users u where u.id = v_uid;
  return jsonb_build_object(
    'user_id', v_uid,
    'email', em,
    'admin', public.is_admin(),
    'teacher_uid', t.uid,
    'teacher_name', t.full_name,
    'teacher_disabled', coalesce(t.disabled, false),
    'has_teacher_row', t.user_id is not null
  );
end $function$;

revoke all on function public.whoami() from public;
grant execute on function public.whoami() to authenticated;
