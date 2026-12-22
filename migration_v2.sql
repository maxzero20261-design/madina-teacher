-- =====================================================================
-- مدينة العلم — ترقية ٢
--   ١) كود المعلم (UID) القصير: TCH-XXXXX للدخول بدل UUID
--   ٢) عمود الصعوبة (level) في جدول questions
-- =====================================================================

-- ---------------------------- ١) كود المعلم ----------------------------
alter table public.teachers add column if not exists uid text;

do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'teachers_uid_shape') then
    alter table public.teachers
      add constraint teachers_uid_shape
      check (uid is null or uid ~ '^TCH-[2-9A-HJ-NP-Z]{5}$');
  end if;
end $$;

-- الضمان الحقيقي للتفرّد على مستوى القاعدة (مش فحص في الواجهة)
create unique index if not exists teachers_uid_uniq on public.teachers (uid);

drop function if exists public.admin_teachers_list();
create or replace function public.admin_teachers_list()
returns table (user_id uuid, uid text, email text, full_name text, school_id uuid, school_name text, disabled boolean, created_at timestamptz)
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform public.admin_guard();
  return query
    select t.user_id, t.uid, u.email::text, t.full_name, t.school_id, s.name, t.disabled, t.created_at
      from public.teachers t
      left join auth.users u on u.id = t.user_id
      left join public.schools s on s.id = t.school_id
     order by t.created_at;
end $$;

-- توليد كود فريد لمعلّم، مع إعادة المحاولة لو حصل تصادم
create or replace function public.admin_teacher_reserve_uid(p_user_id uuid)
returns text
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  alphabet constant text := '23456789ABCDEFGHJKMNPQRSTUVWXYZ';
  v_hex text;
  v_uid text;
  i int;
  tries int := 0;
begin
  perform public.admin_guard();
  if not exists (select 1 from public.teachers where user_id = p_user_id) then
    raise exception 'teacher_not_found' using errcode = 'P0002';
  end if;
  loop
    tries := tries + 1;
    v_hex := replace(gen_random_uuid()::text, '-', '');
    v_uid := 'TCH-';
    for i in 1..5 loop
      v_uid := v_uid || substr(alphabet, 1 + ((('x' || substr(v_hex, i * 2 - 1, 2))::bit(8)::int) % length(alphabet)), 1);
    end loop;
    begin
      update public.teachers set uid = v_uid where user_id = p_user_id;
      return v_uid;
    exception when unique_violation then
      if tries >= 20 then
        raise exception 'uid_exhausted' using errcode = 'P0001';
      end if;
    end;
  end loop;
end $$;

-- بحث الدخول بالكود: بيرجّع إيميل الحساب الداخلي (خدمة السيرفر بس)
create or replace function public.teacher_login_lookup(p_uid text)
returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object(
           'user_id', t.user_id,
           'email', u.email,
           'disabled', t.disabled,
           'full_name', t.full_name,
           'uid', t.uid)
    from public.teachers t
    join auth.users u on u.id = t.user_id
   where t.uid = upper(btrim(p_uid))
   limit 1;
$$;

-- بيانات المعلم نفسه (لرأس الصفحة)
create or replace function public.teacher_me()
returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('uid', t.uid, 'full_name', t.full_name, 'school', s.name, 'disabled', t.disabled)
    from public.teachers t
    left join public.schools s on s.id = t.school_id
   where t.user_id = auth.uid();
$$;

-- ---------------------------- ٢) صعوبة السؤال ----------------------------
alter table public.questions add column if not exists level text;

do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'questions_level_shape') then
    alter table public.questions
      add constraint questions_level_shape
      check (level is null or char_length(level) between 1 and 20);
  end if;
end $$;

