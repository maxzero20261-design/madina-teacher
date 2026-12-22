-- migration_v28_admin_delete.sql
-- The admin had no way to delete a student or a class (admin_soft_delete only knows
-- doc / question / monster / school / teacher). This adds both, with guards.
-- Run after migration_v27_space_report.sql.
begin;

-- ------------------------------------------------------- 1) delete a student
create or replace function public.admin_delete_student(p_student_id uuid)
returns jsonb
language plpgsql security definer set search_path to 'public', 'pg_temp' as $$
#variable_conflict use_column
declare
  st public.students;
begin
  perform public.admin_guard();
  select * into st from public.students where id = p_student_id and deleted_at is null;
  if st.id is null then
    raise exception 'student_not_found' using errcode = 'P0002';
  end if;
  update public.students
     set deleted_at = now(),
         device_hash = null,
         device_bound_at = null
   where id = p_student_id;
  delete from public.device_conflicts where student_id = p_student_id;
  return jsonb_build_object('ok', true, 'deleted', p_student_id, 'name', st.display_name);
end $$;

revoke all on function public.admin_delete_student(uuid) from public, anon;
grant execute on function public.admin_delete_student(uuid) to authenticated;

-- ------------------------------------------------------- 2) delete a class
create or replace function public.admin_delete_class(p_class_id uuid, p_force boolean default false)
returns jsonb
language plpgsql security definer set search_path to 'public', 'pg_temp' as $$
#variable_conflict use_column
declare
  c public.classes;
  v_students int;
begin
  perform public.admin_guard();
  select * into c from public.classes where id = p_class_id;
  if c.id is null then
    raise exception 'class_not_found' using errcode = 'P0002';
  end if;

  select count(*) into v_students from public.students
   where class_id = p_class_id and deleted_at is null;

  if v_students > 0 and not coalesce(p_force, false) then
    raise exception 'class_not_empty:%', v_students using errcode = '23503';
  end if;

  if v_students > 0 then
    update public.students
       set deleted_at = now(), device_hash = null, device_bound_at = null
     where class_id = p_class_id and deleted_at is null;
    delete from public.device_conflicts
     where student_id in (select id from public.students where class_id = p_class_id);
  end if;

  update public.classes set archived = true where id = p_class_id;

  return jsonb_build_object('ok', true, 'class_id', p_class_id, 'name', c.name,
                            'students_deleted', v_students);
end $$;

revoke all on function public.admin_delete_class(uuid, boolean) from public, anon;
grant execute on function public.admin_delete_class(uuid, boolean) to authenticated;

-- ------------------------------------------------------- 3) verify
select 'fn admin_delete_student' as check, count(*)::text as n from pg_proc where proname = 'admin_delete_student'
union all
select 'fn admin_delete_class', count(*)::text from pg_proc where proname = 'admin_delete_class'
union all
select 'delete_student exec',
       has_function_privilege('authenticated', 'public.admin_delete_student(uuid)', 'execute')::text
union all
select 'delete_class exec',
       has_function_privilege('authenticated', 'public.admin_delete_class(uuid,boolean)', 'execute')::text
union all
select 'students now', count(*)::text from public.students where deleted_at is null
union all
select 'classes now', count(*)::text from public.classes where archived = false;

commit;
