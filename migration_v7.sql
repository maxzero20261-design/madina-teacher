-- =====================================================================
-- مدينة العلم — ترقية ٧: تسجيل الطالب النهائي
--   • كل طالب ليه كود شخصي (٨ خانات) = كلمة السر
--   • اللعبة مفتوحة للجميع؛ الكود اختياري ويربط الطالب بمدرس
--   • ربط الجهاز + تنبيه device_conflict
--   • Rate limit في القاعدة: ٥ محاولات/دقيقة ثم قفل ١٥ دقيقة
--   • رسالة فشل موحّدة (مفيش enumeration)
-- =====================================================================

alter table public.students add column if not exists code_hash text;
alter table public.students add column if not exists code_set_at timestamptz;
alter table public.students add column if not exists device_bound_at timestamptz;

-- الرقم مش معرّف: ممكن يكون رقم ولي أمر لأكتر من طالب
drop index if exists public.students_class_phone_uniq;

create index if not exists students_phone_lookup_idx on public.students (phone) where phone is not null and deleted_at is null;

create table if not exists public.login_attempts (
  id        bigint generated always as identity primary key,
  key_hash  text not null,
  ok        boolean not null,
  at        timestamptz not null default now()
);
alter table public.login_attempts enable row level security;
revoke all on public.login_attempts from anon, authenticated;
create index if not exists login_attempts_key_idx on public.login_attempts (key_hash, at desc);

create table if not exists public.login_locks (
  key_hash text primary key,
  until    timestamptz not null,
  reason   text
);
alter table public.login_locks enable row level security;
revoke all on public.login_locks from anon, authenticated;

create table if not exists public.device_conflicts (
  id         bigint generated always as identity primary key,
  student_id uuid not null references public.students(id) on delete cascade,
  at         timestamptz not null default now(),
  resolved   boolean not null default false
);
alter table public.device_conflicts enable row level security;
revoke all on public.device_conflicts from anon, authenticated;

-- ---------------------------- توليد الكود ----------------------------
create or replace function public.mk_student_code()
returns text language plpgsql volatile set search_path = public, extensions, pg_temp as $$
declare
  alphabet constant text := '23456789ABCDEFGHJKMNPQRSTUVWXYZ';
  b bytea := gen_random_bytes(8);
  out text := '';
  i int;
begin
  for i in 0..7 loop
    out := out || substr(alphabet, 1 + (get_byte(b, i) % length(alphabet)), 1);
  end loop;
  return out;
end $$;

create or replace function public.norm_student_code(p text)
returns text language sql immutable set search_path = public, pg_temp as $$
  select upper(regexp_replace(coalesce(p, ''), '[^A-Za-z0-9]', '', 'g'));
$$;

-- ---------------------------- Rate limit ----------------------------
create or replace function public.rate_guard(p_key text)
returns void language plpgsql security definer set search_path = public, extensions, pg_temp as $$
declare
  v_key text := encode(digest(coalesce(p_key, ''), 'sha256'), 'hex');
  v_until timestamptz;
  v_fails int;
begin
  select until into v_until from public.login_locks where key_hash = v_key;
  if v_until is not null and v_until > now() then
    raise exception 'too_many_attempts' using errcode = '42901';
  end if;
  select count(*) into v_fails from public.login_attempts
   where key_hash = v_key and not ok and at > now() - interval '60 seconds';
  if v_fails >= 5 then
    insert into public.login_locks (key_hash, until, reason)
    values (v_key, now() + interval '15 minutes', 'rate')
    on conflict (key_hash) do update set until = excluded.until;
    raise exception 'too_many_attempts' using errcode = '42901';
  end if;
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

-- ---------------------------- ربط الجهاز ----------------------------
create or replace function public.bind_device(p_student public.students, p_device_id text)
returns public.students
language plpgsql security definer set search_path = public, extensions, pg_temp as $$
declare
  st public.students := p_student;
  v_dev text := btrim(coalesce(p_device_id, ''));
  v_hash text;