-- حفظ السؤال بقى بياخد الصعوبة (توقيع جديد، فبنعيد إنشاء الدالة)
drop function if exists public.admin_question_save(uuid,uuid,integer,text,jsonb,integer,text,text);
create or replace function public.admin_question_save(
  p_id uuid, p_doc_id uuid, p_order integer, p_prompt text,
  p_choices jsonb, p_answer integer, p_explanation text, p_status text, p_level text
) returns public.questions
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  q public.questions;
begin
  perform public.admin_guard();
  if p_id is null then
    insert into public.questions (doc_id, order_index, prompt, choices, answer_index, explanation, status, level)
    values (p_doc_id, coalesce(p_order, 0), p_prompt, coalesce(p_choices, '[]'::jsonb),
            p_answer, p_explanation, coalesce(p_status, 'draft'), nullif(btrim(coalesce(p_level, '')), ''))
    returning * into q;
  else
    update public.questions
       set doc_id = coalesce(p_doc_id, doc_id),
           order_index = coalesce(p_order, order_index),
           prompt = coalesce(p_prompt, prompt),
           choices = coalesce(p_choices, choices),
           answer_index = coalesce(p_answer, answer_index),
           explanation = coalesce(p_explanation, explanation),
           status = coalesce(p_status, status),
           level = case when p_level is null then level else nullif(btrim(p_level), '') end,
           updated_at = now()
     where id = p_id
     returning * into q;
    if q.id is null then raise exception 'question_not_found' using errcode = 'P0002'; end if;
  end if;
  return q;
end $$;

-- تغيير الصعوبة بس (من الجدول في اللوحة)
create or replace function public.admin_question_set_level(p_id uuid, p_level text)
returns text
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  perform public.admin_guard();
  update public.questions
     set level = nullif(btrim(coalesce(p_level, '')), ''), updated_at = now()
   where id = p_id;
  if not found then raise exception 'question_not_found' using errcode = 'P0002'; end if;
  return p_level;
end $$;

-- تعبئة الصعوبة دفعة واحدة: [{slug, ord, lvl}, ...]
create or replace function public.admin_question_levels(p_rows jsonb)
returns integer
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  n integer := 0;
begin
  perform public.admin_guard();
  with x as (
    select slug, ord, lvl
      from jsonb_to_recordset(coalesce(p_rows, '[]'::jsonb)) as t(slug text, ord int, lvl text)
  )
  update public.questions q
     set level = x.lvl, updated_at = now()
    from x
    join public.docs d on d.slug = x.slug
   where q.doc_id = d.id and q.order_index = x.ord;
  get diagnostics n = row_count;
  return n;
end $$;

-- ---------------------------- الصلاحيات ----------------------------
revoke all on function public.admin_teachers_list() from public, anon;
grant execute on function public.admin_teachers_list() to authenticated;

revoke all on function public.admin_teacher_reserve_uid(uuid) from public, anon;
grant execute on function public.admin_teacher_reserve_uid(uuid) to authenticated;

revoke all on function public.teacher_login_lookup(text) from public, anon, authenticated;
grant execute on function public.teacher_login_lookup(text) to service_role;

revoke all on function public.teacher_me() from public, anon;
grant execute on function public.teacher_me() to authenticated;

revoke all on function public.admin_question_save(uuid,uuid,integer,text,jsonb,integer,text,text,text) from public, anon;
grant execute on function public.admin_question_save(uuid,uuid,integer,text,jsonb,integer,text,text,text) to authenticated;

revoke all on function public.admin_question_set_level(uuid,text) from public, anon;
grant execute on function public.admin_question_set_level(uuid,text) to authenticated;

revoke all on function public.admin_question_levels(jsonb) from public, anon;
grant execute on function public.admin_question_levels(jsonb) to authenticated;

-- =====================================================================
-- ٣) حذف ناعم (deleted_at) + إخفاء المحذوف من اللوحة ومن اللعبة
-- =====================================================================
alter table public.docs      add column if not exists deleted_at timestamptz;
alter table public.questions add column if not exists deleted_at timestamptz;
alter table public.monsters  add column if not exists deleted_at timestamptz;
alter table public.schools   add column if not exists deleted_at timestamptz;
alter table public.teachers  add column if not exists deleted_at timestamptz;

drop policy if exists docs_public_read on public.docs;
create policy docs_public_read on public.docs
  for select to anon, authenticated
  using (status = 'published' and review_state = 'approved' and deleted_at is null);

drop policy if exists questions_public_read on public.questions;
create policy questions_public_read on public.questions
  for select to anon, authenticated
  using (status = 'published' and review_state = 'approved' and deleted_at is null);

drop policy if exists monsters_public_read on public.monsters;
create policy monsters_public_read on public.monsters
  for select to anon, authenticated
  using (enabled = true and deleted_at is null);

