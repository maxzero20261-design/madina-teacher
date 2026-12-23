-- =====================================================================
-- migration_v38_week_contest.sql
-- مسابقة الفصول الأسبوعية — مدينة العلم
-- ---------------------------------------------------------------------
-- ١) الأسبوع: من السبت ٠٠:٠٠ لخميس/جمعة ٢٣:٥٩:٥٩ بتوقيت القاهرة.
-- ٢) نقاط الفصل = مجموع الإجابات الصح في attempts خلال الأسبوع × ٥
--    (نفس وزن ليدربورد الفصل الموجود: ٥ لكل إجابة صح).
-- ٣) جدول واحد جديد: week_awards — سجل الجائزة ومنع التوزيع مرتين.
-- ٤) الذهب بيتحسب من الدفتر الموجود xp_events (kind='week_prize')،
--    ومفتاحه ref_id = md5(طالب + الأسبوع) فمستحيل يتصرف لنفس الطالب مرتين.
-- ٥) مبلغ الجائزة في game_config مفتاح 'contest' = {enabled, prize_gold}.
--    منفصل عن 'brand' عشان fallback التخصيص مايتكسرش. الافتراضي ٥٠ ذهب.
--
-- آمن يتنفذ أكتر من مرة (idempotent). مش بيمسح أي بيانات ومش بيلمس أي دالة قايمة.
-- =====================================================================
begin;

-- ---------------------------------------------------------------------
-- ١) سجل الجوائز
-- ---------------------------------------------------------------------
create table if not exists public.week_awards (
  week_start       date primary key,
  class_id         uuid not null,
  class_name       text not null,
  points           bigint not null default 0,
  gold_per_student integer not null default 0,
  students_paid    integer not null default 0,
  awarded_at       timestamptz not null default now(),
  awarded_by       uuid
);

alter table public.week_awards enable row level security;
revoke all on public.week_awards from anon, authenticated;

-- ---------------------------------------------------------------------
-- ٢) حدود الأسبوع (السبت → الجمعة) بتوقيت القاهرة
-- ---------------------------------------------------------------------
create or replace function public.week_bounds(p_at timestamptz default now())
returns table (week_start date, week_end date, starts_at timestamptz, ends_at timestamptz)
language sql
stable
set search_path to 'public', 'pg_temp'
as $function$
  with base as (
    select (coalesce(p_at, now()) at time zone 'Africa/Cairo')::date as d
  ), ws as (
    -- dow: الأحد ٠ … السبت ٦ — فبداية أسبوع السبت = (dow + 1) % 7 يوم لورا
    select (d - ((extract(dow from d)::int + 1) % 7)) as s from base
  )
  select s,
         (s + 6),
         (s::timestamp at time zone 'Africa/Cairo'),
         ((s + 7)::timestamp at time zone 'Africa/Cairo')
    from ws
$function$;

-- ---------------------------------------------------------------------
-- ٣) نقاط الفصول في مدى زمني (من attempts — مش من عدّاد في المتصفح)
-- ---------------------------------------------------------------------
create or replace function public.week_class_points(p_start timestamptz, p_end timestamptz)
returns table (class_id uuid, class_name text, class_code text, teacher_name text,
               points bigint, correct bigint, students bigint)
language sql
stable
security definer
set search_path to 'public', 'pg_temp'
as $function$
  with corr as (
    select s.class_id,
           count(*)                as correct,
           count(distinct s.id)    as students
      from public.attempts a
      join public.students s on s.id = a.student_id
     where a.ok
       and a.at >= p_start
       and a.at <  p_end
       and s.deleted_at is null
     group by s.class_id
  )
  select c.id,
         c.name,
         c.code,
         coalesce(t.full_name, ''),
         coalesce(corr.correct, 0) * 5,
         coalesce(corr.correct, 0),
         coalesce(corr.students, 0)
    from public.classes c
    left join corr on corr.class_id = c.id
    left join public.teachers t on t.user_id = c.teacher_id and t.deleted_at is null
   where coalesce(c.archived, false) = false
$function$;

-- ---------------------------------------------------------------------
-- ٤) إعدادات المسابقة (مفتاح contest في game_config)
-- ---------------------------------------------------------------------
create or replace function public.week_prize()
returns table (enabled boolean, prize_gold integer)
language plpgsql
stable
security definer
set search_path to 'public', 'pg_temp'
as $function$
declare
  v jsonb;
begin
  select gc.value into v from public.game_config gc where gc.key = 'contest';
  if v is null or jsonb_typeof(v) <> 'object' then
    return query select true, 50;
    return;
  end if;
  return query select
    coalesce((v->>'enabled')::boolean, true),
    least(greatest(coalesce((v->>'prize_gold')::int, 50), 0), 100000);
