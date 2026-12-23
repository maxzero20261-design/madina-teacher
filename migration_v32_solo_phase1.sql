-- migration_v32_solo_phase1.sql
-- Solo-levelling, phase 1: gate + daily mission + compensation mission + instant dungeon.
--
-- Governing rule: nothing here can block studying. Reading, review and teacher
-- homework stay open with no lock. Missions only move XP and the mission wallet
-- (gold). A missed daily never hides content; it opens a compensation mission.
--
-- Gold is NOT awarded in phase 1 (product decision): the game already has a
-- client-side city economy (res.gold) and two wallets in one game confuse the
-- student. missions.gold_reward and xp_events.gold stay in place, always 0,
-- until the city economy moves server-side. Nothing spends gold here.
--
-- XP is server-side only. It is never read from student_state (that jsonb is
-- client-controlled). Every XP/gold change is a row in xp_events, so it can be
-- audited and deleted.
--
-- All new tables carry deleted_at from the start, and every admin action that
-- creates data has a matching delete function.
-- Run after migration_v31_space_storage.sql.

begin;

-- ------------------------------------------------------------------ 1) curve
-- level L starts at 50*(L-1)^2 xp.  L2=50, L3=200, L4=450, L5=800, L10=4050 ...
create or replace function public.solo_level_for_xp(p_xp bigint)
returns integer language sql immutable as $$
  select greatest(1, (floor(sqrt(greatest(coalesce(p_xp, 0), 0)::numeric / 50))::int + 1));
$$;

create or replace function public.solo_xp_for_level(p_level integer)
returns bigint language sql immutable as $$
  select (50::bigint * greatest(coalesce(p_level, 1) - 1, 0)::bigint * greatest(coalesce(p_level, 1) - 1, 0)::bigint);
$$;

-- rank bands: 1-4 E, 5-9 D, 10-14 C, 15-19 B, 20-24 A, 25+ S
create or replace function public.solo_rank_for_level(p_level integer)
returns text language sql immutable as $$
  select case
    when coalesce(p_level, 1) >= 25 then 'S'
    when p_level >= 20 then 'A'
    when p_level >= 15 then 'B'
    when p_level >= 10 then 'C'
    when p_level >= 5  then 'D'
    else 'E' end;
$$;

-- ------------------------------------------------------------- 2) the tables
create table if not exists public.player_profiles (
  student_id uuid primary key references public.students(id) on delete cascade,
  xp bigint not null default 0,
  level integer not null default 1,
  rank text not null default 'E',
  streak_days integer not null default 0,
  best_streak integer not null default 0,
  last_daily_on date,
  gold bigint not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);

create table if not exists public.missions (
  id uuid primary key default gen_random_uuid(),
  slug text not null,
  title text not null,
  sub text,
  kind text not null,
  doc_ids text[] not null default '{}',
  target_correct integer not null default 5,
  time_limit_sec integer,
  xp_reward integer not null default 0,
  gold_reward integer not null default 0,
  level_min integer not null default 1,
  daily_cap integer not null default 1,
  enabled boolean not null default true,
  sort integer not null default 0,
  settings jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  constraint missions_kind_check check (kind in ('daily', 'compensation', 'dungeon', 'gate')),
  constraint missions_target_check check (target_correct >= 1)
);
create unique index if not exists missions_slug_uq
  on public.missions (slug) where deleted_at is null;

create table if not exists public.mission_runs (
  id uuid primary key default gen_random_uuid(),
  mission_id uuid not null references public.missions(id) on delete cascade,
  student_id uuid not null references public.students(id) on delete cascade,
  kind text not null default 'daily',
  status text not null default 'open',
  correct integer not null default 0,
  wrong integer not null default 0,
  started_at timestamptz not null default now(),
  ends_at timestamptz,
  finished_at timestamptz,
  xp_awarded integer not null default 0,
  gold_awarded integer not null default 0,
  comp_day date,
  meta jsonb not null default '{}'::jsonb,
  deleted_at timestamptz,
  constraint mission_runs_status_check check (status in ('open', 'passed', 'failed', 'expired', 'canceled'))
);
create index if not exists mission_runs_student_idx
  on public.mission_runs (student_id, started_at desc);
create index if not exists mission_runs_open_idx
  on public.mission_runs (student_id, status) where status = 'open';
create unique index if not exists mission_runs_comp_uq
  on public.mission_runs (student_id, mission_id, comp_day)
  where comp_day is not null and deleted_at is null;

create table if not exists public.daily_assignments (
  student_id uuid not null references public.students(id) on delete cascade,
  day date not null,
  mission_id uuid not null references public.missions(id) on delete cascade,
  status text not null default 'assigned',
  run_id uuid,
  xp_awarded integer not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  primary key (student_id, day),
  constraint daily_assignments_status_check check (status in ('assigned', 'passed', 'failed', 'compensated', 'expired'))
);

