-- migration_v20_device_lock.sql
-- One student code = one device, permanently.
--   1) student_login refuses a second device instead of allowing it.
--   2) student_transfer_device lets the student move the code to a new phone
--      by confirming the guardian phone number already saved on the student.
--      Limit: 3 attempts per student code per day.
--   3) teacher_release_device lets the teacher free the code by hand.
--   4) teacher_set_guardian_phone saves / corrects the guardian phone.
-- Uses the existing public.students.phone column as the guardian phone.
-- Requires migration_v19b_teacher_guard_fix.sql (teacher_guard) and is_admin().
begin;

-- ------------------------------------------------------- phone normalisation
create or replace function public.norm_phone(p_phone text)
 returns text
 language sql
 immutable
as $function$
  select case
    when d = '' then ''
    when left(d, 4) = '0020' then right(d, length(d) - 4)
    when left(d, 2) = '20' and length(d) >= 11 then right(d, length(d) - 2)
    when left(d, 1) = '0' then right(d, length(d) - 1)
    else d
  end
  from (
    select regexp_replace(coalesce(p_phone, ''), '[^0-9]', '', 'g') as d
  ) s;
$function$;

-- ------------------------------------------------------- transfer attempts log
create table if not exists public.device_transfer_attempts (
  id bigserial primary key,
  student_id uuid not null references public.students(id) on delete cascade,
  ok boolean not null default false,
  created_at timestamp with time zone not null default now()
);
create index if not exists device_transfer_attempts_student_idx
  on public.device_transfer_attempts (student_id, created_at desc);
alter table public.device_transfer_attempts enable row level security;
revoke all on public.device_transfer_attempts from anon, authenticated;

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
    return jsonb_build_object(
      'ok', false,
      'error', 'device_taken',
      'can_transfer', (public.norm_phone(st.phone) <> '')
    );
  else
    update public.students set last_seen = now() where id = st.id;
  end if;

  select * into c from public.classes where id = st.class_id;
  v_token := encode(gen_random_bytes(24), 'hex');
  update public.students set token_hash = public.token_hash(v_token) where id = st.id;

  return jsonb_build_object('ok', true, 'token', v_token, 'student', public.student_public(st, c));
end $function$;

grant execute on function public.student_login(text, text) to anon, authenticated;

-- --------------------------------------------------- 2) student moves device
create or replace function public.student_transfer_device(
  p_code text,
  p_phone text,
  p_device_id text default null
)
 returns jsonb
 language plpgsql
 security definer
 set search_path to 'public', 'extensions', 'pg_temp'
as $function$
declare
  v_code text := public.norm_student_code(p_code);
  v_dev text := btrim(coalesce(p_device_id, ''));
  v_tries int;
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

  select * into st from public.students
   where code_hash = public.token_hash(v_code) and deleted_at is null
   limit 1;
  if st.id is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_code');
  end if;

  if public.norm_phone(st.phone) = '' then
    return jsonb_build_object('ok', false, 'error', 'no_phone');
  end if;

  select count(*) into v_tries
    from public.device_transfer_attempts a
   where a.student_id = st.id and a.created_at > now() - interval '1 day';
  if v_tries >= 3 then
    return jsonb_build_object('ok', false, 'error', 'too_many_attempts');
  end if;

  if public.norm_phone(p_phone) = '' or public.norm_phone(p_phone) <> public.norm_phone(st.phone) then
    insert into public.device_transfer_attempts (student_id, ok) values (st.id, false);
    return jsonb_build_object('ok', false, 'error', 'phone_mismatch');
  end if;

  insert into public.device_transfer_attempts (student_id, ok) values (st.id, true);
  delete from public.device_conflicts where student_id = st.id;

  v_token := encode(gen_random_bytes(24), 'hex');
  update public.students
     set device_hash = public.token_hash(v_dev),
         device_bound_at = now(),
         last_seen = now(),
         token_hash = public.token_hash(v_token)
   where id = st.id
   returning * into st;

  select * into c from public.classes where id = st.class_id;
  return jsonb_build_object('ok', true, 'token', v_token, 'student', public.student_public(st, c));
end $function$;

grant execute on function public.student_transfer_device(text, text, text) to anon, authenticated;

-- ------------------------------------------------------- 3) teacher releases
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
  delete from public.device_conflicts where student_id = p_student_id;

  return jsonb_build_object('ok', true, 'student_id', p_student_id);
end $function$;

revoke all on function public.teacher_release_device(uuid) from public, anon;
grant execute on function public.teacher_release_device(uuid) to authenticated;

-- ------------------------------------------------ 4) teacher saves the phone
create or replace function public.teacher_set_guardian_phone(p_student_id uuid, p_phone text)
 returns jsonb
 language plpgsql
 security definer
 set search_path to 'public', 'pg_temp'
as $function$
declare
  v_uid uuid := public.teacher_guard();
  v_ok boolean := false;
  v_phone text := public.norm_phone(p_phone);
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

  if v_phone <> '' and char_length(v_phone) < 10 then
    raise exception 'bad_phone' using errcode = '22023';
  end if;

  update public.students set phone = nullif(v_phone, '') where id = p_student_id;
  return jsonb_build_object('ok', true, 'phone', v_phone);
end $function$;

revoke all on function public.teacher_set_guardian_phone(uuid, text) from public, anon;
grant execute on function public.teacher_set_guardian_phone(uuid, text) to authenticated;

-- ---------------------------------------------------------------- 5) verify
select 'fn student_login' as check, count(*) as n from pg_proc where proname = 'student_login'
union all
select 'fn student_transfer_device', count(*) from pg_proc where proname = 'student_transfer_device'
union all
select 'fn teacher_release_device', count(*) from pg_proc where proname = 'teacher_release_device'
union all
select 'fn teacher_set_guardian_phone', count(*) from pg_proc where proname = 'teacher_set_guardian_phone'
union all
select 'fn norm_phone', count(*) from pg_proc where proname = 'norm_phone'
union all
select 'table device_transfer_attempts', count(*) from information_schema.tables
 where table_schema = 'public' and table_name = 'device_transfer_attempts'
union all
select 'students.phone column', count(*) from information_schema.columns
 where table_schema = 'public' and table_name = 'students' and column_name = 'phone'
union all
select 'norm_phone tests ok', case when public.norm_phone('0100 123-4567') = public.norm_phone('+201001234567')
        and public.norm_phone('00201001234567') = public.norm_phone('01001234567') then 1 else 0 end;

commit;
