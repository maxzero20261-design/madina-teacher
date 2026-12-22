-- migration_v25_limits.sql
-- General limits enforced in the database, plus 30 codes per class.
--   1) create_class: respects app_settings.max_classes_per_teacher (0 = no limit)
--   2) teacher_create_student: respects app_settings.max_students_per_class
--   3) teacher_generate_codes: default 30 codes instead of 25
-- Run after migration_v24_move_student.sql (app_settings + setting_int).
begin;

-- ------------------------------------------------------- 1) class limit
CREATE OR REPLACE FUNCTION public.create_class(p_name text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'pg_temp'
AS $function$
declare
  uid uuid := auth.uid();
  c public.classes;
  clean text := btrim(coalesce(p_name, ''));
  v_limit int;
  v_count int;
begin
  if uid is null then
    raise exception 'not_signed_in' using errcode = '28000';
  end if;
  if char_length(clean) < 1 then clean := 'فصل جديد'; end if;

  v_limit := public.setting_int('max_classes_per_teacher', 0);
  if v_limit > 0 then
    select count(*) into v_count
      from public.classes
     where teacher_id = uid and archived = false;
    if v_count >= v_limit then
      raise exception 'classes_limit:%', v_limit using errcode = '23514';
    end if;
  end if;

  insert into public.classes (code, name, teacher_id)
  values (public.mk_class_code(), left(clean, 80), uid)
  returning * into c;

  return jsonb_build_object('class_id', c.id, 'code', c.code, 'name', c.name);
end $function$;

-- ------------------------------------------------------- 2) class capacity
CREATE OR REPLACE FUNCTION public.teacher_create_student(p_class_id uuid, p_name text, p_phone text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'pg_temp'
AS $function$
declare
  uid uuid := auth.uid();
  c public.classes;
  st public.students;
  v_name text := left(regexp_replace(btrim(coalesce(p_name, '')), '\s+', ' ', 'g'), 40);
  v_phone text := public.phone_digits(p_phone);
  v_code text;
  tries int := 0;
  v_cap int;
  v_count int;
begin
  if uid is null then
    raise exception 'not_signed_in' using errcode = '28000';
  end if;
  select * into c from public.classes where id = p_class_id;
  if c.id is null then
    raise exception 'class_not_found' using errcode = 'P0002';
  end if;
  if c.teacher_id <> uid and not public.is_admin() then
    raise exception 'not_your_class' using errcode = '42501';
  end if;
  if char_length(v_name) < 2 then
    raise exception 'bad_name' using errcode = '22023';
  end if;
  if v_phone is not null and char_length(v_phone) < 8 then
    raise exception 'bad_phone' using errcode = '22023';
  end if;

  v_cap := public.setting_int('max_students_per_class', 30);
  if v_cap > 0 then
    select count(*) into v_count
      from public.students
     where class_id = c.id and deleted_at is null;
    if v_count >= v_cap then
      raise exception 'class_full:%', v_cap using errcode = '23514';
    end if;
  end if;

  if exists (select 1 from public.students
              where class_id = c.id and deleted_at is null
                and public.norm_name(display_name) = public.norm_name(v_name)) then
    raise exception 'name_taken' using errcode = '23505';
  end if;

  loop
    tries := tries + 1;
    v_code := public.mk_student_code();
    exit when not exists (select 1 from public.students where code_hash = public.token_hash(v_code));
    if tries > 20 then
      raise exception 'code_exhausted' using errcode = 'P0001';
    end if;
  end loop;

  insert into public.students (class_id, display_name, phone, token_hash, code_hash, code_set_at, last_seen)
  values (c.id, v_name, v_phone, public.token_hash(encode(gen_random_bytes(24), 'hex')),
          public.token_hash(v_code), now(), now())
  returning * into st;

  return jsonb_build_object(
    'ok', true,
    'student_id', st.id,
    'code', v_code,
    'name', st.display_name,
    'phone_last4', case when st.phone is null then null else right(st.phone, 4) end,
    'class', jsonb_build_object('code', c.code, 'name', c.name),
    'over_limit', public.teacher_over_limit(c.teacher_id)
  );
end $function$;

-- ------------------------------------------------------- 3) 30 codes per class
create or replace function public.teacher_generate_codes(p_class_id uuid, p_count int default 30)
returns jsonb
language plpgsql
security definer
set search_path to 'public', 'extensions', 'pg_temp'
as $function$
declare
  uid uuid := auth.uid();
  c public.classes;
  n int := least(greatest(coalesce(p_count, 30), 1), 200);
  i int := 0;
  tries int;
  v_code text;
  v_codes text[] := '{}';
begin
  if uid is null then
    raise exception 'not_signed_in' using errcode = '28000';
  end if;
  select * into c from public.classes where id = p_class_id;
  if c.id is null then
    raise exception 'class_not_found' using errcode = 'P0002';
  end if;
  if c.teacher_id <> uid and not public.is_admin() then
    raise exception 'not_your_class' using errcode = '42501';
  end if;
  while i < n loop
    tries := 0;
    loop
      tries := tries + 1;
      v_code := public.mk_student_code();
      exit when not exists (select 1 from public.students where code_hash = public.token_hash(v_code));
      if tries > 40 then
        raise exception 'code_exhausted' using errcode = 'P0001';
      end if;
    end loop;
    insert into public.students (class_id, display_name, token_hash, code_hash, code_plain, code_set_at)
    values (c.id, null, public.token_hash(encode(gen_random_bytes(24), 'hex')),
            public.token_hash(v_code), v_code, now());
    v_codes := v_codes || v_code;
    i := i + 1;
  end loop;
  return jsonb_build_object('ok', true, 'count', n, 'codes', to_jsonb(v_codes));
end $function$;

-- ------------------------------------------------------- 4) verify
select 'setting max_students_per_class' as check, public.setting_int('max_students_per_class', 30)::text as n
union all
select 'setting max_classes_per_teacher', public.setting_int('max_classes_per_teacher', 0)::text
union all
select 'setting codes_per_class', public.setting_int('codes_per_class', 30)::text
union all
select 'create_class has limit', case when position('classes_limit' in pg_get_functiondef('public.create_class(text)'::regprocedure)) > 0 then '1' else '0' end
union all
select 'create_student has cap', case when position('class_full' in pg_get_functiondef('public.teacher_create_student(uuid,text,text)'::regprocedure)) > 0 then '1' else '0' end
union all
select 'generate_codes default 30', case when pg_get_function_arguments('public.teacher_generate_codes(uuid,integer)'::regprocedure) like '%30%' then '1' else '0' end;

commit;