create table if not exists public.xp_events (
  id bigint generated always as identity primary key,
  student_id uuid not null references public.students(id) on delete cascade,
  kind text not null,
  xp integer not null default 0,
  gold integer not null default 0,
  ref_id uuid,
  note text,
  at timestamptz not null default now(),
  deleted_at timestamptz
);
create index if not exists xp_events_student_idx
  on public.xp_events (student_id, at desc);
create unique index if not exists xp_events_once_uq
  on public.xp_events (student_id, kind, ref_id)
  where ref_id is not null and deleted_at is null;

-- ------------------------------------------------------------------ 3) rls
alter table public.player_profiles enable row level security;
alter table public.missions enable row level security;
alter table public.mission_runs enable row level security;
alter table public.daily_assignments enable row level security;
alter table public.xp_events enable row level security;

-- -------------------------------------------------- 4) internal helpers
-- create the profile row on first touch; returns it
create or replace function public.solo_ensure_profile(p_student uuid)
returns public.player_profiles
language plpgsql security definer set search_path to 'public', 'pg_temp' as $$
declare
  p public.player_profiles;
begin
  select * into p from public.player_profiles where student_id = p_student;
  if p.student_id is null then
    insert into public.player_profiles (student_id) values (p_student) returning * into p;
  end if;
  return p;
end $$;

-- recompute level + rank from the ledger total (single source of truth)
create or replace function public.solo_recalc(p_student uuid)
returns public.player_profiles
language plpgsql security definer set search_path to 'public', 'pg_temp' as $$
declare
  v_xp bigint;
  v_gold bigint;
  v_lvl integer;
  p public.player_profiles;
begin
  perform public.solo_ensure_profile(p_student);
  select coalesce(sum(xp), 0), coalesce(sum(gold), 0)
    into v_xp, v_gold
    from public.xp_events
   where student_id = p_student and deleted_at is null;
  v_xp := greatest(v_xp, 0);
  v_lvl := public.solo_level_for_xp(v_xp);
  update public.player_profiles
     set xp = v_xp,
         gold = greatest(v_gold, 0),
         level = v_lvl,
         rank = public.solo_rank_for_level(v_lvl),
         updated_at = now()
   where student_id = p_student
   returning * into p;
  return p;
end $$;

-- today's mission for a student, created on demand (deterministic per day)
create or replace function public.solo_daily_row(p_student uuid, p_day date)
returns public.daily_assignments
language plpgsql security definer set search_path to 'public', 'pg_temp' as $$
declare
  d public.daily_assignments;
  v_mission uuid;
  v_n integer;
  v_off integer;
begin
  select * into d from public.daily_assignments
   where student_id = p_student and day = p_day;
  if d.student_id is not null then
    return d;
  end if;

  select count(*) into v_n from public.missions
   where kind = 'daily' and enabled and deleted_at is null;
  if v_n = 0 then
    return null;
  end if;
  v_off := (p_day - date '2026-01-01') % v_n;
  select m.id into v_mission
    from public.missions m
   where m.kind = 'daily' and m.enabled and m.deleted_at is null
   order by m.sort, m.slug
   offset v_off limit 1;
  if v_mission is null then
    return null;
  end if;

  insert into public.daily_assignments (student_id, day, mission_id)
  values (p_student, p_day, v_mission)
  on conflict (student_id, day) do nothing;

  select * into d from public.daily_assignments
   where student_id = p_student and day = p_day;
  return d;
end $$;

-- ------------------------------------------------- 5) student-facing RPCs
create or replace function public.solo_status(p_token text)
returns jsonb
language plpgsql security definer set search_path to 'public', 'pg_temp' as $$
declare
  st public.students;
  p public.player_profiles;
  d public.daily_assignments;
  v_m public.missions;
  v_next bigint;
  v_gates jsonb;
  v_dungeons jsonb;
  v_comp jsonb;
  v_today date := (now() at time zone 'Africa/Cairo')::date;
