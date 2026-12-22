-- migration_v22_student_phone.sql
-- The student types their own mobile number on first login; it is saved on the student
-- and shows in the teacher dashboard and the admin students list.
--  1) student_set_phone(p_token, p_phone, p_device_id) - the signed-in device saves the number.
--  2) admin_students_list now returns phone and device_bound.
-- Run after migration_v20_device_lock.sql and migration_v21_codes_phone.sql.
begin;

-- ------------------------------------------------ 1) student saves own number
create or replace function public.student_set_phone(
  p_token text,
  p_phone text,
  p_device_id text default null
)
 returns jsonb
 language plpgsql
 security definer
 set search_path to 'public', 'extensions', 'pg_temp'
as $function$
declare
  v_tok text := btrim(coalesce(p_token, ''));
  v_dev text := btrim(coalesce(p_device_id, ''));
  v_phone text := public.norm_phone(p_phone);
  st public.students;
begin
  if char_length(v_tok) < 16 then
    return jsonb_build_object('ok', false, 'error', 'not_signed_in');
  end if;

  select * into st from public.students
   where token_hash = public.token_hash(v_tok) and deleted_at is null
   limit 1;
  if st.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_signed_in');
  end if;

  if v_dev <> '' and st.device_hash is not null and st.device_hash <> public.token_hash(v_dev) then
    return jsonb_build_object('ok', false, 'error', 'device_taken');
  end if;

  if public.norm_phone(st.phone) <> '' then
    return jsonb_build_object('ok', true, 'already', true, 'phone', public.norm_phone(st.phone));
  end if;

  if char_length(v_phone) < 10 then
    return jsonb_build_object('ok', false, 'error', 'bad_phone');
  end if;

  update public.students set phone = v_phone where id = st.id;
  return jsonb_build_object('ok', true, 'already', false, 'phone', v_phone);
end $function$;

grant execute on function public.student_set_phone(text, text, text) to anon, authenticated;

-- ------------------------------------------------ 2) admin list with the number
drop function if exists public.admin_students_list(integer);

create or replace function public.admin_students_list(p_limit integer default 300)
returns table (
  student_id uuid, display_name text, class_id uuid, class_code text, class_name text,
  teacher_name text, attempts bigint, correct bigint, last_seen timestamptz, joined_at timestamptz, mastered bigint,
  phone text, device_bound boolean
)
language plpgsql stable security definer set search_path = public, pg_temp as $$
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

revoke all on function public.admin_students_list(integer) from public, anon;
grant execute on function public.admin_students_list(integer) to authenticated;

-- ------------------------------------------------ 3) verify
select 'fn student_set_phone' as check, count(*) as n from pg_proc where proname = 'student_set_phone'
union all
select 'admin_students_list has phone', count(*) from pg_proc
 where proname = 'admin_students_list' and pg_get_function_result(oid) like '%phone%';

commit;
