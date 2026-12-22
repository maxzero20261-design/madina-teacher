-- =====================================================================
-- مدينة العلم — ترقية ٤: تسجيل الطالب
--   الطالب يسجّل مرة واحدة: كود الفصل + الاسم + رقم التليفون (اختياري)
--   وبعدها بيدخل بتوكن على الموبايل، أو يسترجع حسابه بالكود/الرقم.
-- =====================================================================

-- ---------------------------- الأعمدة الناقصة ----------------------------
alter table public.students add column if not exists phone text;
alter table public.students add column if not exists deleted_at timestamptz;

do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'students_phone_shape') then
    alter table public.students
      add constraint students_phone_shape
      check (phone is null or phone ~ '^[0-9]{8,15}$');
  end if;
end $$;

-- الرقم فريد جوه الفصل (لو موجود)
create unique index if not exists students_class_phone_uniq
  on public.students (class_id, phone) where phone is not null and deleted_at is null;

create index if not exists students_phone_idx
  on public.students (phone) where phone is not null;

-- نفس الاسم ميتكررش في نفس الفصل (تحذير قوي، بس مش بيمنع لو فيه تكرار قديم)
do $$
begin
  begin
    create unique index if not exists students_class_name_uniq
      on public.students (class_id, lower(display_name)) where deleted_at is null;
  exception when unique_violation or others then
    raise notice 'students_class_name_uniq skipped: %', sqlerrm;
  end;
end $$;

revoke all on public.students from anon, authenticated;

-- ---------------------------- أدوات ----------------------------
create or replace function public.phone_digits(p text) returns text
language sql immutable set search_path = public, pg_temp as $$
  select nullif(regexp_replace(coalesce(p, ''), '\D', '', 'g'), '');
$$;

create or replace function public.student_public(p_student public.students, p_class public.classes)
returns jsonb
language sql immutable set search_path = public, pg_temp as $$
  select jsonb_build_object(
    'id', p_student.id,
    'name', p_student.display_name,
    'phone_last4', case when p_student.phone is null then null else right(p_student.phone, 4) end,
    'joined_at', p_student.joined_at,
    'last_seen_at', p_student.last_seen,
    'class', jsonb_build_object('code', p_class.code, 'name', p_class.name)
  );
$$;

-- ---------------------------- تسجيل طالب جديد ----------------------------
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

  if v_phone is not null and exists (
       select 1 from public.students
        where class_id = c.id and phone = v_phone and deleted_at is null) then
    raise exception 'phone_taken' using errcode = '23505';
  end if;

  v_token := encode(gen_random_bytes(24), 'hex');
  insert into public.students (class_id, display_name, phone, token_hash, last_seen)
  values (c.id, v_name, v_phone, public.token_hash(v_token), now())
  returning * into st;

  return jsonb_build_object(
    'ok', true,
    'token', v_token,
    'student', public.student_public(st, c)
  );
end $$;

-- ---------------------------- دخول / استرجاع ----------------------------
-- p_key: كود الفصل أو رقم التليفون. p_name: مطلوب لما يدخل بكود الفصل.
drop function if exists public.student_login(text, text);
create or replace function public.student_login(p_key text, p_name text default null)
returns jsonb
language plpgsql security definer set search_path = public, extensions, pg_temp as $$
declare
  c public.classes;
  st public.students;
  v_key text := btrim(coalesce(p_key, ''));
  v_digits text := public.phone_digits(p_key);
  v_name text := left(btrim(coalesce(p_name, '')), 40);
  v_token text;
  v_count int;
begin
  if v_key = '' then
    raise exception 'missing_key' using errcode = '22023';
  end if;

  if v_digits is not null and char_length(v_digits) >= 8 and char_length(replace(v_key, ' ', '')) - char_length(v_digits) <= 2 then
    -- دخل برقم التليفون
    select count(*) into v_count from public.students
     where phone = v_digits and deleted_at is null;
    if v_count = 0 then
      raise exception 'student_not_found' using errcode = 'P0002';
    end if;
    if v_count > 1 and v_name = '' then
      raise exception 'need_name' using errcode = '22023';
    end if;
    select * into st from public.students
     where phone = v_digits and deleted_at is null
       and (v_name = '' or lower(display_name) = lower(v_name))
     order by coalesce(last_seen, joined_at) desc
     limit 1;
    if st.id is null then
      raise exception 'student_not_found' using errcode = 'P0002';
    end if;
  else
    -- دخل بكود الفصل (لازم الاسم)
    if v_name = '' then
      raise exception 'need_name' using errcode = '22023';
    end if;
    select * into c from public.classes
     where code = public.norm_code(v_key) and not archived;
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
  end if;

  select * into c from public.classes where id = st.class_id;

  v_token := encode(gen_random_bytes(24), 'hex');
  update public.students
     set token_hash = public.token_hash(v_token),
         last_seen = now()
   where id = st.id
   returning * into st;

  return jsonb_build_object(
    'ok', true,
    'token', v_token,
    'student', public.student_public(st, c)
  );