begin
  st := public.auth_student(p_token);
  p := public.solo_recalc(st.id);
  d := public.solo_daily_row(st.id, v_today);
  if d.mission_id is not null then
    select * into v_m from public.missions where id = d.mission_id;
  end if;
  v_next := public.solo_xp_for_level(p.level + 1);

  select coalesce(jsonb_agg(jsonb_build_object(
           'id', m.id, 'slug', m.slug, 'title', m.title, 'sub', m.sub,
           'target_correct', m.target_correct, 'time_limit_sec', m.time_limit_sec,
           'xp_reward', m.xp_reward, 'gold_reward', m.gold_reward,
           'level_min', m.level_min, 'doc_ids', m.doc_ids) order by m.sort, m.slug), '[]'::jsonb)
    into v_gates
    from public.missions m
   where m.kind = 'gate' and m.enabled and m.deleted_at is null
     and m.level_min <= p.level;

  select coalesce(jsonb_agg(jsonb_build_object(
           'id', m.id, 'slug', m.slug, 'title', m.title, 'sub', m.sub,
           'target_correct', m.target_correct, 'time_limit_sec', m.time_limit_sec,
           'xp_reward', m.xp_reward, 'gold_reward', m.gold_reward,
           'left_today', greatest(m.daily_cap - (
              select count(*) from public.mission_runs r
               where r.student_id = st.id and r.mission_id = m.id
                 and r.deleted_at is null
                 and r.started_at >= (v_today::timestamp at time zone 'Africa/Cairo')), 0)) order by m.sort, m.slug), '[]'::jsonb)
    into v_dungeons
    from public.missions m
   where m.kind = 'dungeon' and m.enabled and m.deleted_at is null
     and m.level_min <= p.level;

  select coalesce(jsonb_agg(jsonb_build_object('day', a.day, 'mission_id', a.mission_id, 'title', mm.title)), '[]'::jsonb)
    into v_comp
    from public.daily_assignments a
    join public.missions mm on mm.id = a.mission_id
   where a.student_id = st.id
     and a.day < v_today and a.day >= v_today - 3
     and a.status in ('assigned', 'failed', 'expired')
     and a.deleted_at is null
     and not exists (select 1 from public.mission_runs r
                      where r.student_id = st.id and r.comp_day = a.day and r.deleted_at is null);

  return jsonb_build_object(
    'ok', true,
    'profile', jsonb_build_object(
      'xp', p.xp, 'level', p.level, 'rank', p.rank,
      'streak_days', p.streak_days, 'best_streak', p.best_streak,
      'gold', p.gold, 'xp_next', v_next, 'last_daily_on', p.last_daily_on),
    'today', case when d.mission_id is null then null else jsonb_build_object(
      'day', d.day, 'status', d.status, 'mission_id', d.mission_id, 'title', v_m.title,
      'sub', v_m.sub, 'target_correct', v_m.target_correct, 'time_limit_sec', v_m.time_limit_sec,
      'xp_reward', v_m.xp_reward, 'gold_reward', v_m.gold_reward, 'doc_ids', v_m.doc_ids) end,
    'gates', v_gates,
    'dungeons', v_dungeons,
    'compensation', v_comp,
    'open_runs', coalesce((
      select jsonb_agg(jsonb_build_object('id', r.id, 'mission_id', r.mission_id, 'kind', r.kind,
                                          'ends_at', r.ends_at, 'correct', r.correct, 'wrong', r.wrong))
        from public.mission_runs r
       where r.student_id = st.id and r.status = 'open' and r.deleted_at is null), '[]'::jsonb)
  );
end $$;

-- start a run. p_day only for a compensation run.
create or replace function public.solo_start(p_token text, p_mission_id uuid, p_day date default null)
returns jsonb
language plpgsql security definer set search_path to 'public', 'pg_temp' as $$
declare
  st public.students;
  p public.player_profiles;
  m public.missions;
  d public.daily_assignments;
  r public.mission_runs;
  v_today date := (now() at time zone 'Africa/Cairo')::date;
  v_used integer;
  v_ends timestamptz;
