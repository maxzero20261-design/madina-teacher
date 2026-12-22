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
