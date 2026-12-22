-- =====================================================================
-- مدينة العلم — ترقية ٥
--   ١) تصحيح تسجيل الطالب: الدخول بكود الفصل + الاسم فقط (الرقم للتواصل)
--   ٢) باقات المعلمين + الاشتراكات (بدون دفع إلكتروني)
--   ٣) تصحيح إملائي في عنوان وثيقة (المصادقية → المصداقية)
-- =====================================================================

-- ---------------------------- ١) تصحيح مسار الطالب ----------------------------
drop index if exists public.students_class_phone_uniq;
drop index if exists public.students_phone_idx;

do $$
begin
  begin
    create unique index if not exists students_class_name_uniq
      on public.students (class_id, lower(display_name)) where deleted_at is null;
  exception when others then
    raise notice 'students_class_name_uniq skipped: %', sqlerrm;
  end;
end $$;

-- الدخول/الاسترجاع: كود الفصل + الاسم. مفيش بحث بالرقم خالص.
drop function if exists public.student_login(text, text);
create or replace function public.student_login(p_code text, p_name text)
returns jsonb
language plpgsql security definer set search_path = public, extensions, pg_temp as $$
declare
  c public.classes;
  st public.students;
  v_name text := left(btrim(coalesce(p_name, '')), 40);
  v_token text;
begin
  if v_name = '' then
    raise exception 'need_name' using errcode = '22023';
  end if;
  select * into c from public.classes
   where code = public.norm_code(p_code) and not archived;
  if c.id is null then
    raise exception 'class_not_found' using errcode = 'P0002';
  end if;
  select * into st from public.students
   where class_id = c.id and deleted_at is null
     and lower(display_name) = lower(v_name)
   limit 1;
  if st.id is null then
    raise exception 'student_not_found' using errcode = 'P0002';
  end if;

  v_token := encode(gen_random_bytes(24), 'hex');
  update public.students
     set token_hash = public.token_hash(v_token), last_seen = now()
   where id = st.id
   returning * into st;

  return jsonb_build_object('ok', true, 'token', v_token,
                            'student', public.student_public(st, c));
end $$;
revoke all on function public.student_login(text, text) from public;
grant execute on function public.student_login(text, text) to anon, authenticated;

-- ---------------------------- ٢) الباقات ----------------------------
create table if not exists public.plans (
  id            uuid primary key default gen_random_uuid(),
  name          text not null,
  max_students  integer,
  price_egp     integer not null default 0 check (price_egp >= 0),
  duration_days integer not null default 30 check (duration_days between 1 and 3650),
  active        boolean not null default true,
  sort          integer not null default 0,
  created_at    timestamptz not null default now()
);
alter table public.plans enable row level security;
revoke all on public.plans from anon, authenticated;

create table if not exists public.teacher_subscriptions (
  id          uuid primary key default gen_random_uuid(),
  teacher_id  uuid not null references auth.users(id) on delete cascade,
  plan_id     uuid not null references public.plans(id),
  status      text not null default 'pending'
              check (status in ('pending','active','expired','cancelled')),
  starts_at   timestamptz,
  expires_at  timestamptz,
  amount_egp  integer not null default 0,
  payment_ref text,
  created_by  uuid references auth.users(id),
  created_at  timestamptz not null default now()
);
alter table public.teacher_subscriptions enable row level security;
revoke all on public.teacher_subscriptions from anon, authenticated;

create index if not exists subs_teacher_idx on public.teacher_subscriptions (teacher_id, created_at desc);
create index if not exists subs_status_idx on public.teacher_subscriptions (status);

-- القيم المبدئية (محمد يعدّلها من اللوحة بعدين)
insert into public.plans (name, max_students, price_egp, duration_days, active, sort)
select * from (values
  ('مجاني', 10, 0, 365, true, 1),
  ('أساسي', 50, 149, 30, true, 2),
  ('متقدم', 150, 299, 30, true, 3),
  ('غير محدود', null::integer, 599, 30, true, 4)
) as v(name, max_students, price_egp, duration_days, active, sort)
where not exists (select 1 from public.plans);

-- عدد طلاب المعلم
create or replace function public.teacher_student_count(p_teacher uuid)
returns integer language sql stable security definer set search_path = public, pg_temp as $$
  select count(*)::int
    from public.students s
    join public.classes c on c.id = s.class_id
   where c.teacher_id = p_teacher and s.deleted_at is null;
