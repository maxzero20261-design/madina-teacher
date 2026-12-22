-- migration_v26_grants_fix.sql
-- Fixes the admin dashboard after v22-v25:
--   1) admin_students_list was broken: plpgsql could not tell a column from an
--      OUT parameter (42702). Rebuilt with #variable_conflict use_column.
--   2) Re-grants execute on every function that was dropped and recreated,
--      so the dashboard can call all of them again.
--   3) Reloads the PostgREST schema cache.
begin;

-- ------------------------------------------------------- 1) fixed function
create or replace function public.admin_students_list(p_limit integer default 300)
returns table (
  student_id uuid, display_name text, class_id uuid, class_code text, class_name text,
  teacher_name text, attempts bigint, correct bigint, last_seen timestamptz, joined_at timestamptz, mastered bigint,
  phone text, device_bound boolean
)
language plpgsql stable security definer set search_path = public, pg_temp as $$
#variable_conflict use_column
begin
  perform public.admin_guard();
  return query
    select s.id, s.display_name, s.class_id, c.code, c.name, t.full_name,
           coalesce(a.n, 0), coalesce(a.ok, 0), s.last_seen, s.joined_at, coalesce(m.n, 0),
           coalesce(public.norm_phone(s.phone), '')::text, (s.device_hash is not null)
      from public.students s
      join public.classes c on c.id = s.class_id
      left join public.teachers t on t.user_id = c.teacher_id
      left join (select student_id, count(*) n, count(*) filter (where ok) ok
                   from public.attempts group by 1) a on a.student_id = s.id
      left join (select student_id, count(*) n from public.mastery
                  where stamped group by 1) m on m.student_id = s.id
     where s.deleted_at is null
     order by coalesce(s.last_seen, s.joined_at) desc
     limit greatest(1, least(coalesce(p_limit, 300), 1000));
end $$;

-- ------------------------------------------------------- 2) grants, all at once
do $$
declare
  sig text;
  sigs text[] := array[
    'public.admin_students_list(integer)',
    'public.admin_subscriptions_list()',
    'public.admin_plans_list()',
    'public.admin_plan_save(uuid,text,integer,integer,integer,boolean,integer)',
    'public.admin_plan_delete(uuid)',
    'public.admin_subscription_delete(uuid)',
    'public.admin_activate_subscription(uuid,integer)',
    'public.admin_classes_list()',
    'public.admin_teachers_list()',
    'public.admin_schools_list()',
    'public.admin_stats()',
    'public.admin_settings_get()',
    'public.admin_settings_set(text,integer)',
    'public.admin_move_student(uuid,uuid)',
    'public.teacher_class_codes(uuid)',
    'public.teacher_curriculum(uuid)',
    'public.teacher_release_device(uuid)',
    'public.teacher_set_guardian_phone(uuid,text)',
    'public.teacher_request_plan(uuid,text)',
    'public.teacher_generate_codes(uuid,integer)',
    'public.teacher_create_student(uuid,text,text)',
    'public.create_class(text)',
    'public.setting_int(text,integer)'
  ];
begin
  foreach sig in array sigs loop
    begin
      execute format('grant execute on function %s to authenticated', sig);
    exception when undefined_function then
      raise notice 'skip missing %', sig;
    end;
  end loop;

  -- anon-callable student entry points
  begin execute 'grant execute on function public.student_login(text,text) to anon'; exception when undefined_function then null; end;
  begin execute 'grant execute on function public.student_set_phone(text,text,text) to anon'; exception when undefined_function then null; end;
  begin execute 'grant execute on function public.student_transfer_device(text,text,text) to anon'; exception when undefined_function then null; end;
  begin execute 'grant execute on function public.plans_list() to anon'; exception when undefined_function then null; end;
end $$;

-- ------------------------------------------------------- 3) reload the API cache
notify pgrst, 'reload schema';

-- ------------------------------------------------------- 4) verify
select 'admin_students_list exec (authenticated)' as check,
       has_function_privilege('authenticated', 'public.admin_students_list(integer)', 'execute')::text as n
union all
select 'admin_subscriptions_list exec',
       has_function_privilege('authenticated', 'public.admin_subscriptions_list()', 'execute')::text
union all
select 'admin_plans_list exec',
       has_function_privilege('authenticated', 'public.admin_plans_list()', 'execute')::text
union all
select 'admin_move_student exec',
       has_function_privilege('authenticated', 'public.admin_move_student(uuid,uuid)', 'execute')::text
union all
select 'admin_plan_delete exec',
       has_function_privilege('authenticated', 'public.admin_plan_delete(uuid)', 'execute')::text
union all
select 'admin_subscription_delete exec',
       has_function_privilege('authenticated', 'public.admin_subscription_delete(uuid)', 'execute')::text
union all
select 'admin_settings_get exec',
       has_function_privilege('authenticated', 'public.admin_settings_get()', 'execute')::text
union all
select 'teacher_class_codes exec',
       has_function_privilege('authenticated', 'public.teacher_class_codes(uuid)', 'execute')::text
union all
select 'create_class exec',
       has_function_privilege('authenticated', 'public.create_class(text)', 'execute')::text
union all
select 'teacher_create_student exec',
       has_function_privilege('authenticated', 'public.teacher_create_student(uuid,text,text)', 'execute')::text
union all
select 'teacher_generate_codes exec',
       has_function_privilege('authenticated', 'public.teacher_generate_codes(uuid,integer)', 'execute')::text
union all
select 'student_set_phone exec (anon)',
       has_function_privilege('anon', 'public.student_set_phone(text,text,text)', 'execute')::text;

commit;
