-- =====================================================================
-- migration_v16: plan class limit (max_classes)
-- ---------------------------------------------------------------------
-- plans.max_classes is NULLABLE and NULL means NO LIMIT (not zero).
-- The dashboard gate only applies when a plan carries a number.
-- Safe to re-run.
-- =====================================================================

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