$$;

-- الباقة السارية للمعلم (بتتحدد من expires_at في السيرفر)
create or replace function public.teacher_active_plan(p_teacher uuid)
returns public.teacher_subscriptions
language sql stable security definer set search_path = public, pg_temp as $$
  select ts.* from public.teacher_subscriptions ts
   where ts.teacher_id = p_teacher and ts.status = 'active'
     and ts.expires_at is not null and ts.expires_at > now()
   order by ts.expires_at desc limit 1;
$$;

create or replace function public.teacher_over_limit(p_teacher uuid)
returns boolean language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  s public.teacher_subscriptions;
  p public.plans;
  n integer;
begin
  s := public.teacher_active_plan(p_teacher);
  if s.id is null then
    return false;
  end if;
  select * into p from public.plans where id = s.plan_id;
  if p.max_students is null then
    return false;
  end if;
  n := public.teacher_student_count(p_teacher);
  return n > p.max_students;
end $$;

create or replace function public.plans_list()
returns setof public.plans
language sql stable security definer set search_path = public, pg_temp as $$
  select * from public.plans where active order by sort, price_egp;
$$;

create or replace function public.teacher_my_plan()
returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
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
    'plan', jsonb_build_object('id', p.id, 'name', p.name, 'max_students', p.max_students,
                               'price_egp', p.price_egp, 'duration_days', p.duration_days),
    'starts_at', s.starts_at, 'expires_at', s.expires_at,
    'days_left', greatest(0, ceil(extract(epoch from (s.expires_at - now())) / 86400))::int,
    'students', n,
    'over_limit', p.max_students is not null and n > p.max_students,
    'pending', case when pend.id is null then null else
      jsonb_build_object('subscription_id', pend.id, 'plan_id', pend.plan_id, 'created_at', pend.created_at) end
  );
end $$;

create or replace function public.teacher_request_plan(p_plan_id uuid)
returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  uid uuid := auth.uid();
  p public.plans;
  s public.teacher_subscriptions;
begin
  if uid is null then
    raise exception 'not_signed_in' using errcode = '28000';
  end if;
  select * into p from public.plans where id = p_plan_id and active;
  if p.id is null then
    raise exception 'plan_not_found' using errcode = 'P0002';
  end if;
  insert into public.teacher_subscriptions (teacher_id, plan_id, status, amount_egp, created_by)
  values (uid, p.id, 'pending', p.price_egp, uid)
  returning * into s;
  return jsonb_build_object('ok', true, 'subscription_id', s.id, 'status', s.status, 'amount_egp', s.amount_egp);
end $$;

-- ---------------------------- ٣) دوال الأدمن ----------------------------
create or replace function public.admin_subscriptions_list()
returns table (
  subscription_id uuid, teacher_id uuid, teacher_name text, teacher_uid text,
  plan_name text, status text, amount_egp integer,
  starts_at timestamptz, expires_at timestamptz, days_left integer,
  students integer, max_students integer, created_at timestamptz
)
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform public.admin_guard();
  return query
    select ts.id, ts.teacher_id, t.full_name, t.uid,
           p.name, ts.status, ts.amount_egp,
           ts.starts_at, ts.expires_at,
           case when ts.expires_at is null then null
                else greatest(0, ceil(extract(epoch from (ts.expires_at - now())) / 86400))::int end,
           public.teacher_student_count(ts.teacher_id), p.max_students, ts.created_at
      from public.teacher_subscriptions ts
      left join public.teachers t on t.user_id = ts.teacher_id
      left join public.plans p on p.id = ts.plan_id
     order by ts.created_at desc;
end $$;

create or replace function public.admin_activate_subscription(p_sub_id uuid, p_days integer default null)
returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  uid uuid := public.admin_guard();
  s public.teacher_subscriptions;
  p public.plans;
  v_days integer;
begin
  select * into s from public.teacher_subscriptions where id = p_sub_id;
  if s.id is null then
    raise exception 'subscription_not_found' using errcode = 'P0002';
  end if;
  select * into p from public.plans where id = s.plan_id;
  v_days := coalesce(p_days, p.duration_days, 30);

  update public.teacher_subscriptions
     set status = 'active',
         starts_at = now(),
         expires_at = now() + make_interval(days => v_days),
         created_by = coalesce(created_by, uid)
   where id = p_sub_id
   returning * into s;

  -- أي اشتراك سابق شغّال لنفس المعلم بيتقفل
  update public.teacher_subscriptions
     set status = 'expired'
   where teacher_id = s.teacher_id and id <> s.id and status = 'active';

  return jsonb_build_object('ok', true, 'subscription_id', s.id, 'expires_at', s.expires_at);
