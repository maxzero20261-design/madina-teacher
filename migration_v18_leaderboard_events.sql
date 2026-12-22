-- =====================================================================
-- migration_v18_leaderboard_events.sql
-- One file, run once in the Supabase SQL Editor.
--   1) class_leaderboard(p_token)  - top 10 in the student's own class
--   2) class_events table          - real class events only
--   3) class_event_log(...)        - internal writer
--   4) push_attempts(...)          - same as before + logs real events
--   5) class_events_feed(p_token)  - last 3 events in the student's class
--
-- Scoring (same source as student_me, server side only):
--   mastered = count(mastery rows where stamped)
--   correct  = count(attempts where ok)
--   points   = mastered*100 + correct*5
--   level    = 1 + floor(mastered/3)
-- Safe to re-run.
-- =====================================================================

begin;

-- ---------- 1) leaderboard ------------------------------------------------
create or replace function public.class_leaderboard(p_token text)
returns jsonb
language plpgsql
stable security definer
set search_path to 'public', 'pg_temp'
as $function$
declare
  st public.students;
  v_top jsonb;
  v_me jsonb;
begin
  st := public.auth_student(p_token);
  if st.class_id is null then
    return jsonb_build_object('ok', true, 'top', '[]'::jsonb, 'me', null);
  end if;

  with agg as (
    select s.id,
           coalesce(nullif(btrim(s.display_name), ''), 'طالب') as name,
           (select count(*) from public.mastery m where m.student_id = s.id and m.stamped) as mastered,
           (select count(*) from public.attempts a where a.student_id = s.id and a.ok) as correct
      from public.students s
     where s.class_id = st.class_id
       and s.deleted_at is null
  ), ranked as (
    select id, name, mastered, correct,
           (mastered * 100 + correct * 5)::bigint as points,
           (1 + floor(mastered / 3.0))::int as level,
           row_number() over (order by mastered desc, correct desc, name asc) as rnk
      from agg
  )
  select coalesce(jsonb_agg(jsonb_build_object('rank', rnk, 'name', name, 'points', points, 'level', level) order by rnk), '[]'::jsonb)
    into v_top
    from (select * from ranked order by rnk limit 10) t;

  select jsonb_build_object('rank', rnk, 'points', points)
    into v_me
    from ranked where id = st.id;

  return jsonb_build_object('ok', true, 'top', v_top, 'me', v_me);
end $function$;

grant execute on function public.class_leaderboard(text) to anon, authenticated;

-- ---------- 2) class_events ----------------------------------------------
create table if not exists public.class_events (
  id bigint generated always as identity primary key,
  class_id uuid not null references public.classes(id) on delete cascade,
  student_id uuid not null references public.students(id) on delete cascade,
  kind text not null check (kind in ('mastery', 'level')),
  payload jsonb not null default '{}'::jsonb,
  created_at timestamp with time zone not null default now()
);

create unique index if not exists class_events_once
  on public.class_events (student_id, kind, (coalesce(payload->>'doc', '')));
create index if not exists class_events_class_time
  on public.class_events (class_id, created_at desc);

alter table public.class_events enable row level security;
-- no policies on purpose: only the SECURITY DEFINER functions below touch it.

-- ---------- 3) internal writer -------------------------------------------
create or replace function public.class_event_log(p_student_id uuid, p_kind text, p_doc text)
returns void
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $function$
declare
  v_class uuid;
begin
  select class_id into v_class from public.students where id = p_student_id;
  if v_class is null then return; end if;
  insert into public.class_events (class_id, student_id, kind, payload)
  values (v_class, p_student_id, p_kind, jsonb_build_object('doc', coalesce(p_doc, '')))
  on conflict (student_id, kind, (coalesce(payload->>'doc', ''))) do nothing;
end $function$;

-- ---------- 4) push_attempts: unchanged behaviour + real events ----------
create or replace function public.push_attempts(p_token text, p_rows jsonb)
returns integer
language plpgsql
security definer
set search_path to 'public', 'extensions', 'pg_temp'
as $function$
declare
  st public.students;
  r jsonb;
  n integer := 0;
  v_doc text;
  v_q text;
  v_qtext text;
  v_ok boolean;
  v_ms integer;
  v_cid text;
  v_at timestamptz;
  v_stamped boolean;
  v_was boolean;
  v_now boolean;
  v_mastered bigint;