begin
  st := public.auth_student(p_token);
  p := public.solo_recalc(st.id);
  select * into m from public.missions where id = p_mission_id and deleted_at is null;
  if m.id is null or not m.enabled then
    raise exception 'mission_not_found' using errcode = 'P0002';
  end if;
  if m.level_min > p.level then
    raise exception 'level_too_low' using errcode = '42501';
  end if;

  if p_day is not null then
    select * into d from public.daily_assignments
     where student_id = st.id and day = p_day and deleted_at is null;
    if d.student_id is null then
      raise exception 'no_missed_daily' using errcode = 'P0002';
    end if;
    if d.status not in ('assigned', 'failed', 'expired') then
      raise exception 'not_compensable' using errcode = '22023';
    end if;
    if exists (select 1 from public.mission_runs x
                where x.student_id = st.id and x.comp_day = p_day and x.deleted_at is null) then
      raise exception 'already_compensated' using errcode = '23505';
    end if;
  elsif m.kind = 'daily' then
    d := public.solo_daily_row(st.id, v_today);
    if d.mission_id is distinct from m.id then
      raise exception 'not_todays_mission' using errcode = '22023';
    end if;
    if d.status = 'passed' then
      raise exception 'daily_done' using errcode = '23505';
    end if;
  else
    select count(*) into v_used from public.mission_runs x
     where x.student_id = st.id and x.mission_id = m.id and x.deleted_at is null
       and x.started_at >= (v_today::timestamp at time zone 'Africa/Cairo');
    if v_used >= greatest(m.daily_cap, 0) then
      raise exception 'daily_cap_reached' using errcode = '23505';
    end if;
  end if;

  -- a mission with nothing to answer cannot start (clear message, not an empty run)
  if not exists (
       select 1 from public.questions q
         join public.docs d on d.id = q.doc_id
        where q.deleted_at is null and q.status = 'published'
          and (coalesce(array_length(m.doc_ids, 1), 0) = 0 or d.slug = any (m.doc_ids))) then
    raise exception 'no_questions' using errcode = 'P0002';
  end if;

  v_ends := case when m.time_limit_sec is null then null
                 else now() + make_interval(secs => m.time_limit_sec) end;

  insert into public.mission_runs (mission_id, student_id, kind, ends_at, comp_day)
  values (m.id, st.id, case when p_day is null then m.kind else 'compensation' end, v_ends, p_day)
  returning * into r;

  if p_day is null and m.kind = 'daily' then
    update public.daily_assignments set run_id = r.id, updated_at = now()
     where student_id = st.id and day = v_today;
  end if;

  return jsonb_build_object('ok', true, 'run_id', r.id, 'ends_at', r.ends_at,
    'target_correct', m.target_correct, 'time_limit_sec', m.time_limit_sec,
    'doc_ids', m.doc_ids, 'title', m.title);
end $$;

-- one answer inside a run. the server checks the answer itself.
create or replace function public.solo_answer(p_token text, p_run_id uuid, p_question_id uuid, p_choice integer, p_ms integer default null)
returns jsonb
language plpgsql security definer set search_path to 'public', 'pg_temp' as $$
declare
  st public.students;
  r public.mission_runs;
  m public.missions;
  q public.questions;
  v_slug text;
  v_ok boolean;
  v_ai integer;
  v_choices jsonb;
begin
  st := public.auth_student(p_token);
  select * into r from public.mission_runs
   where id = p_run_id and student_id = st.id and deleted_at is null;
  if r.id is null then
    raise exception 'run_not_found' using errcode = 'P0002';
  end if;
  if r.status <> 'open' then
    raise exception 'run_closed' using errcode = '22023';
  end if;
  if r.ends_at is not null and now() > r.ends_at then
    update public.mission_runs set status = 'expired', finished_at = now() where id = r.id;
    return jsonb_build_object('ok', false, 'status', 'expired', 'correct', r.correct, 'wrong', r.wrong);
  end if;

  select * into m from public.missions where id = r.mission_id;
  select qq.* into q from public.questions qq
   where qq.id = p_question_id and qq.deleted_at is null and qq.status = 'published';
  if q.id is null then
    raise exception 'question_not_found' using errcode = 'P0002';
  end if;
  select d.slug into v_slug from public.docs d where d.id = q.doc_id;
  if coalesce(array_length(m.doc_ids, 1), 0) > 0 and not (v_slug = any (m.doc_ids)) then
    raise exception 'question_not_in_mission' using errcode = '22023';
  end if;

  v_choices := coalesce(q.choices, '[]'::jsonb);
  v_ai := q.answer_index;
  v_ok := (v_ai is not null and p_choice = v_ai);

  insert into public.attempts (student_id, doc_id, question_id, ok, ms, client_id)
  values (st.id, coalesce(v_slug, ''), q.id::text, v_ok, p_ms,
          'solo:' || r.id::text || ':' || q.id::text)
  on conflict (student_id, client_id) do nothing;

  if found then
    insert into public.mastery (student_id, doc_id, attempts, correct, updated_at)
    values (st.id, coalesce(v_slug, ''), 1, case when v_ok then 1 else 0 end, now())
    on conflict (student_id, doc_id) do update
      set attempts = public.mastery.attempts + 1,
          correct = public.mastery.correct + case when v_ok then 1 else 0 end,
          updated_at = now();
    update public.mission_runs
       set correct = correct + case when v_ok then 1 else 0 end,
           wrong = wrong + case when v_ok then 0 else 1 end
     where id = r.id
     returning * into r;
  end if;

  return jsonb_build_object('ok', true, 'correct_answer', v_ok, 'answer_index', v_ai,
    'correct', r.correct, 'wrong', r.wrong, 'target_correct', m.target_correct);
end $$;