end $$;

-- ---------------------------- بيانات الطالب ----------------------------
drop function if exists public.student_me(text);
create or replace function public.student_me(p_token text)
returns jsonb
language plpgsql security definer set search_path = public, extensions, pg_temp as $$
declare
  st public.students;
  c public.classes;
  v_attempts int;
  v_correct int;
  v_mastered int;
begin
  st := public.auth_student(p_token);
  select * into c from public.classes where id = st.class_id;
  select count(*), count(*) filter (where ok) into v_attempts, v_correct
    from public.attempts where student_id = st.id;
  select count(*) into v_mastered from public.mastery where student_id = st.id and stamped;
  return jsonb_build_object(
    'ok', true,
    'student', public.student_public(st, c),
    'progress', jsonb_build_object(
      'attempts', v_attempts,
      'correct', v_correct,
      'accuracy', case when v_attempts = 0 then null else round(100.0 * v_correct / v_attempts) end,
      'mastered', v_mastered
    )
  );
end $$;

-- ---------------------------- حفظ التقدم ----------------------------
drop function if exists public.student_save_progress(text, jsonb, bigint);
create or replace function public.student_save_progress(p_token text, p_state jsonb, p_rev bigint default null)
returns jsonb
language plpgsql security definer set search_path = public, extensions, pg_temp as $$
declare
  v_rev bigint;
begin
  v_rev := public.put_state(p_token, p_state, p_rev);
  return jsonb_build_object('ok', true, 'rev', v_rev);
end $$;

-- ---------------------------- طلاب المعلم ----------------------------
-- بتحتاج جلسة معلم (JWT) — مش توكن طالب.
drop function if exists public.teacher_students();
create or replace function public.teacher_students()
returns table (
  student_id uuid, name text, phone_last4 text,
  class_id uuid, class_code text, class_name text,
  attempts bigint, correct bigint, accuracy integer,
  mastered bigint, last_seen_at timestamptz, joined_at timestamptz
)
language plpgsql stable security definer set search_path = public, extensions, pg_temp as $$
declare
  uid uuid := auth.uid();
begin
  if uid is null then
    raise exception 'not_signed_in' using errcode = '28000';
  end if;
  return query
    select s.id, s.display_name,
           case when s.phone is null then null else right(s.phone, 4) end,
           c.id, c.code, c.name,
           coalesce(a.n, 0), coalesce(a.ok, 0),
           case when coalesce(a.n, 0) = 0 then null
                else round(100.0 * a.ok / a.n)::int end,
           coalesce(m.n, 0), s.last_seen, s.joined_at
      from public.students s
      join public.classes c on c.id = s.class_id
      left join (select student_id, count(*) n, count(*) filter (where ok) ok
                   from public.attempts group by 1) a on a.student_id = s.id
      left join (select student_id, count(*) n from public.mastery
                  where stamped group by 1) m on m.student_id = s.id
     where c.teacher_id = uid
       and s.deleted_at is null
     order by c.created_at desc, coalesce(s.last_seen, s.joined_at) desc;
end $$;

-- ---------------------------- الصلاحيات ----------------------------
revoke all on function public.student_register(text, text, text) from public;
grant execute on function public.student_register(text, text, text) to anon, authenticated;

revoke all on function public.student_login(text, text) from public;
grant execute on function public.student_login(text, text) to anon, authenticated;

revoke all on function public.student_me(text) from public;
grant execute on function public.student_me(text) to anon, authenticated;

revoke all on function public.student_save_progress(text, jsonb, bigint) from public;
grant execute on function public.student_save_progress(text, jsonb, bigint) to anon, authenticated;

revoke all on function public.teacher_students() from public, anon;
grant execute on function public.teacher_students() to authenticated;