begin
  st := public.auth_student(p_token);
  if jsonb_typeof(p_rows) <> 'array' then
    raise exception 'bad_rows' using errcode = '22023';
  end if;

  for r in select * from jsonb_array_elements(p_rows) loop
    v_doc := left(coalesce(r->>'doc_id', ''), 64);
    if v_doc = '' then continue; end if;
    v_q     := left(coalesce(r->>'question_id', ''), 64);
    v_qtext := nullif(left(coalesce(r->>'q_text', ''), 200), '');
    v_ok    := coalesce((r->>'ok')::boolean, false);
    v_ms    := nullif(coalesce(r->>'ms', ''), '')::int;
    v_cid   := left(coalesce(r->>'client_id', ''), 80);
    v_stamped := coalesce((r->>'stamped')::boolean, false);
    if v_cid = '' then
      v_cid := v_doc || ':' || coalesce(v_q, '') || ':' || extract(epoch from now())::bigint::text;
    end if;

    v_at := least(greatest(coalesce(nullif(r->>'at', '')::timestamptz, now()), now() - interval '7 days'), now());

    select stamped into v_was from public.mastery where student_id = st.id and doc_id = v_doc;

    insert into public.attempts (student_id, doc_id, question_id, q_text, ok, ms, client_id, at)
    values (st.id, v_doc, nullif(v_q, ''), v_qtext, v_ok, v_ms, v_cid, v_at)
    on conflict (student_id, client_id) do nothing;

    if found then
      n := n + 1;
      insert into public.mastery (student_id, doc_id, stamped, attempts, correct, updated_at)
      values (st.id, v_doc, v_stamped, 1, case when v_ok then 1 else 0 end, now())
      on conflict (student_id, doc_id) do update
        set attempts   = public.mastery.attempts + 1,
            correct    = public.mastery.correct + case when v_ok then 1 else 0 end,
            stamped    = public.mastery.stamped or v_stamped,
            updated_at = now();

      select stamped into v_now from public.mastery where student_id = st.id and doc_id = v_doc;

      if coalesce(v_now, false) and not coalesce(v_was, false) then
        perform public.class_event_log(st.id, 'mastery', v_doc);
        select count(*) into v_mastered from public.mastery
         where student_id = st.id and stamped;
        if v_mastered > 0 and v_mastered % 3 = 0 then
          perform public.class_event_log(st.id, 'level', v_mastered::text);
        end if;
      end if;
    end if;
  end loop;

  update public.students set last_seen = now() where id = st.id;
  return n;
end $function$;

-- ---------- 5) feed ------------------------------------------------------
create or replace function public.class_events_feed(p_token text)
returns jsonb
language plpgsql
stable security definer
set search_path to 'public', 'pg_temp'
as $function$
declare
  st public.students;
  v_events jsonb;
begin
  st := public.auth_student(p_token);
  if st.class_id is null then
    return jsonb_build_object('ok', true, 'events', '[]'::jsonb);
  end if;

  select coalesce(jsonb_agg(e order by ord), '[]'::jsonb) into v_events
    from (
      select jsonb_build_object(
               'name', coalesce(nullif(btrim(s.display_name), ''), 'طالب'),
               'kind', ce.kind,
               'level', case when ce.kind = 'level' then nullif(ce.payload->>'doc', '')::int else null end,
               'at', ce.created_at
             ) as e,
             row_number() over (order by ce.created_at desc) as ord
        from public.class_events ce
        join public.students s on s.id = ce.student_id
       where ce.class_id = st.class_id
       order by ce.created_at desc
       limit 3
    ) t;

  return jsonb_build_object('ok', true, 'events', v_events);
end $function$;

grant execute on function public.class_events_feed(text) to anon, authenticated;

commit;

-- verification (read only)
select
  (select count(*) from information_schema.routines
     where routine_schema='public' and routine_name='class_leaderboard') as has_leaderboard,
  (select count(*) from information_schema.routines
     where routine_schema='public' and routine_name='class_events_feed') as has_feed,
  (select count(*) from information_schema.tables
     where table_schema='public' and table_name='class_events') as has_events_table;