-- close a run: award xp/gold once, update level, streak, daily row
create or replace function public.solo_finish(p_token text, p_run_id uuid)
returns jsonb
language plpgsql security definer set search_path to 'public', 'pg_temp' as $$
declare
  st public.students;
  r public.mission_runs;
  m public.missions;
  p public.player_profiles;
  v_today date := (now() at time zone 'Africa/Cairo')::date;
  v_pass boolean;
  v_xp integer := 0;
  v_gold integer := 0;
  v_factor numeric := 1;
  v_pen integer := 0;
  v_next bigint;
begin
  st := public.auth_student(p_token);
  select * into r from public.mission_runs
   where id = p_run_id and student_id = st.id and deleted_at is null;
  if r.id is null then
    raise exception 'run_not_found' using errcode = 'P0002';
  end if;
  if r.status <> 'open' then
    raise exception 'run_closed' using errcode = '22023';
  end if;
  select * into m from public.missions where id = r.mission_id;

  v_pass := (r.correct >= m.target_correct)
            and (r.ends_at is null or now() <= r.ends_at);

  if v_pass then
    v_factor := case when r.kind = 'compensation'
                     then coalesce((m.settings->>'comp_factor')::numeric, 0.5)
                     else 1 end;
    v_xp := greatest(round(m.xp_reward * v_factor)::int, 0);
    -- phase 1: XP only. gold_reward is kept for later and never paid out.
    v_gold := 0;
  else
    -- failing never blocks study; the penalty is opt-in per mission, default 0
    v_pen := greatest(coalesce((m.settings->>'xp_penalty_on_fail')::int, 0), 0);
    v_xp := -v_pen;
    v_gold := 0;
  end if;

  update public.mission_runs
     set status = case when v_pass then 'passed' else 'failed' end,
         finished_at = now(),
         xp_awarded = v_xp,
         gold_awarded = v_gold
   where id = r.id
   returning * into r;

  if v_xp <> 0 or v_gold <> 0 then
    insert into public.xp_events (student_id, kind, xp, gold, ref_id, note)
    values (st.id, case when r.kind = 'compensation' then 'compensation'
                        when m.kind = 'gate' then 'gate'
                        when m.kind = 'dungeon' then 'dungeon'
                        else 'daily' end,
            v_xp, v_gold, r.id, m.slug)
    on conflict (student_id, kind, ref_id) where ref_id is not null and deleted_at is null
    do nothing;
  end if;

  if r.kind = 'daily' or r.kind = 'compensation' then
    update public.daily_assignments
       set status = case when v_pass and r.kind = 'daily' then 'passed'
                         when v_pass then 'compensated'
                         else 'failed' end,
           xp_awarded = v_xp,
           updated_at = now()
     where student_id = st.id and day = coalesce(r.comp_day, v_today);
  end if;

  p := public.solo_recalc(st.id);

  if v_pass and r.kind = 'daily' then
    update public.player_profiles
       set streak_days = case
             when last_daily_on = v_today then streak_days
             when last_daily_on = v_today - 1 then streak_days + 1
             else 1 end,
           best_streak = greatest(best_streak,
             case when last_daily_on = v_today then streak_days
                  when last_daily_on = v_today - 1 then streak_days + 1
                  else 1 end),
           last_daily_on = v_today,
           updated_at = now()
     where student_id = st.id
     returning * into p;
  end if;

  v_next := public.solo_xp_for_level(p.level + 1);
  return jsonb_build_object('ok', true, 'status', r.status, 'passed', v_pass,
    'correct', r.correct, 'wrong', r.wrong, 'target_correct', m.target_correct,
    'xp', v_xp, 'gold', v_gold,
    'profile', jsonb_build_object('xp', p.xp, 'level', p.level, 'rank', p.rank,
      'streak_days', p.streak_days, 'best_streak', p.best_streak, 'gold', p.gold, 'xp_next', v_next));
end $$;


-- questions for an open run: prompt + choices only, never answer_index
create or replace function public.solo_questions(p_token text, p_run_id uuid, p_limit integer default 20)
returns table (question_id uuid, doc_id text, prompt text, choices jsonb, ord integer)
language plpgsql security definer set search_path to 'public', 'pg_temp' as $$
#variable_conflict use_column
declare
  st public.students;
  r public.mission_runs;
  m public.missions;
begin
  st := public.auth_student(p_token);
  select * into r from public.mission_runs
   where id = p_run_id and student_id = st.id and deleted_at is null;
  if r.id is null then
    raise exception 'run_not_found' using errcode = 'P0002';
  end if;
  select * into m from public.missions where id = r.mission_id;
  return query
    select q.id, d.slug, q.prompt, coalesce(q.choices, '[]'::jsonb), q.order_index
      from public.questions q
      join public.docs d on d.id = q.doc_id
     where q.deleted_at is null and q.status = 'published'
       and (coalesce(array_length(m.doc_ids, 1), 0) = 0 or d.slug = any (m.doc_ids))
     order by q.order_index, q.id
     limit greatest(1, least(coalesce(p_limit, 20), 50));
