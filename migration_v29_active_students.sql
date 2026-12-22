-- migration_v29_active_students.sql
-- The class capacity now counts ACTIVE students only: a student who has a name or
-- has logged in at least once. Empty code rows (placeholders created by
-- teacher_generate_codes) no longer fill the class.
-- Affects: teacher_create_student (add), admin_move_student (target class).
-- Run after migration_v28_admin_delete.sql.
begin;

-- ------------------------------------------------------- 1) add a student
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
      from public.students s
     where s.class_id = c.id
       and s.deleted_at is null
       and (coalesce(btrim(s.display_name), '') <> '' or s.last_seen is not null);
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

-- ------------------------------------------------------- 2) move a student
create or replace function public.admin_move_student(p_student_id uuid, p_to_class_id uuid)
returns jsonb
language plpgsql security definer set search_path to 'public', 'pg_temp' as $$
#variable_conflict use_column
declare
  v_from uuid;
  v_from_teacher uuid;
  v_to_teacher uuid;
  v_to_name text;
  v_count int;
  v_cap int;
begin
  perform public.admin_guard();

  select s.class_id into v_from
    from public.students s
   where s.id = p_student_id and s.deleted_at is null;
  if v_from is null then
    raise exception 'student_not_found' using errcode = 'P0002';
  end if;
  if v_from = p_to_class_id then
    raise exception 'same_class' using errcode = '22023';
  end if;

  select c.teacher_id, c.name into v_to_teacher, v_to_name
    from public.classes c
   where c.id = p_to_class_id and c.archived = false;
  if v_to_teacher is null then
    raise exception 'class_not_found' using errcode = 'P0002';
  end if;

  select c.teacher_id into v_from_teacher from public.classes c where c.id = v_from;
  if v_from_teacher = v_to_teacher then
    raise exception 'same_teacher' using errcode = '22023';
  end if;

  v_cap := public.setting_int('max_students_per_class', 30);
  if v_cap > 0 then
    select count(*) into v_count
      from public.students s
     where s.class_id = p_to_class_id
       and s.deleted_at is null
       and (coalesce(btrim(s.display_name), '') <> '' or s.last_seen is not null);
    if v_count >= v_cap then
      raise exception 'class_full:%', v_cap using errcode = '23514';
    end if;
  end if;

  update public.students set class_id = p_to_class_id where id = p_student_id;

  insert into public.student_moves (student_id, from_class_id, to_class_id, moved_by)
  values (p_student_id, v_from, p_to_class_id, auth.uid());

  return jsonb_build_object('ok', true, 'student_id', p_student_id,
                            'from_class', v_from, 'to_class', p_to_class_id,
                            'to_class_name', v_to_name);
end $$;

-- ------------------------------------------------------- 3) verify
select 'create_student counts active only' as check,
       case when position('btrim(s.display_name)' in pg_get_functiondef('public.teacher_create_student(uuid,text,text)'::regprocedure)) > 0 then '1' else '0' end as n
union all
select 'move_student counts active only',
       case when position('btrim(s.display_name)' in pg_get_functiondef('public.admin_move_student(uuid,uuid)'::regprocedure)) > 0 then '1' else '0' end
union all
select 'setting max_students_per_class', public.setting_int('max_students_per_class', 30)::text
union all
select 'active students now', count(*)::text from public.students
 where deleted_at is null and (coalesce(btrim(display_name), '') <> '' or last_seen is not null)
union all
select 'all students now', count(*)::text from public.students where deleted_at is null;

commit;