begin
  if char_length(v_dev) < 8 then
    return st;
  end if;
  v_hash := public.token_hash(v_dev);
  if st.device_hash is null then
    update public.students
       set device_hash = v_hash, device_bound_at = now(), last_seen = now()
     where id = st.id returning * into st;
  elsif st.device_hash <> v_hash then
    insert into public.device_conflicts (student_id) values (st.id);
    update public.students set last_seen = now() where id = st.id;
  else
    update public.students set last_seen = now() where id = st.id;
  end if;
  return st;
end $$;

-- ---------------------------- إنشاء طالب (المعلم) ----------------------------
create or replace function public.teacher_create_student(p_class_id uuid, p_name text, p_phone text default null)
returns jsonb
language plpgsql security definer set search_path = public, extensions, pg_temp as $$
declare
  uid uuid := auth.uid();
  c public.classes;
  st public.students;
  v_name text := left(regexp_replace(btrim(coalesce(p_name, '')), '\s+', ' ', 'g'), 40);
  v_phone text := public.phone_digits(p_phone);
  v_code text;
  tries int := 0;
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
end $$;
revoke all on function public.teacher_create_student(uuid, text, text) from public, anon;
grant execute on function public.teacher_create_student(uuid, text, text) to authenticated;

-- نفس الدالة للأدمن
create or replace function public.admin_create_student(p_class_id uuid, p_name text, p_phone text default null)
returns jsonb language sql security definer set search_path = public, pg_temp as $$
  select public.teacher_create_student(p_class_id, p_name, p_phone);
$$;
revoke all on function public.admin_create_student(uuid, text, text) from public, anon;
grant execute on function public.admin_create_student(uuid, text, text) to authenticated;

create or replace function public.teacher_reset_student_code(p_student_id uuid)
returns jsonb language plpgsql security definer set search_path = public, extensions, pg_temp as $$
declare
  uid uuid := auth.uid();
  st public.students;
  v_code text;
  tries int := 0;
begin
  select s.* into st from public.students s
    join public.classes c on c.id = s.class_id
   where s.id = p_student_id
     and (c.teacher_id = uid or public.is_admin());
  if st.id is null then
    raise exception 'student_not_found' using errcode = 'P0002';
  end if;
  loop
    tries := tries + 1;
    v_code := public.mk_student_code();
    exit when not exists (select 1 from public.students where code_hash = public.token_hash(v_code));
    if tries > 20 then raise exception 'code_exhausted' using errcode = 'P0001'; end if;
  end loop;
  update public.students
     set code_hash = public.token_hash(v_code), code_set_at = now()
   where id = st.id;
  return jsonb_build_object('ok', true, 'student_id', st.id, 'code', v_code);
end $$;
revoke all on function public.teacher_reset_student_code(uuid) from public, anon;
grant execute on function public.teacher_reset_student_code(uuid) to authenticated;

create or replace function public.teacher_reset_device(p_student_id uuid)
returns jsonb language plpgsql security definer set search_path = public, extensions, pg_temp as $$
declare
  uid uuid := auth.uid();
  st public.students;
begin
  select s.* into st from public.students s
    join public.classes c on c.id = s.class_id
   where s.id = p_student_id and (c.teacher_id = uid or public.is_admin());
  if st.id is null then
    raise exception 'student_not_found' using errcode = 'P0002';
  end if;
  update public.students set device_hash = null, device_bound_at = null where id = st.id;
  update public.device_conflicts set resolved = true where student_id = st.id and not resolved;
  return jsonb_build_object('ok', true, 'student_id', st.id);
end $$;
revoke all on function public.teacher_reset_device(uuid) from public, anon;
grant execute on function public.teacher_reset_device(uuid) to authenticated;

-- ---------------------------- دخول الطالب ----------------------------
drop function if exists public.student_login(text, text);
create or replace function public.student_login(p_code text, p_device_id text default null)
returns jsonb
language plpgsql security definer set search_path = public, extensions, pg_temp as $$
declare
  v_code text := public.norm_student_code(p_code);
  st public.students;
  c public.classes;
  v_token text;