end $$;

-- ------------------------------------------------ 6) admin: missions CRUD
create or replace function public.admin_missions_list()
returns table (id uuid, slug text, title text, sub text, kind text, doc_ids text[],
               target_correct integer, time_limit_sec integer, xp_reward integer,
               gold_reward integer, level_min integer, daily_cap integer,
               enabled boolean, sort integer, settings jsonb, runs bigint)
language plpgsql stable security definer set search_path to 'public', 'pg_temp' as $$
#variable_conflict use_column
begin
  perform public.admin_guard();
  return query
    select m.id, m.slug, m.title, m.sub, m.kind, m.doc_ids, m.target_correct,
           m.time_limit_sec, m.xp_reward, m.gold_reward, m.level_min, m.daily_cap,
           m.enabled, m.sort, m.settings,
           (select count(*) from public.mission_runs r
             where r.mission_id = m.id and r.deleted_at is null)::bigint
      from public.missions m
     where m.deleted_at is null
     order by m.kind, m.sort, m.slug;
end $$;

create or replace function public.admin_mission_save(
  p_id uuid, p_slug text, p_title text, p_sub text, p_kind text,
  p_doc_ids text[], p_target_correct integer, p_time_limit_sec integer,
  p_xp_reward integer, p_gold_reward integer, p_level_min integer,
  p_daily_cap integer, p_enabled boolean, p_sort integer, p_settings jsonb)
returns jsonb
language plpgsql security definer set search_path to 'public', 'pg_temp' as $$
declare
  v_id uuid := p_id;
  v_avail integer := 0;
begin
  perform public.admin_guard();
  if coalesce(btrim(p_slug), '') = '' or coalesce(btrim(p_title), '') = '' then
    raise exception 'slug_and_title_required' using errcode = '22023';
  end if;
  if p_kind not in ('daily', 'compensation', 'dungeon', 'gate') then
    raise exception 'bad_kind' using errcode = '22023';
  end if;
  -- a mission can never be passed if it asks for more correct answers than the
  -- documents it covers actually have. refuse the save instead of shipping a trap.
  if coalesce(array_length(p_doc_ids, 1), 0) > 0 then
    select count(*) into v_avail
      from public.questions q
      join public.docs d on d.id = q.doc_id
     where q.deleted_at is null and q.status = 'published'
       and d.slug = any (p_doc_ids);
    if greatest(coalesce(p_target_correct, 5), 1) > v_avail then
      raise exception 'target_exceeds_questions: the chosen documents have % published questions', v_avail
        using errcode = '22023';
    end if;
  end if;
  if v_id is null then
    insert into public.missions (slug, title, sub, kind, doc_ids, target_correct,
                                 time_limit_sec, xp_reward, gold_reward, level_min,
                                 daily_cap, enabled, sort, settings)
    values (btrim(p_slug), btrim(p_title), p_sub, p_kind, coalesce(p_doc_ids, '{}'),
            greatest(coalesce(p_target_correct, 5), 1), p_time_limit_sec,
            greatest(coalesce(p_xp_reward, 0), 0), 0,  -- gold stays 0 in phase 1
            greatest(coalesce(p_level_min, 1), 1), greatest(coalesce(p_daily_cap, 1), 0),
            coalesce(p_enabled, true), coalesce(p_sort, 0), coalesce(p_settings, '{}'::jsonb))
    returning id into v_id;
  else
    update public.missions
       set slug = btrim(p_slug), title = btrim(p_title), sub = p_sub, kind = p_kind,
           doc_ids = coalesce(p_doc_ids, '{}'),
           target_correct = greatest(coalesce(p_target_correct, 5), 1),
           time_limit_sec = p_time_limit_sec,
           xp_reward = greatest(coalesce(p_xp_reward, 0), 0),
           gold_reward = 0,  -- gold stays 0 in phase 1
           level_min = greatest(coalesce(p_level_min, 1), 1),
           daily_cap = greatest(coalesce(p_daily_cap, 1), 0),
           enabled = coalesce(p_enabled, true),
           sort = coalesce(p_sort, 0),
           settings = coalesce(p_settings, '{}'::jsonb),
           updated_at = now()
     where id = v_id and deleted_at is null;
    if not found then
      raise exception 'mission_not_found' using errcode = 'P0002';
    end if;
  end if;
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;

