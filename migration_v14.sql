-- migration_v14: 25 ready-made student codes per class (nullable name) + teacher/student naming
alter table public.students alter column display_name drop not null;
alter table public.students add column if not exists code_plain text;

create or replace function public.teacher_generate_codes(p_class_id uuid, p_count int default 25)
returns jsonb
language plpgsql
security definer
set search_path to 'public', 'extensions', 'pg_temp'
as $function$
declare
  uid uuid := auth.uid();
  c public.classes;
  n int := least(greatest(coalesce(p_count, 25), 1), 200);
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

create or replace function public.teacher_class_codes(p_class_id uuid)
returns table (code text, student_name text, used boolean, last_seen timestamp with time zone, student_id uuid)
language plpgsql
security definer
set search_path to 'public', 'extensions', 'pg_temp'
as $function$
declare
  uid uuid := auth.uid();
  c public.classes;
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
  return query
    select coalesce(s.code_plain, '—')::text,
           s.display_name,
           (s.last_seen is not null),
           s.last_seen,
           s.id
      from public.students s
     where s.class_id = c.id and s.deleted_at is null
     order by (s.code_plain is null), s.code_plain nulls last, s.joined_at;
end $function$;

create or replace function public.teacher_set_student_name(p_student_id uuid, p_name text)
returns jsonb
language plpgsql
security definer
set search_path to 'public', 'extensions', 'pg_temp'
as $function$
declare
  uid uuid := auth.uid();
  st public.students;
  c public.classes;
  v_name text := left(regexp_replace(btrim(coalesce(p_name, '')), '\s+', ' ', 'g'), 40);
begin
  if uid is null then
    raise exception 'not_signed_in' using errcode = '28000';
  end if;
  select * into st from public.students where id = p_student_id and deleted_at is null;
  if st.id is null then
    raise exception 'student_not_found' using errcode = 'P0002';
  end if;
  select * into c from public.classes where id = st.class_id;
  if c.teacher_id <> uid and not public.is_admin() then
    raise exception 'not_your_student' using errcode = '42501';
  end if;
  if char_length(v_name) < 2 then
    raise exception 'bad_name' using errcode = '22023';
  end if;
  if exists (select 1 from public.students
              where class_id = st.class_id and id <> st.id and deleted_at is null
                and public.norm_name(display_name) = public.norm_name(v_name)) then
    raise exception 'name_taken' using errcode = '23505';
  end if;
  update public.students set display_name = v_name where id = st.id;
  return jsonb_build_object('ok', true, 'student_id', st.id, 'name', v_name);
end $function$;

create or replace function public.student_set_name(p_token text, p_name text)
returns jsonb
language plpgsql
security definer
set search_path to 'public', 'extensions', 'pg_temp'
as $function$
declare
  st public.students;
  v_name text := left(regexp_replace(btrim(coalesce(p_name, '')), '\s+', ' ', 'g'), 40);
begin
  st := public.auth_student(p_token);
  if char_length(v_name) < 2 then
    raise exception 'bad_name' using errcode = '22023';
  end if;
  if exists (select 1 from public.students
              where class_id = st.class_id and id <> st.id and deleted_at is null
                and public.norm_name(display_name) = public.norm_name(v_name)) then
    raise exception 'name_taken' using errcode = '23505';
  end if;
  update public.students set display_name = v_name, last_seen = now() where id = st.id;
  return jsonb_build_object('ok', true, 'name', v_name);
end $function$;

revoke all on function public.teacher_generate_codes(uuid, int) from public;
grant execute on function public.teacher_generate_codes(uuid, int) to authenticated;
revoke all on function public.teacher_class_codes(uuid) from public;
grant execute on function public.teacher_class_codes(uuid) to authenticated;
revoke all on function public.teacher_set_student_name(uuid, text) from public;
grant execute on function public.teacher_set_student_name(uuid, text) to authenticated;
revoke all on function public.student_set_name(text, text) from public;
grant execute on function public.student_set_name(text, text) to anon, authenticated;