end $function$;

-- ---------------------------------------------------------------------
-- ٥) للطالب: ترتيب فصله + الفرق للي فوقه + ترتيب الفصول + الجائزة
-- ---------------------------------------------------------------------
create or replace function public.student_week_board(p_token text)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'public', 'pg_temp'
as $function$
declare
  st public.students;
  v_s date; v_e date; v_starts timestamptz; v_ends timestamptz;
  v_board jsonb;
  v_me jsonb;
  v_my_points bigint := 0;
  v_prize integer := 50;
  v_enabled boolean := true;
begin
  st := public.auth_student(p_token);

  select b.week_start, b.week_end, b.starts_at, b.ends_at
    into v_s, v_e, v_starts, v_ends
    from public.week_bounds(now()) b;

  select w.enabled, w.prize_gold into v_enabled, v_prize from public.week_prize() w;
  v_enabled := coalesce(v_enabled, true);
  v_prize   := coalesce(v_prize, 50);

  if not v_enabled then
    return jsonb_build_object('ok', true, 'enabled', false);
  end if;

  with pts as (
    select * from public.week_class_points(v_starts, v_ends)
  ), ranked as (
    select p.*, row_number() over (order by p.points desc, p.students desc, p.class_name asc) as rnk
      from pts p
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'rank', r.rnk,
           'class_name', r.class_name,
           'points', r.points,
           'students', r.students,
           'mine', (r.class_id = st.class_id)
         ) order by r.rnk), '[]'::jsonb)
    into v_board
    from (select * from ranked order by rnk limit 10) r;

  if st.class_id is not null then
    select count(*) * 5 into v_my_points
      from public.attempts a
     where a.student_id = st.id and a.ok
       and a.at >= v_starts and a.at < v_ends;

    with pts as (
      select * from public.week_class_points(v_starts, v_ends)
    ), ranked as (
      select p.*, row_number() over (order by p.points desc, p.students desc, p.class_name asc) as rnk
        from pts p
    )
    select jsonb_build_object(
             'class_name', r.class_name,
             'rank', r.rnk,
             'points', r.points,
             'students', r.students,
             'my_points', v_my_points,
             'above_name', a.class_name,
             'above_points', a.points,
             -- كام نقطة محتاج فعليًا عشان يعدّي اللي فوقه
             'gap', case when a.rnk is null then 0 else greatest(a.points - r.points + 1, 0) end
           )
      into v_me
      from ranked r
      left join ranked a on a.rnk = r.rnk - 1
     where r.class_id = st.class_id;
  end if;

  return jsonb_build_object(
    'ok', true,
    'enabled', true,
    'week', jsonb_build_object('start', v_s, 'end', v_e, 'open', true),
    'prize_gold', v_prize,
    'me', v_me,
    'board', v_board
  );
end $function$;

-- ---------------------------------------------------------------------
-- ٦) للمعلم: فصوله ومراكزها + أعلى ٥ فصول في المدرسة
-- ---------------------------------------------------------------------
create or replace function public.teacher_week_board()
returns jsonb
language plpgsql
stable
security definer
set search_path to 'public', 'pg_temp'
as $function$
declare
  v_uid uuid;
  v_s date; v_e date; v_starts timestamptz; v_ends timestamptz;
  v_mine jsonb;
  v_top jsonb;
  v_prize integer := 50;
  v_enabled boolean := true;
begin
  v_uid := public.teacher_guard();

  select b.week_start, b.week_end, b.starts_at, b.ends_at
    into v_s, v_e, v_starts, v_ends
    from public.week_bounds(now()) b;

  select w.enabled, w.prize_gold into v_enabled, v_prize from public.week_prize() w;

  with pts as (
    select * from public.week_class_points(v_starts, v_ends)
  ), ranked as (
    select p.*, row_number() over (order by p.points desc, p.students desc, p.class_name asc) as rnk
      from pts p
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'rank', r.rnk, 'class_name', r.class_name, 'points', r.points, 'students', r.students
         ) order by r.rnk), '[]'::jsonb)
    into v_mine
    from ranked r
    join public.classes c on c.id = r.class_id
   where c.teacher_id = v_uid;

  with pts as (
    select * from public.week_class_points(v_starts, v_ends)
  ), ranked as (
    select p.*, row_number() over (order by p.points desc, p.students desc, p.class_name asc) as rnk
      from pts p
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'rank', r.rnk, 'class_name', r.class_name, 'points', r.points, 'students', r.students
         ) order by r.rnk), '[]'::jsonb)
    into v_top
    from (select * from ranked order by rnk limit 5) r;

  return jsonb_build_object(
    'ok', true,
    'enabled', coalesce(v_enabled, true),
    'week', jsonb_build_object('start', v_s, 'end', v_e, 'open', true),
    'prize_gold', coalesce(v_prize, 50),
    'mine', v_mine,
    'top', v_top
  );
