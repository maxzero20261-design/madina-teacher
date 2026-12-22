-- =====================================================================
-- مدينة العلم — ترقية ٦ (الشكل النهائي لتسجيل الطالب)
--   الدخول: كود الفصل + الاسم، أو رقم التليفون المسجل، أو التوكن المحلي.
--   تغيير الرقم: بكود الفصل بس.
-- =====================================================================

create or replace function public.norm_name(p text) returns text
language sql immutable set search_path = public, pg_temp as $$
  select lower(regexp_replace(btrim(coalesce(p, '')), '\s+', ' ', 'g'));
$$;

-- الرقم بيفتح حساب، فمينفعش يتكرر جوه نفس الفصل
create unique index if not exists students_class_phone_uniq
  on public.students (class_id, phone)
  where phone is not null and deleted_at is null;

-- ---------------------------- الدخول بالكود + الاسم ----------------------------
drop function if exists public.student_login(text, text);
create or replace function public.student_login(p_code text, p_name text)
returns jsonb
language plpgsql security definer set search_path = public, extensions, pg_temp as $$
declare
  c public.classes;
  st public.students;
  v_token text;
begin
  if public.norm_name(p_name) = '' then
    raise exception 'need_name' using errcode = '22023';
  end if;
  select * into c from public.classes
   where code = public.norm_code(p_code) and not archived;
  if c.id is null then
    raise exception 'class_not_found' using errcode = 'P0002';
  end if;
  select * into st from public.students
   where class_id = c.id and deleted_at is null
     and public.norm_name(display_name) = public.norm_name(p_name)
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

-- ---------------------------- الدخول بالرقم المسجل ----------------------------
create or replace function public.student_login_by_phone(p_phone text)
returns jsonb
language plpgsql security definer set search_path = public, extensions, pg_temp as $$
declare
  v_phone text := public.phone_digits(p_phone);
  st public.students;
  c public.classes;
  v_token text;
begin
  if v_phone is null or char_length(v_phone) < 8 then
    raise exception 'bad_phone' using errcode = '22023';
  end if;
  select * into st from public.students
   where phone = v_phone and deleted_at is null
   order by coalesce(last_seen, joined_at) desc
   limit 1;
  if st.id is null then
    raise exception 'student_not_found' using errcode = 'P0002';
  end if;
  select * into c from public.classes where id = st.class_id;

  v_token := encode(gen_random_bytes(24), 'hex');
  update public.students
     set token_hash = public.token_hash(v_token), last_seen = now()
   where id = st.id
   returning * into st;

  return jsonb_build_object('ok', true, 'token', v_token,
                            'student', public.student_public(st, c));
end $$;
revoke all on function public.student_login_by_phone(text) from public;
grant execute on function public.student_login_by_phone(text) to anon, authenticated;

-- ---------------------------- تغيير الرقم (بكود الفصل) ----------------------------
create or replace function public.student_change_phone(p_code text, p_name text, p_new_phone text)
returns jsonb
language plpgsql security definer set search_path = public, extensions, pg_temp as $$
declare
  c public.classes;
  st public.students;
  v_phone text := public.phone_digits(p_new_phone);
begin
  if v_phone is null or char_length(v_phone) < 8 then
    raise exception 'bad_phone' using errcode = '22023';
  end if;
  select * into c from public.classes
   where code = public.norm_code(p_code) and not archived;
  if c.id is null then
    raise exception 'class_not_found' using errcode = 'P0002';
  end if;
  select * into st from public.students
   where class_id = c.id and deleted_at is null
     and public.norm_name(display_name) = public.norm_name(p_name)
   limit 1;
  if st.id is null then
    raise exception 'student_not_found' using errcode = 'P0002';
  end if;
  if exists (select 1 from public.students
              where class_id = c.id and phone = v_phone
                and id <> st.id and deleted_at is null) then
    raise exception 'phone_taken' using errcode = '23505';
  end if;

  update public.students set phone = v_phone, last_seen = now()
   where id = st.id
   returning * into st;

  return jsonb_build_object('ok', true, 'student', public.student_public(st, c));
end $$;
revoke all on function public.student_change_phone(text, text, text) from public;
grant execute on function public.student_change_phone(text, text, text) to anon, authenticated;

-- ---------------------------- تسجيل الطالب: تطبيع الاسم ----------------------------
drop function if exists public.student_register(text, text, text);
create or replace function public.student_register(p_code text, p_name text, p_phone text default null)
returns jsonb
language plpgsql security definer set search_path = public, extensions, pg_temp as $$
declare
  c public.classes;
  st public.students;
  v_name text := left(regexp_replace(btrim(coalesce(p_name, '')), '\s+', ' ', 'g'), 40);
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
                and public.norm_name(display_name) = public.norm_name(v_name)) then
    raise exception 'name_taken' using errcode = '23505';
  end if;
  if v_phone is not null and exists (
       select 1 from public.students
        where class_id = c.id and phone = v_phone and deleted_at is null) then
    raise exception 'phone_taken' using errcode = '23505';
  end if;

  v_token := encode(gen_random_bytes(24), 'hex');
  insert into public.students (class_id, display_name, phone, token_hash, last_seen)
  values (c.id, v_name, v_phone, public.token_hash(v_token), now())
  returning * into st;

  v_over := public.teacher_over_limit(c.teacher_id);

  return jsonb_build_object('ok', true, 'token', v_token, 'over_limit', v_over,
                            'student', public.student_public(st, c));
end $$;
revoke all on function public.student_register(text, text, text) from public;
grant execute on function public.student_register(text, text, text) to anon, authenticated;

-- أسماء الطلاب للمعلم بقت ترجع الرقم كامل؟ لا — آخر ٤ أرقام بس (زي ما هي في teacher_students)
