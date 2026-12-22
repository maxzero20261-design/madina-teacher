-- =====================================================================
-- مدينة العلم — ترقية ١١: دمج تقدم الطالب + الخروج
--   student_sync_progress: بيدمج تقدم اللعبة مع اللي على السيرفر (مفيش مسح)
--   student_logout: بيبطّل التوكن
-- =====================================================================

create or replace function public.merge_progress(a jsonb, b jsonb)
returns jsonb language sql immutable set search_path = public, pg_temp as $$
  select case
    when a is null then b
    when b is null then a
    when jsonb_typeof(a) = 'object' and jsonb_typeof(b) = 'object' then (
      select coalesce(jsonb_object_agg(k, public.merge_progress(a -> k, b -> k)), '{}'::jsonb)
        from (select jsonb_object_keys(a) as k union select jsonb_object_keys(b) as k) ks
    )
    when jsonb_typeof(a) = 'number' and jsonb_typeof(b) = 'number' then
      case when (a #>> '{}')::numeric >= (b #>> '{}')::numeric then a else b end
    when jsonb_typeof(a) = 'boolean' and jsonb_typeof(b) = 'boolean' then
      case when (a #>> '{}')::boolean or (b #>> '{}')::boolean then 'true'::jsonb else 'false'::jsonb end
    when jsonb_typeof(a) = 'array' and jsonb_typeof(b) = 'array' then (
      select coalesce(jsonb_agg(distinct v), '[]'::jsonb)
        from (select jsonb_array_elements(a) as v union select jsonb_array_elements(b) as v) s
    )
    else b
  end
$$;
revoke all on function public.merge_progress(jsonb, jsonb) from public, anon, authenticated;

create or replace function public.student_sync_progress(p_token text, p_state jsonb)
returns jsonb
language plpgsql security definer set search_path = public, extensions, pg_temp as $$
declare
  st public.students;
  cur jsonb;
  merged jsonb;
  v_rev bigint;
begin
  st := public.auth_student(p_token);
  if p_state is null or jsonb_typeof(p_state) <> 'object' then
    raise exception 'bad_state' using errcode = '22023';
  end if;
  if octet_length(p_state::text) > 262144 then
    raise exception 'state_too_big' using errcode = '54000';
  end if;

  select state, rev into cur, v_rev
    from public.student_state where student_id = st.id for update;

  if cur is null then
    insert into public.student_state (student_id, state, rev)
    values (st.id, p_state, 1) returning rev into v_rev;
    merged := p_state;
  else
    merged := public.merge_progress(cur, p_state);
    if merged is distinct from cur then
      update public.student_state
         set state = merged, rev = v_rev + 1, updated_at = now()
       where student_id = st.id returning rev into v_rev;
    end if;
  end if;

  update public.students set last_seen = now() where id = st.id;
  return jsonb_build_object('ok', true, 'rev', v_rev, 'state', merged);
end $$;
revoke all on function public.student_sync_progress(text, jsonb) from public;
grant execute on function public.student_sync_progress(text, jsonb) to anon, authenticated;

create or replace function public.student_logout(p_token text)
returns jsonb
language plpgsql security definer set search_path = public, extensions, pg_temp as $$
declare
  st public.students;
begin
  st := public.auth_student(p_token);
  update public.students
     set token_hash = public.token_hash(encode(gen_random_bytes(24), 'hex'))
   where id = st.id;
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.student_logout(text) from public;
grant execute on function public.student_logout(text) to anon, authenticated;

select 'ok' as progress_sync;