-- القوائم بتخفي المحذوف
create or replace function public.admin_docs_list()
returns setof public.docs
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform public.admin_guard();
  return query select * from public.docs where deleted_at is null order by order_index, created_at;
end $$;

create or replace function public.admin_questions_list(p_doc_id uuid)
returns setof public.questions
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform public.admin_guard();
  return query select * from public.questions
                where doc_id = p_doc_id and deleted_at is null
                order by order_index, created_at;
end $$;

create or replace function public.admin_schools_list()
returns setof public.schools
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform public.admin_guard();
  return query select * from public.schools where deleted_at is null order by created_at;
end $$;

create or replace function public.admin_monsters_list()
returns setof public.monsters
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform public.admin_guard();
  return query select * from public.monsters where deleted_at is null order by slug;
end $$;

drop function if exists public.admin_teachers_list();
create or replace function public.admin_teachers_list()
returns table (user_id uuid, uid text, email text, full_name text, school_id uuid, school_name text, disabled boolean, created_at timestamptz)
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform public.admin_guard();
  return query
    select t.user_id, t.uid, u.email::text, t.full_name, t.school_id, s.name, t.disabled, t.created_at
      from public.teachers t
      left join auth.users u on u.id = t.user_id
      left join public.schools s on s.id = t.school_id
     where t.deleted_at is null
     order by t.created_at;
end $$;

-- الحذف الناعم: بيرجّع عدد الأسئلة اللي اتشالت مع الوثيقة
create or replace function public.admin_soft_delete(p_kind text, p_id uuid)
returns integer
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  n integer := 0;
begin
  perform public.admin_guard();

  if p_kind = 'doc' then
    update public.questions
       set deleted_at = now(), status = 'archived', updated_at = now()
     where doc_id = p_id and deleted_at is null;
    get diagnostics n = row_count;
    update public.docs
       set deleted_at = now(), status = 'archived', updated_at = now()
     where id = p_id and deleted_at is null;
    if not found then raise exception 'doc_not_found' using errcode = 'P0002'; end if;
    return n;

  elsif p_kind = 'question' then
    update public.questions
       set deleted_at = now(), status = 'archived', updated_at = now()
     where id = p_id and deleted_at is null;
    if not found then raise exception 'question_not_found' using errcode = 'P0002'; end if;
    return 0;

  elsif p_kind = 'monster' then
    update public.monsters
       set deleted_at = now(), enabled = false, updated_at = now()
     where id = p_id and deleted_at is null;
    if not found then raise exception 'monster_not_found' using errcode = 'P0002'; end if;
    return 0;

  elsif p_kind = 'school' then
    update public.schools
       set deleted_at = now(), archived = true
     where id = p_id and deleted_at is null;
    if not found then raise exception 'school_not_found' using errcode = 'P0002'; end if;
    return 0;

  elsif p_kind = 'teacher' then
    update public.teachers
       set deleted_at = now(), disabled = true
     where user_id = p_id and deleted_at is null;
    if not found then raise exception 'teacher_not_found' using errcode = 'P0002'; end if;
    return 0;
  end if;

  raise exception 'bad_kind' using errcode = '22023';
end $$;

-- =====================================================================
-- ٤) تبويبات الطلبة والفصول والإحصاءات
-- =====================================================================
create or replace function public.admin_students_list(p_limit integer default 300)
returns table (
  student_id uuid, display_name text, class_id uuid, class_code text, class_name text,
  teacher_name text, attempts bigint, correct bigint, last_seen timestamptz, joined_at timestamptz, mastered bigint
)
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform public.admin_guard();
  return query
    select s.id, s.display_name, s.class_id, c.code, c.name, t.full_name,
           coalesce(a.n, 0), coalesce(a.ok, 0), s.last_seen, s.joined_at, coalesce(m.n, 0)
      from public.students s
      join public.classes c on c.id = s.class_id
      left join public.teachers t on t.user_id = c.teacher_id
      left join (select student_id, count(*) n, count(*) filter (where ok) ok
                   from public.attempts group by 1) a on a.student_id = s.id
      left join (select student_id, count(*) n from public.mastery
                  where stamped group by 1) m on m.student_id = s.id
     order by coalesce(s.last_seen, s.joined_at) desc
     limit greatest(1, least(coalesce(p_limit, 300), 1000));
