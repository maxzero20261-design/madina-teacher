-- =====================================================================
-- مدينة العلم — ترقية ٧٫١: إصلاح rate limit + عقد الأخطاء الجديد
--   (الملف ده بيستبدل rate_guard/rate_record/student_login/student_login_phone
--    اللي في migration_v7.sql — نفّذه بعد migration_v7.sql)
-- =====================================================================

drop function if exists public.rate_guard(text);
create or replace function public.rate_guard(p_key text)
returns text language plpgsql security definer set search_path = public, extensions, pg_temp as $$
declare
  v_key text := encode(digest(coalesce(p_key, ''), 'sha256'), 'hex');
  v_until timestamptz;
  v_fails int;
begin
  select until into v_until from public.login_locks where key_hash = v_key;
  if v_until is not null and v_until > now() then
    return 'too_many_attempts';
  end if;
  select count(*) into v_fails from public.login_attempts
   where key_hash = v_key and not ok and at > now() - interval '60 seconds';
  if v_fails >= 5 then
    insert into public.login_locks (key_hash, until, reason)
    values (v_key, now() + interval '15 minutes', 'rate')
    on conflict (key_hash) do update set until = excluded.until;
    return 'too_many_attempts';
  end if;
  return null;
end $$;

create or replace function public.rate_record(p_key text, p_ok boolean)
returns void language plpgsql security definer set search_path = public, extensions, pg_temp as $$
declare
  v_key text := encode(digest(coalesce(p_key, ''), 'sha256'), 'hex');
begin
  insert into public.login_attempts (key_hash, ok) values (v_key, p_ok);
  if p_ok then
    delete from public.login_locks where key_hash = v_key;
    delete from public.login_attempts where key_hash = v_key and not ok;
  end if;
end $$;
revoke all on function public.rate_guard(text) from public, anon, authenticated;
revoke all on function public.rate_record(text, boolean) from public, anon, authenticated;

drop function if exists public.student_login(text, text);
create or replace function public.student_login(p_code text, p_device_id text default null)
returns jsonb language plpgsql security definer set search_path = public, extensions, pg_temp as $$
declare
  v_code text := public.norm_student_code(p_code);
  v_key text := 'code:' || public.norm_student_code(p_code);
  v_guard text;
  st public.students; c public.classes; v_token text;
begin
  if char_length(v_code) < 6 then
    return jsonb_build_object('ok', false, 'error', 'invalid_code');
  end if;
  v_guard := public.rate_guard(v_key);
  if v_guard is not null then
    return jsonb_build_object('ok', false, 'error', v_guard);
  end if;
  select * into st from public.students
   where code_hash = public.token_hash(v_code) and deleted_at is null limit 1;
  if st.id is null then
    perform public.rate_record(v_key, false);
    return jsonb_build_object('ok', false, 'error', 'invalid_code');
  end if;
  perform public.rate_record(v_key, true);
  select * into c from public.classes where id = st.class_id;
  st := public.bind_device(st, p_device_id);
  v_token := encode(gen_random_bytes(24), 'hex');
  update public.students set token_hash = public.token_hash(v_token) where id = st.id;
  return jsonb_build_object('ok', true, 'token', v_token, 'student', public.student_public(st, c));
end $$;
revoke all on function public.student_login(text, text) from public;
grant execute on function public.student_login(text, text) to anon, authenticated;

drop function if exists public.student_login_phone(text, text);
create or replace function public.student_login_phone(p_phone text, p_device_id text default null)
returns jsonb language plpgsql security definer set search_path = public, extensions, pg_temp as $$
declare
  v_phone text := public.phone_digits(p_phone);
  v_key text := 'phone:' || public.phone_digits(p_phone);
  v_guard text; n int; st public.students; c public.classes; v_token text;
begin
  if v_phone is null or char_length(v_phone) < 8 then
    return jsonb_build_object('ok', false, 'error', 'invalid_code');
  end if;
  v_guard := public.rate_guard(v_key);
  if v_guard is not null then
    return jsonb_build_object('ok', false, 'error', v_guard);
  end if;
  select count(*) into n from public.students where phone = v_phone and deleted_at is null;
  if n = 0 then
    perform public.rate_record(v_key, false);
    return jsonb_build_object('ok', false, 'error', 'invalid_code');
  end if;
  if n > 1 then
    perform public.rate_record(v_key, false);
    return jsonb_build_object('ok', false, 'error', 'AMBIGUOUS_PHONE');
  end if;
  select * into st from public.students where phone = v_phone and deleted_at is null limit 1;
  perform public.rate_record(v_key, true);
  select * into c from public.classes where id = st.class_id;
  st := public.bind_device(st, p_device_id);
  v_token := encode(gen_random_bytes(24), 'hex');
  update public.students set token_hash = public.token_hash(v_token) where id = st.id;
  return jsonb_build_object('ok', true, 'token', v_token, 'student', public.student_public(st, c));
end $$;
revoke all on function public.student_login_phone(text, text) from public;
grant execute on function public.student_login_phone(text, text) to anon, authenticated;
