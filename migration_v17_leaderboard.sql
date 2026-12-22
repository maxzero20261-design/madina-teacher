-- =====================================================================
-- migration_v17_leaderboard.sql
-- Class leaderboard for the game (read-only, student token based).
--   POST /rest/v1/rpc/class_leaderboard  { "p_token": "<student token>" }
--   -> { ok, top:[{rank,name,points,level}], me:{rank,points}|null }
-- Rules: same class only, top 10, ordered by points desc.
-- Never returns the student code, phone, device or any identifier.
-- Safe to re-run.
-- =====================================================================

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
  -- raises bad_token (28000 -> HTTP 403) when the token is missing or wrong
  st := public.auth_student(p_token);

  if st.class_id is null then
    return jsonb_build_object('ok', true, 'top', '[]'::jsonb, 'me', null);
  end if;

  with scored as (
    select s.id,
           coalesce(nullif(btrim(s.display_name), ''), 'طالب') as name,
           -- points: first numeric value found in the saved state.
           -- The game currently stores the economy under res.gold, so that is
           -- the last fallback. Change this list once the game defines "points".
           coalesce(
             nullif(ss.state->>'points', '')::numeric,
             nullif(ss.state->>'score',  '')::numeric,
             nullif(ss.state->>'xp',     '')::numeric,
             nullif(ss.state->'res'->>'gold', '')::numeric,
             0
           )::bigint as points,
           coalesce(nullif(ss.state->>'level', '')::int, 1) as level
      from public.students s
      left join public.student_state ss on ss.student_id = s.id
     where s.class_id = st.class_id
       and s.deleted_at is null
  ), ranked as (
    select id, name, points, level,
           row_number() over (order by points desc, level desc, name asc) as rnk
      from scored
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
