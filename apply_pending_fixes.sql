-- =====================================================================
-- apply_pending_fixes.sql
-- Runs in ONE go: dashboard SQL Editor -> paste -> Run.
-- Order: (1) overview counters, (2) plans.max_classes, (3) remove test rows.
-- Wrapped in a single transaction: if anything fails, nothing changes.
-- =====================================================================

begin;

-- ---------- (1) admin_overview: ignore archived / soft-deleted rows -------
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

-- ---------- (2) plans.max_classes (NULL = no limit) ----------------------
alter table public.plans add column if not exists max_classes integer;

-- NULL = unlimited, so no default value is set on purpose.
comment on column public.plans.max_classes is
  'Max number of classes a teacher may create on this plan. NULL = unlimited.';

CREATE OR REPLACE FUNCTION public.teacher_my_plan()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  uid uuid := auth.uid();
  s public.teacher_subscriptions;
  p public.plans;
  n integer;
  pend public.teacher_subscriptions;
begin
  if uid is null then
    raise exception 'not_signed_in' using errcode = '28000';
  end if;
  n := public.teacher_student_count(uid);
  s := public.teacher_active_plan(uid);
  select * into pend from public.teacher_subscriptions
   where teacher_id = uid and status = 'pending'
   order by created_at desc limit 1;
  if s.id is null then
    return jsonb_build_object(
      'ok', true, 'status', 'none', 'students', n, 'over_limit', false,
      'pending', case when pend.id is null then null else
        jsonb_build_object('subscription_id', pend.id, 'plan_id', pend.plan_id, 'created_at', pend.created_at) end
    );
  end if;
  select * into p from public.plans where id = s.plan_id;
  return jsonb_build_object(
    'ok', true, 'status', 'active',
    'subscription_id', s.id,
    'plan', jsonb_build_object('id', p.id, 'name', p.name, 'max_students', p.max_students, 'max_classes', p.max_classes,
                               'price_egp', p.price_egp, 'duration_days', p.duration_days),
    'starts_at', s.starts_at, 'expires_at', s.expires_at,
    'days_left', greatest(0, ceil(extract(epoch from (s.expires_at - now())) / 86400))::int,
    'students', n,
    'over_limit', p.max_students is not null and n > p.max_students,
    'pending', case when pend.id is null then null else
      jsonb_build_object('subscription_id', pend.id, 'plan_id', pend.plan_id, 'created_at', pend.created_at) end
  );
end $function$
;

grant execute on function public.teacher_my_plan() to authenticated;

-- ---------- (3) remove the archived test records -------------------------
-- test document (slug test-del-2026)
delete from public.questions where doc_id = '10b1fc3d-bffa-4abb-b5bc-1a86b4cc791f';
delete from public.docs      where id      = '10b1fc3d-bffa-4abb-b5bc-1a86b4cc791f';

-- test monster (slug test-del-monster)
delete from public.monsters  where id      = '2300406a-8cfd-41d6-a968-c7ad5749c6d4';

-- test school
delete from public.schools   where id      = 'a232c9c3-b654-4981-bc1e-0d945f39961e';

-- test teacher (TCH-A8D7A) and its auth account (tch-a8d7a@teachers.madina-ilm.app)
-- teachers.user_id has ON DELETE CASCADE from auth.users, but we delete
-- the teacher row explicitly first so the result is obvious.
delete from public.teachers where uid = 'TCH-A8D7A';
delete from auth.identities where user_id in (select id from auth.users where email = 'tch-a8d7a@teachers.madina-ilm.app');
delete from auth.users where email = 'tch-a8d7a@teachers.madina-ilm.app';

commit;

-- =====================================================================
-- Verification - read the numbers below after it finishes
-- =====================================================================
select
  (select count(*) from public.docs     where slug = 'test-del-2026')    as test_docs_left,
  (select count(*) from public.monsters where slug = 'test-del-monster') as test_monsters_left,
  (select count(*) from public.schools  where id   = 'a232c9c3-b654-4981-bc1e-0d945f39961e') as test_schools_left,
  (select count(*) from public.teachers where uid  = 'TCH-A8D7A')        as test_teachers_left,
  (select count(*) from auth.users      where email = 'tch-a8d7a@teachers.madina-ilm.app')   as test_auth_left,
  (select count(*) from information_schema.columns
     where table_schema='public' and table_name='plans' and column_name='max_classes') as max_classes_column,
  (select count(*) from public.docs where review_state='pending' and deleted_at is null) as docs_pending_now,
  (select count(*) from public.docs where review_state='pending') as docs_pending_old_way;
