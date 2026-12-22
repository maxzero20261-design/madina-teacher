-- migration_v24_move_student.sql
-- Moving a student to another teacher's class keeps every bit of progress:
-- attempts, mastery and student_state are all keyed by student_id only.
--   1) app_settings: general limits the admin can change.
--   2) admin_move_student: admin-only move, capacity checked, logged.
-- Run after migration_v23_subscription_requests.sql.
begin;

-- ------------------------------------------------------- 1) settings
create table if not exists public.app_settings (
  key text primary key,
  value integer not null,
  updated_at timestamp with time zone not null default now(),
  updated_by uuid
);
alter table public.app_settings enable row level security;
revoke all on public.app_settings from anon, authenticated;

insert into public.app_settings (key, value) values
  ('max_classes_per_teacher', 0),
  ('max_students_per_class', 30),
  ('codes_per_class', 30)
on conflict (key) do nothing;

create or replace function public.setting_int(p_key text, p_default integer)
returns integer
language sql stable security definer set search_path to 'public', 'pg_temp' as $$
  select coalesce((select s.value from public.app_settings s where s.key = p_key), p_default);
$$;
revoke all on function public.setting_int(text, integer) from public, anon;
grant execute on function public.setting_int(text, integer) to authenticated;

create or replace function public.admin_settings_get()
returns jsonb
language plpgsql stable security definer set search_path to 'public', 'pg_temp' as $$
begin
  perform public.admin_guard();
  return jsonb_build_object(
    'max_classes_per_teacher', public.setting_int('max_classes_per_teacher', 0),
    'max_students_per_class', public.setting_int('max_students_per_class', 30),
    'codes_per_class', public.setting_int('codes_per_class', 30)
  );
end $$;
revoke all on function public.admin_settings_get() from public, anon;
grant execute on function public.admin_settings_get() to authenticated;

create or replace function public.admin_settings_set(p_key text, p_value integer)
returns jsonb
language plpgsql security definer set search_path to 'public', 'pg_temp' as $$
begin
  perform public.admin_guard();
  if p_key not in ('max_classes_per_teacher', 'max_students_per_class', 'codes_per_class') then
    raise exception 'unknown_setting' using errcode = '22023';
  end if;
  if p_value < 0 or p_value > 10000 then
    raise exception 'bad_value' using errcode = '22023';
  end if;
  insert into public.app_settings (key, value, updated_at, updated_by)
  values (p_key, p_value, now(), auth.uid())
  on conflict (key) do update set value = excluded.value, updated_at = now(), updated_by = auth.uid();
  return jsonb_build_object('ok', true, 'key', p_key, 'value', p_value);
end $$;
revoke all on function public.admin_settings_set(text, integer) from public, anon;
grant execute on function public.admin_settings_set(text, integer) to authenticated;

-- ------------------------------------------------------- 2) move log
create table if not exists public.student_moves (
  id bigserial primary key,
  student_id uuid not null references public.students(id) on delete cascade,
  from_class_id uuid,
  to_class_id uuid,
  moved_by uuid,
  moved_at timestamp with time zone not null default now()
);
alter table public.student_moves enable row level security;
revoke all on public.student_moves from anon, authenticated;

-- ------------------------------------------------------- 3) the move
create or replace function public.admin_move_student(p_student_id uuid, p_to_class_id uuid)
returns jsonb
language plpgsql security definer set search_path to 'public', 'pg_temp' as $$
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
     where s.class_id = p_to_class_id and s.deleted_at is null;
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

revoke all on function public.admin_move_student(uuid, uuid) from public, anon;
grant execute on function public.admin_move_student(uuid, uuid) to authenticated;

-- ------------------------------------------------------- 4) verify
select 'fn admin_move_student' as check, count(*)::text as n from pg_proc where proname = 'admin_move_student'
union all
select 'table student_moves', count(*)::text from information_schema.tables
 where table_schema = 'public' and table_name = 'student_moves'
union all
select 'settings rows', count(*)::text from public.app_settings
union all
select 'students', count(*)::text from public.students where deleted_at is null
union all
select 'attempts rows', count(*)::text from public.attempts
union all
select 'mastery rows', count(*)::text from public.mastery;

commit;