create or replace function public.admin_mission_delete(p_id uuid)
returns jsonb
language plpgsql security definer set search_path to 'public', 'pg_temp' as $$
declare
  v_n integer;
begin
  perform public.admin_guard();
  update public.missions set deleted_at = now(), updated_at = now(), enabled = false
   where id = p_id and deleted_at is null;
  get diagnostics v_n = row_count;
  if v_n = 0 then
    raise exception 'mission_not_found' using errcode = 'P0002';
  end if;
  return jsonb_build_object('ok', true, 'deleted', v_n);
end $$;

-- delete one student's run (and the xp it produced)
create or replace function public.admin_run_delete(p_id uuid)
returns jsonb
language plpgsql security definer set search_path to 'public', 'pg_temp' as $$
declare
  r public.mission_runs;
  v_n integer;
begin
  perform public.admin_guard();
  select * into r from public.mission_runs where id = p_id and deleted_at is null;
  if r.id is null then
    raise exception 'run_not_found' using errcode = 'P0002';
  end if;
  update public.xp_events set deleted_at = now() where ref_id = r.id and deleted_at is null;
  update public.mission_runs set deleted_at = now(), status = 'canceled' where id = r.id;
  update public.daily_assignments set status = 'assigned', run_id = null, updated_at = now()
   where student_id = r.student_id and day = coalesce(r.comp_day, r.started_at::date)
     and status in ('passed', 'failed', 'compensated');
  perform public.solo_recalc(r.student_id);
  return jsonb_build_object('ok', true, 'student_id', r.student_id);
end $$;

-- manual xp/gold adjustment (positive or negative)
create or replace function public.admin_solo_adjust(p_student_id uuid, p_xp integer, p_gold integer, p_note text)
returns jsonb
language plpgsql security definer set search_path to 'public', 'pg_temp' as $$
declare
  p public.player_profiles;
begin
  perform public.admin_guard();
  if not exists (select 1 from public.students where id = p_student_id and deleted_at is null) then
    raise exception 'student_not_found' using errcode = 'P0002';
  end if;
  insert into public.xp_events (student_id, kind, xp, gold, note)
  values (p_student_id, 'adjust', coalesce(p_xp, 0), coalesce(p_gold, 0), p_note);
  p := public.solo_recalc(p_student_id);
  return jsonb_build_object('ok', true, 'xp', p.xp, 'level', p.level, 'rank', p.rank, 'gold', p.gold);
end $$;

-- wipe a student's solo profile (ledger + runs + dailies), keep study data
create or replace function public.admin_solo_profile_delete(p_student_id uuid)
returns jsonb
language plpgsql security definer set search_path to 'public', 'pg_temp' as $$
declare
  v_runs integer;
  v_xp integer;
begin
  perform public.admin_guard();
  update public.xp_events set deleted_at = now() where student_id = p_student_id and deleted_at is null;
  get diagnostics v_xp = row_count;
  update public.mission_runs set deleted_at = now(), status = 'canceled'
   where student_id = p_student_id and deleted_at is null;
  get diagnostics v_runs = row_count;
  update public.daily_assignments set deleted_at = now() where student_id = p_student_id and deleted_at is null;
  update public.player_profiles set deleted_at = now(), xp = 0, level = 1, rank = 'E',
         streak_days = 0, best_streak = 0, last_daily_on = null, gold = 0, updated_at = now()
   where student_id = p_student_id;
  return jsonb_build_object('ok', true, 'runs_deleted', v_runs, 'xp_rows_deleted', v_xp);
end $$;

-- ------------------------------------------------------------- 7) grants
revoke all on function public.solo_level_for_xp(bigint) from public, anon;
revoke all on function public.solo_xp_for_level(integer) from public, anon;
revoke all on function public.solo_rank_for_level(integer) from public, anon;
grant execute on function public.solo_level_for_xp(bigint) to anon, authenticated;
grant execute on function public.solo_xp_for_level(integer) to anon, authenticated;
grant execute on function public.solo_rank_for_level(integer) to anon, authenticated;

revoke all on function public.solo_ensure_profile(uuid) from public, anon, authenticated;
revoke all on function public.solo_recalc(uuid) from public, anon, authenticated;
revoke all on function public.solo_daily_row(uuid, date) from public, anon, authenticated;

revoke all on function public.solo_status(text) from public;
revoke all on function public.solo_start(text, uuid, date) from public;
revoke all on function public.solo_answer(text, uuid, uuid, integer, integer) from public;
revoke all on function public.solo_finish(text, uuid) from public;
revoke all on function public.solo_questions(text, uuid, integer) from public;
grant execute on function public.solo_status(text) to anon, authenticated;
grant execute on function public.solo_start(text, uuid, date) to anon, authenticated;
grant execute on function public.solo_answer(text, uuid, uuid, integer, integer) to anon, authenticated;
grant execute on function public.solo_finish(text, uuid) to anon, authenticated;
grant execute on function public.solo_questions(text, uuid, integer) to anon, authenticated;

