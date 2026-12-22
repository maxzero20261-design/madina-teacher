-- =====================================================================
-- migration_v15: admin_overview ignores archived / soft-deleted rows
-- ---------------------------------------------------------------------
-- The overview counters counted rows that were already archived or
-- soft-deleted (e.g. an archived doc still showed up in docs_pending).
-- This replaces the function so every counter filters those out.
-- Run in Supabase SQL Editor. Safe to re-run.
-- =====================================================================

create or replace function public.admin_overview()
returns jsonb
language plpgsql
stable security definer
set search_path to 'public', 'pg_temp'
as $function$
declare out jsonb;
begin
  perform public.admin_guard();
  select jsonb_build_object(
    'schools', (select count(*) from public.schools where not archived and deleted_at is null),
    'teachers', (select count(*) from public.teachers where not disabled and deleted_at is null),
    'classes', (select count(*) from public.classes where not archived),
    'students', (select count(*) from public.students where deleted_at is null),
    'attempts', (select count(*) from public.attempts),
    'docs_pending', (select count(*) from public.docs where review_state = 'pending' and deleted_at is null),
    'questions_pending', (select count(*) from public.questions where review_state = 'pending' and deleted_at is null),
    'docs_published', (select count(*) from public.docs where status = 'published' and deleted_at is null),
    'weakest', coalesce((
       select jsonb_agg(x) from (
         select a.doc_id, a.question_id, count(*) as tries,
                round(100.0 * count(*) filter (where a.ok) / count(*)) as pct
           from public.attempts a
          where a.question_id is not null
          group by 1,2
         having count(*) >= 3
          order by pct asc, tries desc
          limit 10
       ) x), '[]'::jsonb)
  ) into out;
  return out;
end $function$;
