-- migration_v20_device_lock.sql
-- One student code = one device, permanently.
-- 1) student_login now refuses a second device instead of allowing it.
-- 2) teacher_release_device lets a teacher free the code for a new device.
-- Requires migration_v19_book_levels.sql + migration_v19b_teacher_guard_fix.sql (for teacher_guard).
begin;

-- ---------------------------------------------------------------- 1) login
create or replace function public.student_login(p_code text, p_device_id text default null)
 returns jsonb
 language plpgsql
 security definer
 set search_path to 'public', 'extensions', 'pg_temp'
as $function$
declare
  v_code text := public.norm_student_code(p_code);
  v_dev text := btrim(coalesce(p_device_id, ''));
  v_key text := 'code:' || public.norm_student_code(p_code);
  v_hash text;
  v_guard text;
  st public.students;
  c public.classes;
  v_token text;
begin
  if char_length(v_code) < 6 then
    return jsonb_build_object('ok', false, 'error', 'invalid_code');
  end if;
  if char_length(v_dev) < 8 then
    return jsonb_build_object('ok', false, 'error', 'device_required');
  end if;

  v_guard := public.rate_guard(v_key);
  if v_guard is not null then
    return jsonb_build_object('ok', false, 'error', v_guard);
  end if;

  select * into st from public.students
   where code_hash = public.token_hash(v_code) and deleted_at is null
   limit 1;
  if st.id is null then
    perform public.rate_record(v_key, false);
    return jsonb_build_object('ok', false, 'error', 'invalid_code');
  end if;
  perform public.rate_record(v_key, true);

  v_hash := public.token_hash(v_dev);

  if st.device_hash is null then
    update public.students
       set device_hash = v_hash, device_bound_at = now(), last_seen = now()
     where id = st.id
     returning * into st;
  elsif st.device_hash <> v_hash then
    insert into public.device_conflicts (student_id) values (st.id);
    update public.students set last_seen = now() where id = st.id;
    return jsonb_build_object('ok', false, 'error', 'device_taken');
  else
    update public.students set last_seen = now() where id = st.id;
  end if;

  select * into c from public.classes where id = st.class_id;
  v_token := encode(gen_random_bytes(24), 'hex');
  update public.students set token_hash = public.token_hash(v_token) where id = st.id;

  return jsonb_build_object('ok', true, 'token', v_token, 'student', public.student_public(st, c));
end $function$;

grant execute on function public.student_login(text, text) to anon, authenticated;

-- ---------------------------------------------------------------- 2) release
create or replace function public.teacher_release_device(p_student_id uuid)
 returns jsonb
 language plpgsql
 security definer
 set search_path to 'public', 'pg_temp'
as $function$
declare
  v_uid uuid := public.teacher_guard();
  v_ok boolean := false;
begin
  select true into v_ok
    from public.students s
    join public.classes c on c.id = s.class_id
   where s.id = p_student_id
     and s.deleted_at is null
     and (c.teacher_id = v_uid or public.is_admin());
  if not coalesce(v_ok, false) then
    raise exception 'not_your_student' using errcode = '42501';
  end if;

  update public.students
     set device_hash = null, device_bound_at = null
   where id = p_student_id;

  return jsonb_build_object('ok', true, 'student_id', p_student_id);
end $function$;

revoke all on function public.teacher_release_device(uuid) from public, anon;
grant execute on function public.teacher_release_device(uuid) to authenticated;

-- ---------------------------------------------------------------- 3) verify
select 'fn student_login' as check, count(*) as n from pg_proc where proname = 'student_login'
union all
select 'fn teacher_release_device', count(*) from pg_proc where proname = 'teacher_release_device'
union all
select 'students.device_hash', count(*) from information_schema.columns
 where table_schema = 'public' and table_name = 'students' and column_name = 'device_hash'
union all
select 'students.device_bound_at', count(*) from information_schema.columns
 where table_schema = 'public' and table_name = 'students' and column_name = 'device_bound_at'
union all
select 'students with device bound', count(*) from public.students where device_hash is not null and deleted_at is null;

commit;
