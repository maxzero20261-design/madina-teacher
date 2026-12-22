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