revoke all on function public.admin_missions_list() from public, anon;
revoke all on function public.admin_mission_save(uuid, text, text, text, text, text[], integer, integer, integer, integer, integer, integer, boolean, integer, jsonb) from public, anon;
revoke all on function public.admin_mission_delete(uuid) from public, anon;
revoke all on function public.admin_run_delete(uuid) from public, anon;
revoke all on function public.admin_solo_adjust(uuid, integer, integer, text) from public, anon;
revoke all on function public.admin_solo_profile_delete(uuid) from public, anon;
grant execute on function public.admin_missions_list() to authenticated;
grant execute on function public.admin_mission_save(uuid, text, text, text, text, text[], integer, integer, integer, integer, integer, integer, boolean, integer, jsonb) to authenticated;
grant execute on function public.admin_mission_delete(uuid) to authenticated;
grant execute on function public.admin_run_delete(uuid) to authenticated;
grant execute on function public.admin_solo_adjust(uuid, integer, integer, text) to authenticated;
grant execute on function public.admin_solo_profile_delete(uuid) to authenticated;


-- ------------------------------------------------- 9) starter missions
-- Empty doc_ids means "any published question", so these work before the
-- admin picks documents. Editing them from the panel overwrites these values.
insert into public.missions (slug, title, sub, kind, doc_ids, target_correct,
                             time_limit_sec, xp_reward, gold_reward, level_min,
                             daily_cap, enabled, sort, settings)
select v.slug, v.title, v.sub, v.kind, '{}'::text[], v.target_correct,
       v.time_limit_sec, v.xp_reward, v.gold_reward, v.level_min,
       v.daily_cap, true, v.sort, v.settings::jsonb
  from (values
    ('daily-review', 'مهمة اليوم', 'مراجعة سريعة', 'daily', 5, null::integer, 30, 0, 1, 1, 10, '{}'),
    ('daily-deep',   'مهمة اليوم', 'مراجعة موسّعة', 'daily', 10, null::integer, 60, 0, 1, 1, 20, '{}'),
    ('dungeon-quick','الزنزانة الفورية', '٣ دقايق ضد الوقت', 'dungeon', 8, 180, 40, 0, 1, 2, 30, '{}'),
    ('gate-e1',      'البوابة الأولى', 'تفتح من المستوى ٣', 'gate', 12, 300, 120, 0, 3, 1, 40, '{}')
  ) as v(slug, title, sub, kind, target_correct, time_limit_sec, xp_reward, gold_reward, level_min, daily_cap, sort, settings)
 where not exists (select 1 from public.missions m where m.slug = v.slug and m.deleted_at is null);

-- ------------------------------------------------------- 8) self checks
select 'table player_profiles' as check, count(*)::text as n
  from information_schema.tables where table_schema = 'public' and table_name = 'player_profiles'
union all
select 'table missions', count(*)::text from information_schema.tables
 where table_schema = 'public' and table_name = 'missions'
union all
select 'table mission_runs', count(*)::text from information_schema.tables
 where table_schema = 'public' and table_name = 'mission_runs'
union all
select 'table daily_assignments', count(*)::text from information_schema.tables
 where table_schema = 'public' and table_name = 'daily_assignments'
union all
select 'table xp_events', count(*)::text from information_schema.tables
 where table_schema = 'public' and table_name = 'xp_events'
union all
select 'fn solo_status', count(*)::text from pg_proc where proname = 'solo_status'
union all
select 'fn admin_mission_save', count(*)::text from pg_proc where proname = 'admin_mission_save'
union all
select 'level at 0 xp', public.solo_level_for_xp(0)::text
union all
select 'level at 450 xp', public.solo_level_for_xp(450)::text
union all
select 'rank at level 12', public.solo_rank_for_level(12)
union all
select 'missions now', count(*)::text from public.missions where deleted_at is null
union all
select 'seed daily', count(*)::text from public.missions where kind = 'daily' and deleted_at is null
union all
select 'seed dungeon', count(*)::text from public.missions where kind = 'dungeon' and deleted_at is null
union all
select 'seed gate', count(*)::text from public.missions where kind = 'gate' and deleted_at is null
union all
select 'gold rewards zero', count(*)::text from public.missions where coalesce(gold_reward, 0) <> 0
union all
select 'fn solo_questions', count(*)::text from pg_proc where proname = 'solo_questions'
union all
select 'published questions', count(*)::text from public.questions where deleted_at is null and status = 'published';

commit;