begin
  if char_length(v_code) < 6 then
    raise exception 'invalid_code' using errcode = '28000';
  end if;
  perform public.rate_guard('code:' || v_code);

  select * into st from public.students
   where code_hash = public.token_hash(v_code) and deleted_at is null
   limit 1;
  if st.id is null then
    perform public.rate_record('code:' || v_code, false);
    raise exception 'invalid_code' using errcode = '28000';
  end if;

  perform public.rate_record('code:' || v_code, true);
  select * into c from public.classes where id = st.class_id;

  st := public.bind_device(st, p_device_id);
  v_token := encode(gen_random_bytes(24), 'hex');
  update public.students set token_hash = public.token_hash(v_token) where id = st.id;

  return jsonb_build_object('ok', true, 'token', v_token,
                            'student', public.student_public(st, c));
end $$;
revoke all on function public.student_login(text, text) from public;
grant execute on function public.student_login(text, text) to anon, authenticated;

-- ---------------------------- دخول بالرقم ----------------------------
create or replace function public.student_login_phone(p_phone text, p_device_id text default null)
returns jsonb
language plpgsql security definer set search_path = public, extensions, pg_temp as $$
declare
  v_phone text := public.phone_digits(p_phone);
  n int;
  st public.students;
  c public.classes;
  v_token text;
begin
  if v_phone is null or char_length(v_phone) < 8 then
    raise exception 'invalid_code' using errcode = '28000';
  end if;
  perform public.rate_guard('phone:' || v_phone);

  select count(*) into n from public.students
   where phone = v_phone and deleted_at is null;

  if n = 0 then
    perform public.rate_record('phone:' || v_phone, false);
    raise exception 'invalid_code' using errcode = '28000';
  end if;
  if n > 1 then
    perform public.rate_record('phone:' || v_phone, false);
    raise exception 'AMBIGUOUS_PHONE' using errcode = 'P0003';
  end if;

  select * into st from public.students where phone = v_phone and deleted_at is null limit 1;
  perform public.rate_record('phone:' || v_phone, true);
  select * into c from public.classes where id = st.class_id;

  st := public.bind_device(st, p_device_id);
  v_token := encode(gen_random_bytes(24), 'hex');
  update public.students set token_hash = public.token_hash(v_token) where id = st.id;

  return jsonb_build_object('ok', true, 'token', v_token,
                            'student', public.student_public(st, c));
end $$;
revoke all on function public.student_login_phone(text, text) from public;
grant execute on function public.student_login_phone(text, text) to anon, authenticated;

-- ---------------------------- قائمة طلاب المعلم ----------------------------
drop function if exists public.teacher_students();
create or replace function public.teacher_students()
returns table (
  student_id uuid, name text, phone_last4 text, shared_phone boolean,
  class_id uuid, class_code text, class_name text,
  has_code boolean, device_bound boolean, device_conflict boolean,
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
           case when s.phone is null then false
                else exists (select 1 from public.students x
                              where x.phone = s.phone and x.id <> s.id and x.deleted_at is null) end,
           c.id, c.code, c.name,
           s.code_hash is not null,
           s.device_hash is not null,
           exists (select 1 from public.device_conflicts dc
                    where dc.student_id = s.id and not dc.resolved),
           coalesce(a.n, 0), coalesce(a.ok, 0),
           case when coalesce(a.n, 0) = 0 then null else round(100.0 * a.ok / a.n)::int end,
           coalesce(m.n, 0), s.last_seen, s.joined_at
      from public.students s
      join public.classes c on c.id = s.class_id
      left join (select x.student_id, count(*) n, count(*) filter (where x.ok) ok
                   from public.attempts x group by x.student_id) a on a.student_id = s.id
      left join (select y.student_id, count(*) n from public.mastery y
                  where y.stamped group by y.student_id) m on m.student_id = s.id
     where c.teacher_id = uid and s.deleted_at is null
     order by c.created_at desc, coalesce(s.last_seen, s.joined_at) desc;
end $$;
revoke all on function public.teacher_students() from public, anon;
grant execute on function public.teacher_students() to authenticated;