end $$;

create or replace function public.admin_plan_save(
  p_id uuid, p_name text, p_max integer, p_price integer, p_days integer, p_active boolean, p_sort integer
) returns public.plans
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  pl public.plans;
begin
  perform public.admin_guard();
  if p_id is null then
    insert into public.plans (name, max_students, price_egp, duration_days, active, sort)
    values (p_name, p_max, coalesce(p_price, 0), coalesce(p_days, 30), coalesce(p_active, true), coalesce(p_sort, 0))
    returning * into pl;
  else
    update public.plans
       set name = coalesce(p_name, name),
           max_students = p_max,
           price_egp = coalesce(p_price, price_egp),
           duration_days = coalesce(p_days, duration_days),
           active = coalesce(p_active, active),
           sort = coalesce(p_sort, sort)
     where id = p_id
     returning * into pl;
    if pl.id is null then raise exception 'plan_not_found' using errcode = 'P0002'; end if;
  end if;
  return pl;
end $$;

-- ---------------------------- ٤) تصحيح إملائي معتمد ----------------------------
update public.docs
   set title = replace(title, 'المصادقية', 'المصداقية'), updated_at = now()
 where title like '%المصادقية%';

-- ---------------------------- الصلاحيات ----------------------------
revoke all on function public.plans_list() from public;
grant execute on function public.plans_list() to anon, authenticated;

revoke all on function public.teacher_my_plan() from public, anon;
grant execute on function public.teacher_my_plan() to authenticated;

revoke all on function public.teacher_request_plan(uuid) from public, anon;
grant execute on function public.teacher_request_plan(uuid) to authenticated;

revoke all on function public.admin_subscriptions_list() from public, anon;
grant execute on function public.admin_subscriptions_list() to authenticated;

revoke all on function public.admin_activate_subscription(uuid, integer) from public, anon;
grant execute on function public.admin_activate_subscription(uuid, integer) to authenticated;

revoke all on function public.admin_plan_save(uuid, text, integer, integer, integer, boolean, integer) from public, anon;
grant execute on function public.admin_plan_save(uuid, text, integer, integer, integer, boolean, integer) to authenticated;

-- ---------------------------- ٥) تسجيل الطالب: من غير قيد على الرقم + علامة over_limit ----------------------------
drop function if exists public.student_register(text, text, text);
create or replace function public.student_register(p_code text, p_name text, p_phone text default null)
returns jsonb
language plpgsql security definer set search_path = public, extensions, pg_temp as $$
declare
  c public.classes;
  st public.students;
  v_name text := left(btrim(coalesce(p_name, '')), 40);
  v_phone text := public.phone_digits(p_phone);
  v_token text;
  v_over boolean := false;
begin
  if char_length(v_name) < 2 then
    raise exception 'bad_name' using errcode = '22023';
  end if;
  if v_phone is not null and char_length(v_phone) < 8 then
    raise exception 'bad_phone' using errcode = '22023';
  end if;

  select * into c from public.classes
   where code = public.norm_code(p_code) and not archived;
  if c.id is null then
    raise exception 'class_not_found' using errcode = 'P0002';
  end if;

  if exists (select 1 from public.students
              where class_id = c.id and deleted_at is null
                and lower(display_name) = lower(v_name)) then
    raise exception 'name_taken' using errcode = '23505';
  end if;

  v_token := encode(gen_random_bytes(24), 'hex');
  insert into public.students (class_id, display_name, phone, token_hash, last_seen)
  values (c.id, v_name, v_phone, public.token_hash(v_token), now())
  returning * into st;

  v_over := public.teacher_over_limit(c.teacher_id);

  return jsonb_build_object(
    'ok', true,
    'token', v_token,
    'over_limit', v_over,
    'student', public.student_public(st, c)
  );
end $$;
revoke all on function public.student_register(text, text, text) from public;
grant execute on function public.student_register(text, text, text) to anon, authenticated;