end $function$;

-- ---------------------------------------------------------------------
-- ٧) للأدمن: كل الفصول + الفايز + حالة التوزيع (أسبوع مفتوح أو مقفول)
-- ---------------------------------------------------------------------
create or replace function public.admin_week_board(p_week_start date default null)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'public', 'pg_temp'
as $function$
declare
  v_s date; v_e date; v_starts timestamptz; v_ends timestamptz;
  v_board jsonb;
  v_winner jsonb;
  v_award jsonb;
  v_prize integer := 50;
  v_enabled boolean := true;
  v_cur_s date;
begin
  perform public.admin_guard();

  select b.week_start into v_cur_s from public.week_bounds(now()) b;

  if p_week_start is null then
    v_s := v_cur_s;
  else
    select b.week_start into v_s
      from public.week_bounds((p_week_start::timestamp at time zone 'Africa/Cairo')) b;
  end if;

  select b.week_start, b.week_end, b.starts_at, b.ends_at
    into v_s, v_e, v_starts, v_ends
    from public.week_bounds((v_s::timestamp at time zone 'Africa/Cairo')) b;

  select w.enabled, w.prize_gold into v_enabled, v_prize from public.week_prize() w;
  v_enabled := coalesce(v_enabled, true);
  v_prize   := coalesce(v_prize, 50);

  with pts as (
    select * from public.week_class_points(v_starts, v_ends)
  ), ranked as (
    select p.*, row_number() over (order by p.points desc, p.students desc, p.class_name asc) as rnk
      from pts p
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'rank', r.rnk, 'class_id', r.class_id, 'class_name', r.class_name,
           'class_code', r.class_code, 'teacher_name', r.teacher_name,
           'points', r.points, 'correct', r.correct, 'students', r.students
         ) order by r.rnk), '[]'::jsonb)
    into v_board
    from ranked r;

  with pts as (
    select * from public.week_class_points(v_starts, v_ends)
  ), ranked as (
    select p.*, row_number() over (order by p.points desc, p.students desc, p.class_name asc) as rnk
      from pts p
  )
  select jsonb_build_object(
           'class_id', r.class_id,
           'class_name', r.class_name,
           'points', r.points,
           'students', r.students,
           'roster', (select count(*) from public.students s
                       where s.class_id = r.class_id and s.deleted_at is null),
           'total_gold', (select count(*) from public.students s
                           where s.class_id = r.class_id and s.deleted_at is null) * v_prize
         )
    into v_winner
    from ranked r
   where r.points > 0
   order by r.rnk
   limit 1;

  select to_jsonb(w) into v_award from public.week_awards w where w.week_start = v_s;

  return jsonb_build_object(
    'ok', true,
    'enabled', v_enabled,
    'prize_gold', v_prize,
    'week', jsonb_build_object(
      'start', v_s, 'end', v_e,
      'open', (v_ends > now()),
      'current_start', v_cur_s
    ),
    'winner', v_winner,
    'awarded', v_award,
    'board', v_board
  );
end $function$;

-- ---------------------------------------------------------------------
-- ٨) للأدمن: توزيع الجائزة على الفصل الفايز (أسبوع مقفول بس)
-- ---------------------------------------------------------------------
create or replace function public.admin_week_award(p_week_start date default null)
returns jsonb
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $function$
declare
  v_uid uuid;
  v_s date; v_e date; v_starts timestamptz; v_ends timestamptz;
  v_prize integer := 50;
  v_w record;
  v_aw public.week_awards;
  v_rows integer := 0;
  v_paid integer := 0;
  v_r record;
  v_r2 record;
  v_title text;
  v_body text;