end $$;

create or replace function public.admin_classes_list()
returns table (
  class_id uuid, code text, name text, teacher_name text, school_name text,
  students bigint, attempts bigint, created_at timestamptz, archived boolean
)
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform public.admin_guard();
  return query
    select c.id, c.code, c.name, t.full_name, sc.name,
           coalesce(st.n, 0), coalesce(at.n, 0), c.created_at, c.archived
      from public.classes c
      left join public.teachers t on t.user_id = c.teacher_id
      left join public.schools sc on sc.id = c.school_id
      left join (select class_id, count(*) n from public.students group by 1) st on st.class_id = c.id
      left join (select s.class_id, count(*) n from public.attempts a
                   join public.students s on s.id = a.student_id group by 1) at on at.class_id = c.id
     order by c.created_at desc;
end $$;

create or replace function public.admin_stats()
returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare out jsonb;
begin
  perform public.admin_guard();
  select jsonb_build_object(
    'attempts', (select count(*) from public.attempts),
    'students', (select count(*) from public.students),
    'classes', (select count(*) from public.classes where not archived),
    'docs', (select count(*) from public.docs where deleted_at is null),
    'questions', (select count(*) from public.questions where deleted_at is null),
    'accuracy', (select case when count(*) = 0 then null
                             else round(100.0 * count(*) filter (where ok) / count(*)) end
                   from public.attempts),
    'active_7d', (select count(distinct student_id) from public.attempts
                   where at >= now() - interval '7 days'),
    'by_day', coalesce((
      select jsonb_agg(x order by x.d) from (
        select to_char(d.day, 'YYYY-MM-DD') as d, coalesce(t.n, 0) as n
          from generate_series(current_date - 13, current_date, interval '1 day') as d(day)
          left join (select date_trunc('day', at)::date as day, count(*) n
                       from public.attempts
                      where at >= current_date - 13 group by 1) t on t.day = d.day::date
      ) x), '[]'::jsonb),
    'hardest', coalesce((
      select jsonb_agg(y order by y.pct, y.tries desc) from (
        select a.question_id, max(a.q_text) as q_text, d.slug, d.title,
               count(*) as tries,
               round(100.0 * count(*) filter (where a.ok) / count(*)) as pct
          from public.attempts a
          left join public.docs d on d.slug = a.doc_id
         where a.question_id is not null
         group by a.question_id, d.slug, d.title
        having count(*) >= 3
         order by pct asc, tries desc
         limit 10
      ) y), '[]'::jsonb),
    'top_classes', coalesce((
      select jsonb_agg(z) from (
        select c.code, c.name, count(distinct s.id) as students, count(a.id) as attempts
          from public.classes c
          join public.students s on s.class_id = c.id
          left join public.attempts a on a.student_id = s.id
         group by c.id, c.code, c.name
         order by count(a.id) desc, count(distinct s.id) desc
         limit 8
      ) z), '[]'::jsonb)
  ) into out;
  return out;
end $$;

-- =====================================================================
-- ٥) الصلاحيات للدوال الجديدة
-- =====================================================================
revoke all on function public.admin_docs_list() from public, anon;
grant execute on function public.admin_docs_list() to authenticated;
revoke all on function public.admin_questions_list(uuid) from public, anon;
grant execute on function public.admin_questions_list(uuid) to authenticated;
revoke all on function public.admin_schools_list() from public, anon;
grant execute on function public.admin_schools_list() to authenticated;
revoke all on function public.admin_monsters_list() from public, anon;
grant execute on function public.admin_monsters_list() to authenticated;
revoke all on function public.admin_soft_delete(text,uuid) from public, anon;
grant execute on function public.admin_soft_delete(text,uuid) to authenticated;
revoke all on function public.admin_students_list(integer) from public, anon;
grant execute on function public.admin_students_list(integer) to authenticated;
revoke all on function public.admin_classes_list() from public, anon;
grant execute on function public.admin_classes_list() to authenticated;
revoke all on function public.admin_stats() from public, anon;
grant execute on function public.admin_stats() to authenticated;
