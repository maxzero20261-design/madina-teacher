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