begin
  v_uid := public.admin_guard();

  if p_week_start is null then
    select b.week_start - 7 into v_s from public.week_bounds(now()) b;
  else
    select b.week_start into v_s
      from public.week_bounds((p_week_start::timestamp at time zone 'Africa/Cairo')) b;
  end if;

  select b.week_start, b.week_end, b.starts_at, b.ends_at
    into v_s, v_e, v_starts, v_ends
    from public.week_bounds((v_s::timestamp at time zone 'Africa/Cairo')) b;

  -- الأسبوع الجاري مفتوح: مفيش توزيع
  if v_ends > now() then
    raise exception 'week_open' using errcode = '22023';
  end if;

  -- اتوزّع قبل كده؟
  select * into v_aw from public.week_awards w where w.week_start = v_s;
  if v_aw.week_start is not null then
    return jsonb_build_object('ok', true, 'duplicate', true, 'award', to_jsonb(v_aw));
  end if;

  select w.prize_gold into v_prize from public.week_prize() w;
  v_prize := coalesce(v_prize, 50);
  if v_prize <= 0 then
    raise exception 'no_prize' using errcode = '22023';
  end if;

  with pts as (
    select * from public.week_class_points(v_starts, v_ends)
  ), ranked as (
    select p.*, row_number() over (order by p.points desc, p.students desc, p.class_name asc) as rnk
      from pts p
  )
  select * into v_r from ranked r where r.points > 0 order by r.rnk limit 1;

  if v_r.class_id is null then
    raise exception 'no_points' using errcode = '22023';
  end if;

  insert into public.week_awards (week_start, class_id, class_name, points, gold_per_student, awarded_by)
  values (v_s, v_r.class_id, v_r.class_name, v_r.points, v_prize, v_uid)
  on conflict (week_start) do nothing;
  get diagnostics v_rows = row_count;
  if v_rows = 0 then
    select * into v_aw from public.week_awards w where w.week_start = v_s;
    return jsonb_build_object('ok', true, 'duplicate', true, 'award', to_jsonb(v_aw));
  end if;

  v_title := 'فصلك كسب مسابقة الأسبوع';
  v_body  := 'فصل ' || v_r.class_name || ' طلع الأول في أسبوع ' || to_char(v_s, 'YYYY-MM-DD') ||
             ' — اتضاف لك ' || v_prize || ' ذهب.';

  for v_r2 in
    select s.id from public.students s
     where s.class_id = v_r.class_id and s.deleted_at is null
  loop
    insert into public.xp_events (student_id, kind, xp, gold, ref_id, note)
    values (v_r2.id, 'week_prize', 0, v_prize,
            md5(v_r2.id::text || ':week_prize:' || v_s::text)::uuid,
            'week ' || v_s::text)
    on conflict (student_id, kind, ref_id) where ref_id is not null and deleted_at is null
    do nothing;
    get diagnostics v_rows = row_count;
    if v_rows > 0 then
      v_paid := v_paid + 1;
      perform public.solo_recalc(v_r2.id);
      perform public.notify_push('student', null, 'week_prize', v_title, v_body,
                                 'week_award', null, 'week_prize:' || v_s::text || ':' || v_r2.id::text, v_r2.id);
    end if;
  end loop;

  update public.week_awards set students_paid = v_paid where week_start = v_s;

  -- إشعار معلم الفصل
  begin
    perform public.notify_push('teacher',
      (select c.teacher_id from public.classes c where c.id = v_r.class_id),
      'week_prize', 'فصلك كسب مسابقة الأسبوع',
      'فصل ' || v_r.class_name || ' طلع الأول بـ' || v_r.points || ' نقطة — اتوزّع ' ||
      v_paid * v_prize || ' ذهب على ' || v_paid || ' طالب.',
      'week_award', null, 'week_prize_teacher:' || v_s::text || ':' || v_r.class_id::text, null);
  exception when others then null;
  end;

  return jsonb_build_object(
    'ok', true,
    'duplicate', false,
    'award', jsonb_build_object(
      'week_start', v_s, 'class_id', v_r.class_id, 'class_name', v_r.class_name,
      'points', v_r.points, 'gold_per_student', v_prize,
      'students_paid', v_paid, 'total_gold', v_paid * v_prize
    )
  );
end $function$;

-- ---------------------------------------------------------------------
-- ٩) الصلاحيات
-- ---------------------------------------------------------------------
revoke all on function public.week_bounds(timestamptz) from public, anon, authenticated;
revoke all on function public.week_class_points(timestamptz, timestamptz) from public, anon, authenticated;
revoke all on function public.week_prize() from public, anon, authenticated;

revoke all on function public.student_week_board(text) from public;
grant execute on function public.student_week_board(text) to anon, authenticated;

revoke all on function public.teacher_week_board() from public, anon;
grant execute on function public.teacher_week_board() to authenticated;

revoke all on function public.admin_week_board(date) from public, anon;
grant execute on function public.admin_week_board(date) to authenticated;

revoke all on function public.admin_week_award(date) from public, anon;
grant execute on function public.admin_week_award(date) to authenticated;

notify pgrst, 'reload schema';

commit;
