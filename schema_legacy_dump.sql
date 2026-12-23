-- =====================================================================
-- مدينة العلم — مخطط القاعدة الكامل (public)
-- تم التصدير من القاعدة الحية: 2026-12-22 16:58 UTC
-- =====================================================================

create extension if not exists pgcrypto;
create extension if not exists "uuid-ossp";

create table if not exists public.admins (
  user_id uuid not null,
  note text,
  created_at timestamp with time zone default now() not null
);

create table if not exists public.attempts (
  id bigint generated always as identity not null,
  student_id uuid not null,
  doc_id text not null,
  question_id text,
  q_text text,
  ok boolean not null,
  ms integer,
  client_id text not null,
  at timestamp with time zone default now() not null
);

create table if not exists public.classes (
  id uuid default gen_random_uuid() not null,
  code text not null,
  name text not null,
  teacher_id uuid not null,
  created_at timestamp with time zone default now() not null,
  archived boolean default false not null,
  school_id uuid
);

create table if not exists public.curriculum_book_docs (
  book_id text not null,
  doc_id text not null,
  "position" integer default 0 not null
);

create table if not exists public.curriculum_books (
  id text not null,
  tab_id text not null,
  name text not null,
  sub text,
  icon text,
  note text,
  is_ref boolean default false not null,
  sort integer default 0 not null,
  active boolean default true not null,
  updated_at timestamp with time zone default now() not null
);

create table if not exists public.curriculum_tabs (
  id text not null,
  name text not null,
  sub text,
  icon text,
  sort integer default 0 not null,
  active boolean default true not null,
  updated_at timestamp with time zone default now() not null
);

create table if not exists public.device_conflicts (
  id bigint generated always as identity not null,
  student_id uuid not null,
  at timestamp with time zone default now() not null,
  resolved boolean default false not null
);

create table if not exists public.docs (
  id uuid default gen_random_uuid() not null,
  slug text not null,
  title text not null,
  subject text,
  grade integer,
  order_index integer default 0 not null,
  body jsonb default '{}'::jsonb not null,
  status text default 'draft'::text not null,
  review_state text default 'pending'::text not null,
  reviewed_by uuid,
  reviewed_at timestamp with time zone,
  created_at timestamp with time zone default now() not null,
  updated_at timestamp with time zone default now() not null,
  deleted_at timestamp with time zone
);

create table if not exists public.login_attempts (
  id bigint generated always as identity not null,
  key_hash text not null,
  ok boolean not null,
  at timestamp with time zone default now() not null
);

create table if not exists public.login_locks (
  key_hash text not null,
  until timestamp with time zone not null,
  reason text
);

create table if not exists public.mastery (
  student_id uuid not null,
  doc_id text not null,
  stamped boolean default false not null,
  attempts integer default 0 not null,
  correct integer default 0 not null,
  updated_at timestamp with time zone default now() not null
);

create table if not exists public.monsters (
  id uuid default gen_random_uuid() not null,
  slug text not null,
  name text not null,
  enabled boolean default false not null,
  power integer default 1 not null,
  notes text,
  updated_at timestamp with time zone default now() not null,
  deleted_at timestamp with time zone,
  level integer default 1 not null,
  attribute text,
  mode text,
  settings jsonb default '{}'::jsonb not null
);

create table if not exists public.plans (
  id uuid default gen_random_uuid() not null,
  name text not null,
  max_students integer,
  price_egp integer default 0 not null,
  duration_days integer default 30 not null,
  active boolean default true not null,
  sort integer default 0 not null,
  created_at timestamp with time zone default now() not null
);

create table if not exists public.questions (
  id uuid default gen_random_uuid() not null,
  doc_id uuid not null,
  order_index integer default 0 not null,
  prompt text not null,
  choices jsonb default '[]'::jsonb not null,
  answer_index integer,
  explanation text,
  status text default 'draft'::text not null,
  review_state text default 'pending'::text not null,
  reviewed_by uuid,
  reviewed_at timestamp with time zone,
  created_at timestamp with time zone default now() not null,
  updated_at timestamp with time zone default now() not null,
  level text,
  deleted_at timestamp with time zone
);

create table if not exists public.recovery_throttle (
  class_id uuid not null,
  fails integer default 0 not null,
  window_start timestamp with time zone default now() not null
);

create table if not exists public.schools (
  id uuid default gen_random_uuid() not null,
  name text not null,
  archived boolean default false not null,
  created_at timestamp with time zone default now() not null,
  deleted_at timestamp with time zone
);

create table if not exists public.student_state (
  student_id uuid not null,
  state jsonb not null,
  rev bigint default 1 not null,
  updated_at timestamp with time zone default now() not null
);

create table if not exists public.students (
  id uuid default gen_random_uuid() not null,
  class_id uuid not null,
  display_name text not null,
  device_hash text,
  token_hash text not null,
  recovery_hash text,
  joined_at timestamp with time zone default now() not null,
  last_seen timestamp with time zone,
  phone text,
  deleted_at timestamp with time zone,
  code_hash text,
  code_set_at timestamp with time zone,
  device_bound_at timestamp with time zone
);

create table if not exists public.teacher_subscriptions (
  id uuid default gen_random_uuid() not null,
  teacher_id uuid not null,
  plan_id uuid not null,
  status text default 'pending'::text not null,
  starts_at timestamp with time zone,
  expires_at timestamp with time zone,
  amount_egp integer default 0 not null,
  payment_ref text,
  created_by uuid,
  created_at timestamp with time zone default now() not null
);

create table if not exists public.teachers (
  user_id uuid not null,
  school_id uuid,
  full_name text,
  disabled boolean default false not null,
  created_at timestamp with time zone default now() not null,
  uid text,
  deleted_at timestamp with time zone
);

alter table public.admins add constraint admins_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.admins add constraint admins_pkey PRIMARY KEY (user_id);
alter table public.attempts add constraint attempts_ms_check CHECK (((ms IS NULL) OR ((ms >= 0) AND (ms <= 3600000))));
alter table public.attempts add constraint attempts_student_id_fkey FOREIGN KEY (student_id) REFERENCES students(id) ON DELETE CASCADE;
alter table public.attempts add constraint attempts_pkey PRIMARY KEY (id);
alter table public.attempts add constraint attempts_student_id_client_id_key UNIQUE (student_id, client_id);
alter table public.classes add constraint classes_code_check CHECK ((code ~ '^[0-9A-Z]{6}$'::text));
alter table public.classes add constraint classes_name_check CHECK (((char_length(name) >= 1) AND (char_length(name) <= 80)));
alter table public.classes add constraint classes_school_id_fkey FOREIGN KEY (school_id) REFERENCES schools(id) ON DELETE SET NULL;
alter table public.classes add constraint classes_teacher_id_fkey FOREIGN KEY (teacher_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.classes add constraint classes_pkey PRIMARY KEY (id);
alter table public.classes add constraint classes_code_key UNIQUE (code);
alter table public.curriculum_book_docs add constraint curriculum_book_docs_book_id_fkey FOREIGN KEY (book_id) REFERENCES curriculum_books(id) ON DELETE CASCADE;
alter table public.curriculum_book_docs add constraint curriculum_book_docs_pkey PRIMARY KEY (book_id, doc_id);
alter table public.curriculum_books add constraint curriculum_books_tab_id_fkey FOREIGN KEY (tab_id) REFERENCES curriculum_tabs(id) ON DELETE CASCADE;
alter table public.curriculum_books add constraint curriculum_books_pkey PRIMARY KEY (id);
alter table public.curriculum_tabs add constraint curriculum_tabs_pkey PRIMARY KEY (id);
alter table public.device_conflicts add constraint device_conflicts_student_id_fkey FOREIGN KEY (student_id) REFERENCES students(id) ON DELETE CASCADE;
alter table public.device_conflicts add constraint device_conflicts_pkey PRIMARY KEY (id);
alter table public.docs add constraint docs_review_state_check CHECK ((review_state = ANY (ARRAY['pending'::text, 'approved'::text, 'rejected'::text])));
alter table public.docs add constraint docs_status_check CHECK ((status = ANY (ARRAY['draft'::text, 'published'::text, 'archived'::text])));
alter table public.docs add constraint docs_title_check CHECK (((char_length(title) >= 1) AND (char_length(title) <= 200)));
alter table public.docs add constraint docs_reviewed_by_fkey FOREIGN KEY (reviewed_by) REFERENCES auth.users(id);
alter table public.docs add constraint docs_pkey PRIMARY KEY (id);
alter table public.docs add constraint docs_slug_key UNIQUE (slug);
alter table public.login_attempts add constraint login_attempts_pkey PRIMARY KEY (id);
alter table public.login_locks add constraint login_locks_pkey PRIMARY KEY (key_hash);
alter table public.mastery add constraint mastery_student_id_fkey FOREIGN KEY (student_id) REFERENCES students(id) ON DELETE CASCADE;
alter table public.mastery add constraint mastery_pkey PRIMARY KEY (student_id, doc_id);
alter table public.monsters add constraint monsters_level_range CHECK (((level >= 1) AND (level <= 99)));
alter table public.monsters add constraint monsters_power_check CHECK (((power >= 0) AND (power <= 100)));
alter table public.monsters add constraint monsters_pkey PRIMARY KEY (id);
alter table public.monsters add constraint monsters_slug_key UNIQUE (slug);
alter table public.plans add constraint plans_duration_days_check CHECK (((duration_days >= 1) AND (duration_days <= 3650)));
alter table public.plans add constraint plans_price_egp_check CHECK ((price_egp >= 0));
alter table public.plans add constraint plans_pkey PRIMARY KEY (id);
alter table public.questions add constraint questions_level_shape CHECK (((level IS NULL) OR ((char_length(level) >= 1) AND (char_length(level) <= 20))));
alter table public.questions add constraint questions_prompt_check CHECK (((char_length(prompt) >= 1) AND (char_length(prompt) <= 500)));
alter table public.questions add constraint questions_review_state_check CHECK ((review_state = ANY (ARRAY['pending'::text, 'approved'::text, 'rejected'::text])));
alter table public.questions add constraint questions_status_check CHECK ((status = ANY (ARRAY['draft'::text, 'published'::text, 'archived'::text])));
alter table public.questions add constraint questions_doc_id_fkey FOREIGN KEY (doc_id) REFERENCES docs(id) ON DELETE CASCADE;
alter table public.questions add constraint questions_reviewed_by_fkey FOREIGN KEY (reviewed_by) REFERENCES auth.users(id);
alter table public.questions add constraint questions_pkey PRIMARY KEY (id);
alter table public.recovery_throttle add constraint recovery_throttle_class_id_fkey FOREIGN KEY (class_id) REFERENCES classes(id) ON DELETE CASCADE;
alter table public.recovery_throttle add constraint recovery_throttle_pkey PRIMARY KEY (class_id);
alter table public.schools add constraint schools_name_check CHECK (((char_length(name) >= 1) AND (char_length(name) <= 120)));
alter table public.schools add constraint schools_pkey PRIMARY KEY (id);
alter table public.student_state add constraint student_state_student_id_fkey FOREIGN KEY (student_id) REFERENCES students(id) ON DELETE CASCADE;
alter table public.student_state add constraint student_state_pkey PRIMARY KEY (student_id);
alter table public.students add constraint students_display_name_check CHECK (((char_length(display_name) >= 1) AND (char_length(display_name) <= 40)));
alter table public.students add constraint students_phone_shape CHECK (((phone IS NULL) OR (phone ~ '^[0-9]{8,15}$'::text)));
alter table public.students add constraint students_class_id_fkey FOREIGN KEY (class_id) REFERENCES classes(id) ON DELETE CASCADE;
alter table public.students add constraint students_pkey PRIMARY KEY (id);
alter table public.teacher_subscriptions add constraint teacher_subscriptions_status_check CHECK ((status = ANY (ARRAY['pending'::text, 'active'::text, 'expired'::text, 'cancelled'::text])));
alter table public.teacher_subscriptions add constraint teacher_subscriptions_created_by_fkey FOREIGN KEY (created_by) REFERENCES auth.users(id);
alter table public.teacher_subscriptions add constraint teacher_subscriptions_plan_id_fkey FOREIGN KEY (plan_id) REFERENCES plans(id);
alter table public.teacher_subscriptions add constraint teacher_subscriptions_teacher_id_fkey FOREIGN KEY (teacher_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.teacher_subscriptions add constraint teacher_subscriptions_pkey PRIMARY KEY (id);
alter table public.teachers add constraint teachers_uid_shape CHECK (((uid IS NULL) OR (uid ~ '^TCH-[2-9A-HJ-NP-Z]{5}$'::text)));
alter table public.teachers add constraint teachers_school_id_fkey FOREIGN KEY (school_id) REFERENCES schools(id) ON DELETE SET NULL;
alter table public.teachers add constraint teachers_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.teachers add constraint teachers_pkey PRIMARY KEY (user_id);

CREATE INDEX attempts_class_q_idx ON public.attempts USING btree (doc_id, question_id);
CREATE INDEX attempts_doc_idx ON public.attempts USING btree (student_id, doc_id);
CREATE INDEX attempts_student_idx ON public.attempts USING btree (student_id, at DESC);
CREATE INDEX classes_teacher_idx ON public.classes USING btree (teacher_id);
CREATE INDEX curriculum_books_tab_idx ON public.curriculum_books USING btree (tab_id, sort);
CREATE INDEX docs_order_idx ON public.docs USING btree (order_index, created_at);
CREATE INDEX login_attempts_key_idx ON public.login_attempts USING btree (key_hash, at DESC);
CREATE INDEX questions_doc_idx ON public.questions USING btree (doc_id, order_index);
CREATE UNIQUE INDEX students_class_device_uidx ON public.students USING btree (class_id, device_hash) WHERE (device_hash IS NOT NULL);
CREATE INDEX students_class_idx ON public.students USING btree (class_id);
CREATE UNIQUE INDEX students_class_name_uniq ON public.students USING btree (class_id, lower(display_name)) WHERE (deleted_at IS NULL);
CREATE UNIQUE INDEX students_class_recovery_uidx ON public.students USING btree (class_id, recovery_hash) WHERE (recovery_hash IS NOT NULL);
CREATE INDEX students_phone_lookup_idx ON public.students USING btree (phone) WHERE ((phone IS NOT NULL) AND (deleted_at IS NULL));
CREATE INDEX subs_status_idx ON public.teacher_subscriptions USING btree (status);
CREATE INDEX subs_teacher_idx ON public.teacher_subscriptions USING btree (teacher_id, created_at DESC);
CREATE UNIQUE INDEX teachers_uid_uniq ON public.teachers USING btree (uid);

CREATE OR REPLACE FUNCTION public.admin_activate_subscription(p_sub_id uuid, p_days integer DEFAULT NULL::integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  uid uuid := public.admin_guard();
  s public.teacher_subscriptions;
  p public.plans;
  v_days integer;
begin
  select * into s from public.teacher_subscriptions where id = p_sub_id;
  if s.id is null then
    raise exception 'subscription_not_found' using errcode = 'P0002';
  end if;
  select * into p from public.plans where id = s.plan_id;
  v_days := coalesce(p_days, p.duration_days, 30);

  update public.teacher_subscriptions
     set status = 'active',
         starts_at = now(),
         expires_at = now() + make_interval(days => v_days),
         created_by = coalesce(created_by, uid)
   where id = p_sub_id
   returning * into s;

  -- أي اشتراك سابق شغّال لنفس المعلم بيتقفل
  update public.teacher_subscriptions
     set status = 'expired'
   where teacher_id = s.teacher_id and id <> s.id and status = 'active';

  return jsonb_build_object('ok', true, 'subscription_id', s.id, 'expires_at', s.expires_at);
end $function$
;

CREATE OR REPLACE FUNCTION public.admin_classes_list()
 RETURNS TABLE(class_id uuid, code text, name text, teacher_name text, school_name text, students bigint, attempts bigint, created_at timestamp with time zone, archived boolean)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  perform public.admin_guard();
  return query
  select c.id, c.code, c.name, t.full_name, sc.name,
         coalesce(st.n, 0), coalesce(at.n, 0), c.created_at, c.archived
    from public.classes c
    left join public.teachers t on t.user_id = c.teacher_id
    left join public.schools sc on sc.id = c.school_id
    left join (select x.class_id, count(*) n from public.students x group by x.class_id) st on st.class_id = c.id
    left join (select s.class_id, count(*) n from public.attempts a join public.students s on s.id = a.student_id group by s.class_id) at on at.class_id = c.id
   order by c.created_at desc;
end $function$
;

CREATE OR REPLACE FUNCTION public.admin_create_student(p_class_id uuid, p_name text, p_phone text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select public.teacher_create_student(p_class_id, p_name, p_phone);
$function$
;

CREATE OR REPLACE FUNCTION public.admin_curriculum()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  perform public.admin_guard();
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', t.id, 'name', t.name, 'sub', t.sub, 'icon', t.icon,
             'sort', t.sort, 'active', t.active,
             'books', coalesce((
                select jsonb_agg(jsonb_build_object(
                         'id', b.id, 'tab', b.tab_id, 'name', b.name, 'sub', b.sub,
                         'icon', b.icon, 'note', b.note, 'is_ref', b.is_ref,
                         'sort', b.sort, 'active', b.active,
                         'docs', coalesce((
                            select jsonb_agg(jsonb_build_object(
                                     'slug', l.doc_id,
                                     'title', d.title,
                                     'exists', d.id is not null)
                                   order by l.position)
                              from public.curriculum_book_docs l
                              left join public.docs d on d.slug = l.doc_id and d.deleted_at is null
                             where l.book_id = b.id), '[]'::jsonb))
                       order by b.sort, b.name)
                from public.curriculum_books b where b.tab_id = t.id), '[]'::jsonb))
           order by t.sort, t.name)
      from public.curriculum_tabs t), '[]'::jsonb);
end $function$
;

CREATE OR REPLACE FUNCTION public.admin_curriculum_book_delete(p_id text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  perform public.admin_guard();
  delete from public.curriculum_books where id = p_id;
  return jsonb_build_object('ok', true);
end $function$
;

CREATE OR REPLACE FUNCTION public.admin_curriculum_book_save(p_id text, p_tab text, p_name text, p_sub text, p_icon text, p_note text, p_is_ref boolean, p_sort integer, p_active boolean, p_docs text[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_id text := btrim(coalesce(p_id, ''));
  v_name text := btrim(coalesce(p_name, ''));
  v_tab text := btrim(coalesce(p_tab, ''));
  v_pos integer := 0;
  v_doc text;
begin
  perform public.admin_guard();
  if v_id = '' then
    raise exception 'missing_id' using errcode = '22023';
  end if;
  if char_length(v_name) < 1 then
    raise exception 'missing_name' using errcode = '22023';
  end if;
  if not exists (select 1 from public.curriculum_tabs where id = v_tab) then
    raise exception 'tab_not_found' using errcode = 'P0002';
  end if;
  insert into public.curriculum_books (id, tab_id, name, sub, icon, note, is_ref, sort, active, updated_at)
  values (v_id, v_tab, v_name, nullif(btrim(coalesce(p_sub, '')), ''), nullif(btrim(coalesce(p_icon, '')), ''),
          nullif(btrim(coalesce(p_note, '')), ''), coalesce(p_is_ref, false), coalesce(p_sort, 0),
          coalesce(p_active, true), now())
  on conflict (id) do update
     set tab_id = excluded.tab_id, name = excluded.name, sub = excluded.sub, icon = excluded.icon,
         note = excluded.note, is_ref = excluded.is_ref, sort = excluded.sort,
         active = excluded.active, updated_at = now();

  delete from public.curriculum_book_docs where book_id = v_id;
  if p_docs is not null then
    foreach v_doc in array p_docs loop
      v_doc := btrim(coalesce(v_doc, ''));
      if v_doc <> '' then
        insert into public.curriculum_book_docs (book_id, doc_id, position)
        values (v_id, v_doc, v_pos)
        on conflict (book_id, doc_id) do nothing;
        v_pos := v_pos + 1;
      end if;
    end loop;
  end if;
  return jsonb_build_object('ok', true, 'id', v_id, 'docs', v_pos);
end $function$
;

CREATE OR REPLACE FUNCTION public.admin_curriculum_tab_delete(p_id text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  perform public.admin_guard();
  delete from public.curriculum_tabs where id = p_id;
  return jsonb_build_object('ok', true);
end $function$
;

CREATE OR REPLACE FUNCTION public.admin_curriculum_tab_save(p_id text, p_name text, p_sub text, p_icon text, p_sort integer, p_active boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_id text := btrim(coalesce(p_id, ''));
  v_name text := btrim(coalesce(p_name, ''));
begin
  perform public.admin_guard();
  if v_id = '' then
    raise exception 'missing_id' using errcode = '22023';
  end if;
  if char_length(v_name) < 1 then
    raise exception 'missing_name' using errcode = '22023';
  end if;
  insert into public.curriculum_tabs (id, name, sub, icon, sort, active, updated_at)
  values (v_id, v_name, nullif(btrim(coalesce(p_sub, '')), ''), nullif(btrim(coalesce(p_icon, '')), ''),
          coalesce(p_sort, 0), coalesce(p_active, true), now())
  on conflict (id) do update
     set name = excluded.name, sub = excluded.sub, icon = excluded.icon,
         sort = excluded.sort, active = excluded.active, updated_at = now();
  return jsonb_build_object('ok', true, 'id', v_id);
end $function$
;

CREATE OR REPLACE FUNCTION public.admin_doc_delete(p_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  perform public.admin_guard();
  delete from public.docs where id = p_id;
  return found;
end $function$
;

CREATE OR REPLACE FUNCTION public.admin_doc_save(p_id uuid, p_slug text, p_title text, p_subject text, p_grade integer, p_order integer, p_body jsonb, p_status text)
 RETURNS docs
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  uid uuid := public.admin_guard();
  d public.docs;
begin
  if p_id is null then
    insert into public.docs (slug, title, subject, grade, order_index, body, status)
    values (p_slug, p_title, p_subject, p_grade, coalesce(p_order, 0), coalesce(p_body, '{}'::jsonb), coalesce(p_status, 'draft'))
    returning * into d;
  else
    update public.docs
       set slug = coalesce(p_slug, slug),
           title = coalesce(p_title, title),
           subject = coalesce(p_subject, subject),
           grade = coalesce(p_grade, grade),
           order_index = coalesce(p_order, order_index),
           body = coalesce(p_body, body),
           status = coalesce(p_status, status),
           updated_at = now()
     where id = p_id
     returning * into d;
    if d.id is null then raise exception 'doc_not_found' using errcode = 'P0002'; end if;
  end if;
  return d;
end $function$
;

CREATE OR REPLACE FUNCTION public.admin_docs_list()
 RETURNS SETOF docs
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  perform public.admin_guard();
  return query select * from public.docs where deleted_at is null order by order_index, created_at;
end $function$
;

CREATE OR REPLACE FUNCTION public.admin_guard()
 RETURNS uuid
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  uid uuid := auth.uid();
begin
  if uid is null then
    raise exception 'not_signed_in' using errcode = '28000';
  end if;
  if not public.is_admin() then
    raise exception 'not_admin' using errcode = '42501';
  end if;
  return uid;
end $function$
;

CREATE OR REPLACE FUNCTION public.admin_monster_save(p_id uuid, p_slug text, p_level integer, p_enabled boolean, p_power integer, p_attribute text, p_mode text, p_gold integer, p_notes text)
 RETURNS monsters
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  m public.monsters;
  v_level integer := greatest(1, least(coalesce(p_level, 1), 99));
begin
  perform public.admin_guard();
  if p_id is null then
    insert into public.monsters (slug, name, level, attribute, mode, enabled, power, settings, notes)
    values (p_slug, 'وحش مستوى ' || v_level, v_level, p_attribute, p_mode,
            coalesce(p_enabled, false), coalesce(p_power, 1),
            jsonb_build_object('gold', coalesce(p_gold, 0)), p_notes)
    returning * into m;
  else
    update public.monsters
       set slug = coalesce(p_slug, slug),
           level = v_level,
           name = 'وحش مستوى ' || v_level,
           attribute = coalesce(p_attribute, attribute),
           mode = coalesce(p_mode, mode),
           enabled = coalesce(p_enabled, enabled),
           power = coalesce(p_power, power),
           settings = case when p_gold is null then settings
                           else settings || jsonb_build_object('gold', p_gold) end,
           notes = coalesce(p_notes, notes),
           updated_at = now()
     where id = p_id
     returning * into m;
    if m.id is null then raise exception 'monster_not_found' using errcode = 'P0002'; end if;
  end if;
  return m;
end $function$
;

CREATE OR REPLACE FUNCTION public.admin_monsters_list()
 RETURNS SETOF monsters
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  perform public.admin_guard();
  return query select * from public.monsters where deleted_at is null order by slug;
end $function$
;

CREATE OR REPLACE FUNCTION public.admin_overview()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare out jsonb;
begin
  perform public.admin_guard();
  select jsonb_build_object(
    'schools', (select count(*) from public.schools where not archived),
    'teachers', (select count(*) from public.teachers where not disabled),
    'classes', (select count(*) from public.classes where not archived),
    'students', (select count(*) from public.students),
    'attempts', (select count(*) from public.attempts),
    'docs_pending', (select count(*) from public.docs where review_state = 'pending'),
    'questions_pending', (select count(*) from public.questions where review_state = 'pending'),
    'docs_published', (select count(*) from public.docs where status = 'published'),
    'weakest', coalesce((
       select jsonb_agg(x) from (
         select a.doc_id, a.question_id, count(*) as tries,
                round(100.0 * count(*) filter (where a.ok) / count(*)) as pct
           from public.attempts a
          where a.question_id is not null
          group by 1,2
         having count(*) >= 3
          order by pct asc, tries desc
          limit 10
       ) x), '[]'::jsonb)
  ) into out;
  return out;
end $function$
;

CREATE OR REPLACE FUNCTION public.admin_plan_save(p_id uuid, p_name text, p_max integer, p_price integer, p_days integer, p_active boolean, p_sort integer)
 RETURNS plans
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  pl public.plans;
begin
  perform public.admin_guard();
  if p_id is null then
    insert into public.plans (name, max_students, price_egp, duration_days, active, sort)
    values (p_name, p_max, coalesce(p_price, 0), coalesce(p_days, 30), coalesce(p_active, true), coalesce(p_sort, 0))
    returning * into pl;
  else
    update public.plans
       set name = coalesce(p_name, name),
           max_students = p_max,
           price_egp = coalesce(p_price, price_egp),
           duration_days = coalesce(p_days, duration_days),
           active = coalesce(p_active, active),
           sort = coalesce(p_sort, sort)
     where id = p_id
     returning * into pl;
    if pl.id is null then raise exception 'plan_not_found' using errcode = 'P0002'; end if;
  end if;
  return pl;
end $function$
;

CREATE OR REPLACE FUNCTION public.admin_publish(p_kind text, p_id uuid, p_on boolean)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  perform public.admin_guard();
  if p_kind = 'doc' then
    update public.docs set status = case when p_on then 'published' else 'draft' end where id = p_id;
  elsif p_kind = 'question' then
    update public.questions set status = case when p_on then 'published' else 'draft' end where id = p_id;
  else
    raise exception 'bad_kind' using errcode = '22023';
  end if;
  if not found then raise exception 'not_found' using errcode = 'P0002'; end if;
  return case when p_on then 'published' else 'draft' end;
end $function$
;

CREATE OR REPLACE FUNCTION public.admin_question_delete(p_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  perform public.admin_guard();
  delete from public.questions where id = p_id;
  return found;
end $function$
;

CREATE OR REPLACE FUNCTION public.admin_question_levels(p_rows jsonb)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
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
end $function$
;

CREATE OR REPLACE FUNCTION public.admin_question_save(p_id uuid, p_doc_id uuid, p_order integer, p_prompt text, p_choices jsonb, p_answer integer, p_explanation text, p_status text, p_level text)
 RETURNS questions
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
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
end $function$
;

CREATE OR REPLACE FUNCTION public.admin_question_set_level(p_id uuid, p_level text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  perform public.admin_guard();
  update public.questions
     set level = nullif(btrim(coalesce(p_level, '')), ''), updated_at = now()
   where id = p_id;
  if not found then raise exception 'question_not_found' using errcode = 'P0002'; end if;
  return p_level;
end $function$
;

CREATE OR REPLACE FUNCTION public.admin_questions_list(p_doc_id uuid)
 RETURNS SETOF questions
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  perform public.admin_guard();
  return query select * from public.questions
                where doc_id = p_doc_id and deleted_at is null
                order by order_index, created_at;
end $function$
;

CREATE OR REPLACE FUNCTION public.admin_review(p_kind text, p_id uuid, p_state text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  uid uuid := public.admin_guard();
begin
  if p_state not in ('pending','approved','rejected') then
    raise exception 'bad_state' using errcode = '22023';
  end if;

  if p_kind = 'doc' then
    update public.docs
       set review_state = p_state, reviewed_by = uid, reviewed_at = now(), updated_at = now()
     where id = p_id;
    if not found then raise exception 'doc_not_found' using errcode = 'P0002'; end if;
  elsif p_kind = 'question' then
    update public.questions
       set review_state = p_state, reviewed_by = uid, reviewed_at = now(), updated_at = now()
     where id = p_id;
    if not found then raise exception 'question_not_found' using errcode = 'P0002'; end if;
  else
    raise exception 'bad_kind' using errcode = '22023';
  end if;
  return p_state;
end $function$
;


CREATE OR REPLACE FUNCTION public.admin_school_save(p_id uuid, p_name text, p_archived boolean)
 RETURNS schools
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare s public.schools;
begin
  perform public.admin_guard();
  if p_id is null then
    insert into public.schools (name) values (p_name) returning * into s;
  else
    update public.schools
       set name = coalesce(p_name, name), archived = coalesce(p_archived, archived)
     where id = p_id returning * into s;
    if s.id is null then raise exception 'school_not_found' using errcode = 'P0002'; end if;
  end if;
  return s;
end $function$
;

CREATE OR REPLACE FUNCTION public.admin_schools_list()
 RETURNS SETOF schools
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  perform public.admin_guard();
  return query select * from public.schools where deleted_at is null order by created_at;
end $function$
;

CREATE OR REPLACE FUNCTION public.admin_soft_delete(p_kind text, p_id uuid)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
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
end $function$
;

CREATE OR REPLACE FUNCTION public.admin_stats()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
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
end $function$
;

CREATE OR REPLACE FUNCTION public.admin_students_list(p_limit integer DEFAULT 300)
 RETURNS TABLE(student_id uuid, display_name text, class_id uuid, class_code text, class_name text, teacher_name text, attempts bigint, correct bigint, last_seen timestamp with time zone, joined_at timestamp with time zone, mastered bigint)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  perform public.admin_guard();
  return query
  select s.id, s.display_name, s.class_id, c.code, c.name, t.full_name,
         coalesce(a.n, 0), coalesce(a.ok, 0), s.last_seen, s.joined_at, coalesce(m.n, 0)
    from public.students s
    join public.classes c on c.id = s.class_id
    left join public.teachers t on t.user_id = c.teacher_id
    left join (select x.student_id, count(*) n, count(*) filter (where x.ok) ok from public.attempts x group by x.student_id) a on a.student_id = s.id
    left join (select y.student_id, count(*) n from public.mastery y where y.stamped group by y.student_id) m on m.student_id = s.id
   order by coalesce(s.last_seen, s.joined_at) desc
   limit greatest(1, least(coalesce(p_limit, 300), 1000));
end $function$
;

CREATE OR REPLACE FUNCTION public.admin_subscriptions_list()
 RETURNS TABLE(subscription_id uuid, teacher_id uuid, teacher_name text, teacher_uid text, plan_name text, status text, amount_egp integer, starts_at timestamp with time zone, expires_at timestamp with time zone, days_left integer, students integer, max_students integer, created_at timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  perform public.admin_guard();
  return query
    select ts.id, ts.teacher_id,
           coalesce(t.full_name, u.email::text),
           coalesce(t.uid, ''),
           p.name, ts.status, ts.amount_egp,
           ts.starts_at, ts.expires_at,
           case when ts.expires_at is null then null
                else greatest(0, ceil(extract(epoch from (ts.expires_at - now())) / 86400))::int end,
           public.teacher_student_count(ts.teacher_id), p.max_students, ts.created_at
      from public.teacher_subscriptions ts
      left join public.teachers t on t.user_id = ts.teacher_id
      left join auth.users u on u.id = ts.teacher_id
      left join public.plans p on p.id = ts.plan_id
     order by ts.created_at desc;
end $function$
;

CREATE OR REPLACE FUNCTION public.admin_teacher_reserve_uid(p_user_id uuid)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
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
end $function$
;

CREATE OR REPLACE FUNCTION public.admin_teacher_save(p_user_id uuid, p_school_id uuid, p_full_name text, p_disabled boolean)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  perform public.admin_guard();
  insert into public.teachers (user_id, school_id, full_name, disabled)
  values (p_user_id, p_school_id, p_full_name, coalesce(p_disabled, false))
  on conflict (user_id) do update
    set school_id = coalesce(excluded.school_id, public.teachers.school_id),
        full_name = coalesce(excluded.full_name, public.teachers.full_name),
        disabled  = coalesce(p_disabled, public.teachers.disabled);
  return true;
end $function$
;

CREATE OR REPLACE FUNCTION public.admin_teachers_list()
 RETURNS TABLE(user_id uuid, uid text, email text, full_name text, school_id uuid, school_name text, disabled boolean, created_at timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  perform public.admin_guard();
  return query
    select t.user_id, t.uid, u.email::text, t.full_name, t.school_id, s.name, t.disabled, t.created_at
      from public.teachers t
      left join auth.users u on u.id = t.user_id
      left join public.schools s on s.id = t.school_id
     where t.deleted_at is null
     order by t.created_at;
end $function$
;

CREATE OR REPLACE FUNCTION public.auth_student(p_token text)
 RETURNS students
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'pg_temp'
AS $function$
declare
  st public.students;
begin
  if p_token is null or char_length(p_token) < 32 then
    raise exception 'bad_token' using errcode = '28000';
  end if;
  select * into st from public.students where token_hash = public.token_hash(p_token) limit 1;
  if st.id is null then
    raise exception 'bad_token' using errcode = '28000';
  end if;
  return st;
end $function$
;

CREATE OR REPLACE FUNCTION public.bind_device(p_student students, p_device_id text)
 RETURNS students
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'pg_temp'
AS $function$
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
end $function$
;

CREATE OR REPLACE FUNCTION public.class_questions(p_class_id uuid, p_limit integer DEFAULT 40)
 RETURNS TABLE(doc_id text, question_id text, q_text text, attempts bigint, wrong bigint, wrong_pct numeric, students_attempted bigint, students_wrong bigint)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'pg_temp'
AS $function$
begin
  if auth.uid() is null then
    raise exception 'not_signed_in' using errcode = '28000';
  end if;
  if not exists (select 1 from public.classes c
                  where c.id = p_class_id and c.teacher_id = auth.uid()) then
    raise exception 'not_your_class' using errcode = '42501';
  end if;

  return query
  select t.doc_id,
         coalesce(t.question_id, ''),
         max(t.q_text),
         count(*)::bigint,
         count(*) filter (where not t.ok)::bigint,
         round((count(*) filter (where not t.ok))::numeric * 100 / count(*), 1),
         count(distinct t.student_id)::bigint,
         count(distinct t.student_id) filter (where not t.ok)::bigint
    from public.attempts t
    join public.students s on s.id = t.student_id
   where s.class_id = p_class_id
   group by t.doc_id, coalesce(t.question_id, '')
  having count(*) >= 2
   order by (count(*) filter (where not t.ok)) desc, count(*) desc
   limit greatest(1, least(coalesce(p_limit, 40), 200));
end $function$
;

CREATE OR REPLACE FUNCTION public.class_report(p_class_id uuid)
 RETURNS TABLE(student_id uuid, display_name text, joined_at timestamp with time zone, last_seen timestamp with time zone, attempts bigint, correct bigint, accuracy numeric, docs_started bigint, docs_stamped bigint, mastery_pct numeric)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'pg_temp'
AS $function$
begin
  if auth.uid() is null then
    raise exception 'not_signed_in' using errcode = '28000';
  end if;
  if not exists (select 1 from public.classes c
                  where c.id = p_class_id and c.teacher_id = auth.uid()) then
    raise exception 'not_your_class' using errcode = '42501';
  end if;

  return query
  select s.id, s.display_name, s.joined_at, s.last_seen,
         coalesce(a.total, 0)::bigint,
         coalesce(a.correct, 0)::bigint,
         case when coalesce(a.total, 0) = 0 then 0::numeric
              else round((a.correct::numeric * 100) / a.total, 1) end,
         coalesce(m.started, 0)::bigint,
         coalesce(m.stamped, 0)::bigint,
         case when coalesce(m.started, 0) = 0 then 0::numeric
              else round((m.stamped::numeric * 100) / m.started, 1) end
    from public.students s
    left join lateral (
      select count(*) as total, count(*) filter (where ok) as correct
        from public.attempts t where t.student_id = s.id
    ) a on true
    left join lateral (
      select count(*) filter (where stamped) as stamped, count(*) as started
        from public.mastery mm where mm.student_id = s.id
    ) m on true
   where s.class_id = p_class_id
   order by s.joined_at, s.display_name;
end $function$
;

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
begin
  if uid is null then
    raise exception 'not_signed_in' using errcode = '28000';
  end if;
  if char_length(clean) < 1 then clean := 'فصل جديد'; end if;

  insert into public.classes (code, name, teacher_id)
  values (public.mk_class_code(), left(clean, 80), uid)
  returning * into c;

  return jsonb_build_object('class_id', c.id, 'code', c.code, 'name', c.name);
end $function$
;

CREATE OR REPLACE FUNCTION public.curriculum_public()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', t.id, 'name', t.name, 'sub', t.sub, 'icon', t.icon, 'sort', t.sort,
           'books', coalesce((
              select jsonb_agg(jsonb_build_object(
                       'id', b.id, 'name', b.name, 'sub', b.sub, 'icon', b.icon,
                       'note', b.note, 'is_ref', b.is_ref, 'sort', b.sort,
                       'docs', coalesce((
                          select jsonb_agg(l.doc_id order by l.position)
                            from public.curriculum_book_docs l
                            join public.docs d on d.slug = l.doc_id
                             and d.deleted_at is null and d.status = 'published' and d.review_state = 'approved'
                           where l.book_id = b.id), '[]'::jsonb))
                    order by b.sort, b.name)
               from public.curriculum_books b where b.tab_id = t.id and b.active), '[]'::jsonb))
         order by t.sort, t.name), '[]'::jsonb)
    from public.curriculum_tabs t
   where t.active;
$function$
;

CREATE OR REPLACE FUNCTION public.get_state(p_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'pg_temp'
AS $function$
declare
  st public.students;
  out_state jsonb;
  out_rev bigint;
  c public.classes;
begin
  st := public.auth_student(p_token);
  select state, rev into out_state, out_rev from public.student_state where student_id = st.id;
  select * into c from public.classes where id = st.class_id;
  return jsonb_build_object(
    'state', out_state,
    'rev', coalesce(out_rev, 0),
    'display_name', st.display_name,
    'class_name', c.name,
    'class_code', c.code
  );
end $function$
;

CREATE OR REPLACE FUNCTION public.guard_publish()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  if new.status = 'published' and new.review_state <> 'approved' then
    raise exception 'needs_approval' using errcode = '42501';
  end if;
  new.updated_at := now();
  return new;
end $function$
;

CREATE OR REPLACE FUNCTION public.health()
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO 'public', 'extensions', 'pg_temp'
AS $function$
  select jsonb_build_object('ok', true, 'schema_version', '2', 'at', now());
$function$
;

CREATE OR REPLACE FUNCTION public.is_admin()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select exists (select 1 from public.admins a where a.user_id = auth.uid());
$function$
;

CREATE OR REPLACE FUNCTION public.join_class(p_code text, p_device_key text, p_name text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'pg_temp'
AS $function$
declare
  c public.classes;
  st public.students;
  v_dev text := btrim(coalesce(p_device_key, ''));
  v_hash text;
  v_name text := left(btrim(coalesce(p_name, '')), 40);
  v_token text;
  v_rec text;
begin
  if char_length(v_dev) < 8 or char_length(v_dev) > 128 then
    raise exception 'bad_device' using errcode = '22023';
  end if;
  if char_length(v_name) < 1 then
    v_name := 'طالب';
  end if;
  v_hash := public.token_hash(v_dev);

  select * into c from public.classes
   where code = public.norm_code(p_code) and not archived;
  if c.id is null then
    raise exception 'class_not_found' using errcode = 'P0002';
  end if;

  select * into st from public.students where class_id = c.id and device_hash = v_hash;

  if st.id is null then
    -- طالب جديد: بنعمل توكن + كود استرجاع، والكود بيترجع نص صريح مرة واحدة بس.
    v_token := encode(gen_random_bytes(24), 'hex');
    v_rec   := public.mk_recovery_code(c.id);
    insert into public.students (class_id, display_name, device_hash, token_hash, recovery_hash, last_seen)
    values (c.id, v_name, v_hash, public.token_hash(v_token),
            public.recovery_digest(c.id, v_rec), now())
    returning * into st;
  else
    -- نفس الجهاز رجع: توكن جديد، من غير كود استرجاع جديد.
    v_token := encode(gen_random_bytes(24), 'hex');
    update public.students
       set token_hash = public.token_hash(v_token),
           display_name = v_name,
           last_seen = now()
     where id = st.id
     returning * into st;
  end if;

  return jsonb_build_object(
    'student_id', st.id,
    'class_id', st.class_id,
    'class_name', c.name,
    'display_name', st.display_name,
    'token', v_token,
    'recovery_code', v_rec
  );
end $function$
;

CREATE OR REPLACE FUNCTION public.list_classes()
 RETURNS TABLE(class_id uuid, code text, name text, created_at timestamp with time zone, archived boolean, students bigint, last_seen timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'pg_temp'
AS $function$
begin
  if auth.uid() is null then
    raise exception 'not_signed_in' using errcode = '28000';
  end if;

  return query
  select c.id, c.code, c.name, c.created_at, c.archived,
         count(s.id)::bigint,
         max(s.last_seen)
    from public.classes c
    left join public.students s on s.class_id = c.id
   where c.teacher_id = auth.uid()
   group by c.id, c.code, c.name, c.created_at, c.archived
   order by c.archived, c.created_at desc;
end $function$
;

CREATE OR REPLACE FUNCTION public.merge_progress(a jsonb, b jsonb)
 RETURNS jsonb
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select case
    when a is null then b
    when b is null then a
    when jsonb_typeof(a) = 'object' and jsonb_typeof(b) = 'object' then (
      select coalesce(jsonb_object_agg(k, public.merge_progress(a -> k, b -> k)), '{}'::jsonb)
        from (select jsonb_object_keys(a) as k union select jsonb_object_keys(b) as k) ks
    )
    when jsonb_typeof(a) = 'number' and jsonb_typeof(b) = 'number' then
      case when (a #>> '{}')::numeric >= (b #>> '{}')::numeric then a else b end
    when jsonb_typeof(a) = 'boolean' and jsonb_typeof(b) = 'boolean' then
      case when (a #>> '{}')::boolean or (b #>> '{}')::boolean then 'true'::jsonb else 'false'::jsonb end
    when jsonb_typeof(a) = 'array' and jsonb_typeof(b) = 'array' then (
      select coalesce(jsonb_agg(distinct v), '[]'::jsonb)
        from (select jsonb_array_elements(a) as v union select jsonb_array_elements(b) as v) s
    )
    else b
  end
$function$
;

CREATE OR REPLACE FUNCTION public.mk_class_code()
 RETURNS text
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'pg_temp'
AS $function$
declare
  alphabet constant text := '0123456789ABCDEFGHJKMNPQRSTVWXYZ';
  out_code text;
  i int;
begin
  loop
    out_code := '';
    for i in 1..6 loop
      out_code := out_code || substr(alphabet, 1 + floor(random() * length(alphabet))::int, 1);
    end loop;
    exit when not exists (select 1 from public.classes where code = out_code);
  end loop;
  return out_code;
end $function$
;

CREATE OR REPLACE FUNCTION public.mk_recovery_code(p_class_id uuid)
 RETURNS text
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'pg_temp'
AS $function$
declare
  alphabet constant text := '0123456789ABCDEFGHJKMNPQRSTVWXYZ';
  out_code text;
  i int;
  guard int;
begin
  for guard in 1..200 loop
    out_code := '';
    for i in 1..6 loop
      out_code := out_code || substr(alphabet, 1 + floor(random() * length(alphabet))::int, 1);
    end loop;
    if not exists (
      select 1 from public.students s
       where s.class_id = p_class_id
         and s.recovery_hash = public.recovery_digest(p_class_id, out_code)
    ) then
      return out_code;
    end if;
  end loop;
  raise exception 'recovery_code_exhausted' using errcode = '54000';
end $function$
;

CREATE OR REPLACE FUNCTION public.mk_student_code()
 RETURNS text
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'pg_temp'
AS $function$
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
end $function$
;

CREATE OR REPLACE FUNCTION public.norm_code(p text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public', 'extensions', 'pg_temp'
AS $function$
  -- Crockford base32: O→0، I/L→1، وبعدين بنشيل أي حاجة مش حرف أو رقم.
  select regexp_replace(translate(upper(coalesce(p, '')), 'ILO', '110'), '[^0-9A-Z]', '', 'g');
$function$
;

CREATE OR REPLACE FUNCTION public.norm_name(p text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select lower(regexp_replace(btrim(coalesce(p, '')), '\s+', ' ', 'g'));
$function$
;

CREATE OR REPLACE FUNCTION public.norm_student_code(p text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select upper(regexp_replace(coalesce(p, ''), '[^A-Za-z0-9]', '', 'g'));
$function$
;

CREATE OR REPLACE FUNCTION public.phone_digits(p text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select nullif(regexp_replace(coalesce(p, ''), '\D', '', 'g'), '');
$function$
;

CREATE OR REPLACE FUNCTION public.plans_list()
 RETURNS SETOF plans
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select * from public.plans where active order by sort, price_egp;
$function$
;

CREATE OR REPLACE FUNCTION public.push_attempts(p_token text, p_rows jsonb)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'pg_temp'
AS $function$
declare
  st public.students;
  r jsonb;
  n integer := 0;
  v_doc text;
  v_q text;
  v_qtext text;
  v_ok boolean;
  v_ms integer;
  v_cid text;
  v_at timestamptz;
  v_stamped boolean;
begin
  st := public.auth_student(p_token);
  if jsonb_typeof(p_rows) <> 'array' then
    raise exception 'bad_rows' using errcode = '22023';
  end if;

  for r in select * from jsonb_array_elements(p_rows) loop
    v_doc := left(coalesce(r->>'doc_id', ''), 64);
    if v_doc = '' then continue; end if;
    v_q     := left(coalesce(r->>'question_id', ''), 64);
    v_qtext := nullif(left(coalesce(r->>'q_text', ''), 200), '');
    v_ok    := coalesce((r->>'ok')::boolean, false);
    v_ms    := nullif(coalesce(r->>'ms', ''), '')::int;
    v_cid   := left(coalesce(r->>'client_id', ''), 80);
    v_stamped := coalesce((r->>'stamped')::boolean, false);
    if v_cid = '' then
      v_cid := v_doc || ':' || coalesce(v_q, '') || ':' || extract(epoch from now())::bigint::text;
    end if;

    -- وقت السيرفر، بس بنقبل وقت العميل في حدود منطقية (آخر ٧ أيام لحد دلوقتي).
    v_at := least(greatest(coalesce(nullif(r->>'at', '')::timestamptz, now()), now() - interval '7 days'), now());

    insert into public.attempts (student_id, doc_id, question_id, q_text, ok, ms, client_id, at)
    values (st.id, v_doc, nullif(v_q, ''), v_qtext, v_ok, v_ms, v_cid, v_at)
    on conflict (student_id, client_id) do nothing;

    if found then
      n := n + 1;
      insert into public.mastery (student_id, doc_id, stamped, attempts, correct, updated_at)
      values (st.id, v_doc, v_stamped, 1, case when v_ok then 1 else 0 end, now())
      on conflict (student_id, doc_id) do update
        set attempts   = public.mastery.attempts + 1,
            correct    = public.mastery.correct + case when v_ok then 1 else 0 end,
            stamped    = public.mastery.stamped or v_stamped,
            updated_at = now();
    end if;
  end loop;

  update public.students set last_seen = now() where id = st.id;
  return n;
end $function$
;

CREATE OR REPLACE FUNCTION public.put_state(p_token text, p_state jsonb, p_rev bigint)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'pg_temp'
AS $function$
declare
  st public.students;
  cur_rev bigint;
  out_rev bigint;
begin
  st := public.auth_student(p_token);
  if p_state is null or jsonb_typeof(p_state) <> 'object' then
    raise exception 'bad_state' using errcode = '22023';
  end if;
  if octet_length(p_state::text) > 262144 then
    raise exception 'state_too_big' using errcode = '54000';
  end if;

  select rev into cur_rev from public.student_state where student_id = st.id for update;

  if cur_rev is null then
    insert into public.student_state (student_id, state, rev) values (st.id, p_state, 1)
    returning rev into out_rev;
  elsif p_rev is not null and p_rev < cur_rev then
    return cur_rev;
  else
    update public.student_state
       set state = p_state, rev = cur_rev + 1, updated_at = now()
     where student_id = st.id
     returning rev into out_rev;
  end if;

  update public.students set last_seen = now() where id = st.id;
  return out_rev;
end $function$
;

CREATE OR REPLACE FUNCTION public.rate_guard(p_key text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'pg_temp'
AS $function$
declare
  v_key text := encode(digest(coalesce(p_key, ''), 'sha256'), 'hex');
  v_until timestamptz;
  v_fails int;
begin
  select until into v_until from public.login_locks where key_hash = v_key;
  if v_until is not null and v_until > now() then
    return 'too_many_attempts';
  end if;
  select count(*) into v_fails from public.login_attempts
   where key_hash = v_key and not ok and at > now() - interval '60 seconds';
  if v_fails >= 5 then
    insert into public.login_locks (key_hash, until, reason)
    values (v_key, now() + interval '15 minutes', 'rate')
    on conflict (key_hash) do update set until = excluded.until;
    return 'too_many_attempts';
  end if;
  return null;
end $function$
;

CREATE OR REPLACE FUNCTION public.rate_record(p_key text, p_ok boolean)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'pg_temp'
AS $function$
declare
  v_key text := encode(digest(coalesce(p_key, ''), 'sha256'), 'hex');
begin
  insert into public.login_attempts (key_hash, ok) values (v_key, p_ok);
  if p_ok then
    delete from public.login_locks where key_hash = v_key;
    delete from public.login_attempts where key_hash = v_key and not ok;
  end if;
end $function$
;

CREATE OR REPLACE FUNCTION public.recover_student(p_code text, p_recovery text, p_device_key text, p_name text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'pg_temp'
AS $function$
declare
  c public.classes;
  st public.students;
  v_dev text := btrim(coalesce(p_device_key, ''));
  v_hash text;
  v_rec text := public.norm_code(p_recovery);
  v_new_name text := left(btrim(coalesce(p_name, '')), 40);
  v_token text;
  v_new_rec text;
  v_fails int;
  v_win timestamptz;
begin
  if char_length(v_dev) < 8 or char_length(v_dev) > 128 then
    raise exception 'bad_device' using errcode = '22023';
  end if;
  v_hash := public.token_hash(v_dev);

  select * into c from public.classes
   where code = public.norm_code(p_code) and not archived;
  if c.id is null then
    raise exception 'class_not_found' using errcode = 'P0002';
  end if;

  -- throttle: ٢٥ محاولة غلط في ١٠ دقايق لكل فصل.
  insert into public.recovery_throttle (class_id) values (c.id)
  on conflict (class_id) do nothing;

  select fails, window_start into v_fails, v_win
    from public.recovery_throttle where class_id = c.id for update;

  if v_win > now() - interval '10 minutes' and v_fails >= 25 then
    return jsonb_build_object('ok', false, 'error', 'too_many_attempts');
  end if;

  if char_length(v_rec) <> 6 then
    st.id := null;
  else
    select * into st from public.students
     where class_id = c.id and recovery_hash = public.recovery_digest(c.id, v_rec);
  end if;

  if st.id is null then
    update public.recovery_throttle
       set fails = case when window_start > now() - interval '10 minutes' then fails + 1 else 1 end,
           window_start = case when window_start > now() - interval '10 minutes' then window_start else now() end
     where class_id = c.id;
    return jsonb_build_object('ok', false, 'error', 'bad_recovery');
  end if;

  update public.recovery_throttle set fails = 0, window_start = now() where class_id = c.id;

  v_token   := encode(gen_random_bytes(24), 'hex');
  v_new_rec := public.mk_recovery_code(c.id);

  -- لو الجهاز ده كان مربوط بطالب تاني في نفس الفصل، بنفكّ الربط
  -- (الطالب التاني بيفضل موجود وبياناته محفوظة، بس مش هيدخل تلقائيًا من الجهاز ده).
  update public.students
     set device_hash = null
   where class_id = c.id and device_hash = v_hash and id <> st.id;

  update public.students
     set token_hash    = public.token_hash(v_token),
         recovery_hash = public.recovery_digest(c.id, v_new_rec),
         device_hash   = v_hash,
         display_name  = case when v_new_name = '' then display_name else v_new_name end,
         last_seen     = now()
   where id = st.id
   returning * into st;

  return jsonb_build_object(
    'ok', true,
    'student_id', st.id,
    'class_id', st.class_id,
    'class_name', c.name,
    'display_name', st.display_name,
    'token', v_token,
    'recovery_code', v_new_rec,
    'recovered', true
  );
end $function$
;

CREATE OR REPLACE FUNCTION public.recovery_digest(p_class_id uuid, p_code text)
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'pg_temp'
AS $function$
declare
  pepper text := coalesce((select value from private.app_config where key = 'recovery_pepper'), '');
begin
  return encode(
    hmac(p_class_id::text || ':' || public.norm_code(p_code), pepper, 'sha256'),
    'hex');
end $function$
;

CREATE OR REPLACE FUNCTION public.renew_recovery(p_student_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'pg_temp'
AS $function$
declare
  st public.students;
  v_new text;
begin
  if auth.uid() is null then
    raise exception 'not_signed_in' using errcode = '28000';
  end if;

  select s.* into st
    from public.students s join public.classes c on c.id = s.class_id
   where s.id = p_student_id and c.teacher_id = auth.uid();

  if st.id is null then
    raise exception 'not_your_student' using errcode = '42501';
  end if;

  v_new := public.mk_recovery_code(st.class_id);
  update public.students
     set recovery_hash = public.recovery_digest(st.class_id, v_new)
   where id = st.id;

  return jsonb_build_object(
    'student_id', st.id,
    'display_name', st.display_name,
    'recovery_code', v_new
  );
end $function$
;

CREATE OR REPLACE FUNCTION public.rls_auto_enable()
 RETURNS event_trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
DECLARE
  cmd record;
  tbl name;
BEGIN
  FOR cmd IN
    SELECT *
    FROM pg_event_trigger_ddl_commands()
    WHERE command_tag IN ('CREATE TABLE', 'CREATE TABLE AS', 'SELECT INTO')
      AND object_type IN ('table','partitioned table')
  LOOP
     IF cmd.schema_name IS NOT NULL AND cmd.schema_name IN ('public') AND cmd.schema_name NOT IN ('pg_catalog','information_schema') AND cmd.schema_name NOT LIKE 'pg_toast%' AND cmd.schema_name NOT LIKE 'pg_temp%' THEN
      BEGIN
        SELECT c.relname INTO tbl FROM pg_catalog.pg_class c WHERE c.oid = cmd.objid;
        EXECUTE format('alter table if exists %I.%I enable row level security', cmd.schema_name, tbl);
        RAISE LOG 'rls_auto_enable: enabled RLS on %', cmd.object_identity;
      EXCEPTION
        WHEN OTHERS THEN
          RAISE LOG 'rls_auto_enable: failed to enable RLS on %', cmd.object_identity;
      END;
     ELSE
        RAISE LOG 'rls_auto_enable: skip % (either system schema or not in enforced list: %.)', cmd.object_identity, cmd.schema_name;
     END IF;
  END LOOP;
END;
$function$
;

CREATE OR REPLACE FUNCTION public.student_change_phone(p_code text, p_name text, p_new_phone text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'pg_temp'
AS $function$
declare
  c public.classes;
  st public.students;
  v_phone text := public.phone_digits(p_new_phone);
begin
  if v_phone is null or char_length(v_phone) < 8 then
    raise exception 'bad_phone' using errcode = '22023';
  end if;
  select * into c from public.classes
   where code = public.norm_code(p_code) and not archived;
  if c.id is null then
    raise exception 'class_not_found' using errcode = 'P0002';
  end if;
  select * into st from public.students
   where class_id = c.id and deleted_at is null
     and public.norm_name(display_name) = public.norm_name(p_name)
   limit 1;
  if st.id is null then
    raise exception 'student_not_found' using errcode = 'P0002';
  end if;
  if exists (select 1 from public.students
              where class_id = c.id and phone = v_phone
                and id <> st.id and deleted_at is null) then
    raise exception 'phone_taken' using errcode = '23505';
  end if;

  update public.students set phone = v_phone, last_seen = now()
   where id = st.id
   returning * into st;

  return jsonb_build_object('ok', true, 'student', public.student_public(st, c));
end $function$
;

CREATE OR REPLACE FUNCTION public.student_detail(p_student_id uuid)
 RETURNS TABLE(doc_id text, stamped boolean, attempts integer, correct integer, accuracy numeric, updated_at timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'pg_temp'
AS $function$
begin
  if auth.uid() is null then
    raise exception 'not_signed_in' using errcode = '28000';
  end if;
  if not exists (
    select 1 from public.students s join public.classes c on c.id = s.class_id
     where s.id = p_student_id and c.teacher_id = auth.uid()
  ) then
    raise exception 'not_your_student' using errcode = '42501';
  end if;

  return query
  select m.doc_id, m.stamped, m.attempts, m.correct,
         case when m.attempts = 0 then 0::numeric
              else round((m.correct::numeric * 100) / m.attempts, 1) end,
         m.updated_at
    from public.mastery m
   where m.student_id = p_student_id
   order by m.stamped, m.updated_at desc;
end $function$
;

CREATE OR REPLACE FUNCTION public.student_login(p_code text, p_device_id text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'pg_temp'
AS $function$
declare
  v_code text := public.norm_student_code(p_code);
  v_key text := 'code:' || public.norm_student_code(p_code);
  v_guard text;
  st public.students; c public.classes; v_token text;
begin
  if char_length(v_code) < 6 then
    return jsonb_build_object('ok', false, 'error', 'invalid_code');
  end if;
  v_guard := public.rate_guard(v_key);
  if v_guard is not null then
    return jsonb_build_object('ok', false, 'error', v_guard);
  end if;
  select * into st from public.students
   where code_hash = public.token_hash(v_code) and deleted_at is null limit 1;
  if st.id is null then
    perform public.rate_record(v_key, false);
    return jsonb_build_object('ok', false, 'error', 'invalid_code');
  end if;
  perform public.rate_record(v_key, true);
  select * into c from public.classes where id = st.class_id;
  st := public.bind_device(st, p_device_id);
  v_token := encode(gen_random_bytes(24), 'hex');
  update public.students set token_hash = public.token_hash(v_token) where id = st.id;
  return jsonb_build_object('ok', true, 'token', v_token, 'student', public.student_public(st, c));
end $function$
;

CREATE OR REPLACE FUNCTION public.student_login_by_phone(p_phone text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'pg_temp'
AS $function$
declare
  v_phone text := public.phone_digits(p_phone);
  st public.students;
  c public.classes;
  v_token text;
begin
  if v_phone is null or char_length(v_phone) < 8 then
    raise exception 'bad_phone' using errcode = '22023';
  end if;
  select * into st from public.students
   where phone = v_phone and deleted_at is null
   order by coalesce(last_seen, joined_at) desc
   limit 1;
  if st.id is null then
    raise exception 'student_not_found' using errcode = 'P0002';
  end if;
  select * into c from public.classes where id = st.class_id;

  v_token := encode(gen_random_bytes(24), 'hex');
  update public.students
     set token_hash = public.token_hash(v_token), last_seen = now()
   where id = st.id
   returning * into st;

  return jsonb_build_object('ok', true, 'token', v_token,
                            'student', public.student_public(st, c));
end $function$
;

CREATE OR REPLACE FUNCTION public.student_login_phone(p_phone text, p_device_id text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'pg_temp'
AS $function$
declare
  v_phone text := public.phone_digits(p_phone);
  v_key text := 'phone:' || public.phone_digits(p_phone);
  v_guard text; n int; st public.students; c public.classes; v_token text;
begin
  if v_phone is null or char_length(v_phone) < 8 then
    return jsonb_build_object('ok', false, 'error', 'invalid_code');
  end if;
  v_guard := public.rate_guard(v_key);
  if v_guard is not null then
    return jsonb_build_object('ok', false, 'error', v_guard);
  end if;
  select count(*) into n from public.students where phone = v_phone and deleted_at is null;
  if n = 0 then
    perform public.rate_record(v_key, false);
    return jsonb_build_object('ok', false, 'error', 'invalid_code');
  end if;
  if n > 1 then
    perform public.rate_record(v_key, false);
    return jsonb_build_object('ok', false, 'error', 'AMBIGUOUS_PHONE');
  end if;
  select * into st from public.students where phone = v_phone and deleted_at is null limit 1;
  perform public.rate_record(v_key, true);
  select * into c from public.classes where id = st.class_id;
  st := public.bind_device(st, p_device_id);
  v_token := encode(gen_random_bytes(24), 'hex');
  update public.students set token_hash = public.token_hash(v_token) where id = st.id;
  return jsonb_build_object('ok', true, 'token', v_token, 'student', public.student_public(st, c));
end $function$
;

CREATE OR REPLACE FUNCTION public.student_logout(p_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'pg_temp'
AS $function$
declare
  st public.students;
begin
  st := public.auth_student(p_token);
  update public.students
     set token_hash = public.token_hash(encode(gen_random_bytes(24), 'hex'))
   where id = st.id;
  return jsonb_build_object('ok', true);
end $function$
;

CREATE OR REPLACE FUNCTION public.student_me(p_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'pg_temp'
AS $function$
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
end $function$
;

CREATE OR REPLACE FUNCTION public.student_public(p_student students, p_class classes)
 RETURNS jsonb
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select jsonb_build_object(
    'id', p_student.id,
    'name', p_student.display_name,
    'phone_last4', case when p_student.phone is null then null else right(p_student.phone, 4) end,
    'joined_at', p_student.joined_at,
    'last_seen_at', p_student.last_seen,
    'class', jsonb_build_object('code', p_class.code, 'name', p_class.name)
  );
$function$
;

CREATE OR REPLACE FUNCTION public.student_register(p_code text, p_name text, p_phone text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'pg_temp'
AS $function$
declare
  c public.classes;
  st public.students;
  v_name text := left(regexp_replace(btrim(coalesce(p_name, '')), '\s+', ' ', 'g'), 40);
  v_phone text := public.phone_digits(p_phone);
  v_token text;
  v_over boolean := false;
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
                and public.norm_name(display_name) = public.norm_name(v_name)) then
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

  v_over := public.teacher_over_limit(c.teacher_id);

  return jsonb_build_object('ok', true, 'token', v_token, 'over_limit', v_over,
                            'student', public.student_public(st, c));
end $function$
;

CREATE OR REPLACE FUNCTION public.student_save_progress(p_token text, p_state jsonb, p_rev bigint DEFAULT NULL::bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'pg_temp'
AS $function$
declare
  v_rev bigint;
begin
  v_rev := public.put_state(p_token, p_state, p_rev);
  return jsonb_build_object('ok', true, 'rev', v_rev);
end $function$
;

CREATE OR REPLACE FUNCTION public.student_sync_progress(p_token text, p_state jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'pg_temp'
AS $function$
declare
  st public.students;
  cur jsonb;
  merged jsonb;
  v_rev bigint;
begin
  st := public.auth_student(p_token);
  if p_state is null or jsonb_typeof(p_state) <> 'object' then
    raise exception 'bad_state' using errcode = '22023';
  end if;
  if octet_length(p_state::text) > 262144 then
    raise exception 'state_too_big' using errcode = '54000';
  end if;

  select state, rev into cur, v_rev
    from public.student_state where student_id = st.id for update;

  if cur is null then
    insert into public.student_state (student_id, state, rev)
    values (st.id, p_state, 1) returning rev into v_rev;
    merged := p_state;
  else
    merged := public.merge_progress(cur, p_state);
    if merged is distinct from cur then
      update public.student_state
         set state = merged, rev = v_rev + 1, updated_at = now()
       where student_id = st.id returning rev into v_rev;
    end if;
  end if;

  update public.students set last_seen = now() where id = st.id;
  return jsonb_build_object('ok', true, 'rev', v_rev, 'state', merged);
end $function$
;

CREATE OR REPLACE FUNCTION public.teacher_active_plan(p_teacher uuid)
 RETURNS teacher_subscriptions
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select ts.* from public.teacher_subscriptions ts
   where ts.teacher_id = p_teacher and ts.status = 'active'
     and ts.expires_at is not null and ts.expires_at > now()
   order by ts.expires_at desc limit 1;
$function$
;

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
end $function$
;

CREATE OR REPLACE FUNCTION public.teacher_login_lookup(p_uid text)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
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
$function$
;

CREATE OR REPLACE FUNCTION public.teacher_me()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select jsonb_build_object('uid', t.uid, 'full_name', t.full_name, 'school', s.name, 'disabled', t.disabled)
    from public.teachers t
    left join public.schools s on s.id = t.school_id
   where t.user_id = auth.uid();
$function$
;

CREATE OR REPLACE FUNCTION public.teacher_my_plan()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  uid uuid := auth.uid();
  s public.teacher_subscriptions;
  p public.plans;
  n integer;
  pend public.teacher_subscriptions;
begin
  if uid is null then
    raise exception 'not_signed_in' using errcode = '28000';
  end if;
  n := public.teacher_student_count(uid);
  s := public.teacher_active_plan(uid);
  select * into pend from public.teacher_subscriptions
   where teacher_id = uid and status = 'pending'
   order by created_at desc limit 1;
  if s.id is null then
    return jsonb_build_object(
      'ok', true, 'status', 'none', 'students', n, 'over_limit', false,
      'pending', case when pend.id is null then null else
        jsonb_build_object('subscription_id', pend.id, 'plan_id', pend.plan_id, 'created_at', pend.created_at) end
    );
  end if;
  select * into p from public.plans where id = s.plan_id;
  return jsonb_build_object(
    'ok', true, 'status', 'active',
    'subscription_id', s.id,
    'plan', jsonb_build_object('id', p.id, 'name', p.name, 'max_students', p.max_students,
                               'price_egp', p.price_egp, 'duration_days', p.duration_days),
    'starts_at', s.starts_at, 'expires_at', s.expires_at,
    'days_left', greatest(0, ceil(extract(epoch from (s.expires_at - now())) / 86400))::int,
    'students', n,
    'over_limit', p.max_students is not null and n > p.max_students,
    'pending', case when pend.id is null then null else
      jsonb_build_object('subscription_id', pend.id, 'plan_id', pend.plan_id, 'created_at', pend.created_at) end
  );
end $function$
;

CREATE OR REPLACE FUNCTION public.teacher_over_limit(p_teacher uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  s public.teacher_subscriptions;
  p public.plans;
  n integer;
begin
  s := public.teacher_active_plan(p_teacher);
  if s.id is null then
    return false;
  end if;
  select * into p from public.plans where id = s.plan_id;
  if p.max_students is null then
    return false;
  end if;
  n := public.teacher_student_count(p_teacher);
  return n > p.max_students;
end $function$
;

CREATE OR REPLACE FUNCTION public.teacher_request_plan(p_plan_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  uid uuid := auth.uid();
  p public.plans;
  s public.teacher_subscriptions;
begin
  if uid is null then
    raise exception 'not_signed_in' using errcode = '28000';
  end if;
  select * into p from public.plans where id = p_plan_id and active;
  if p.id is null then
    raise exception 'plan_not_found' using errcode = 'P0002';
  end if;
  insert into public.teacher_subscriptions (teacher_id, plan_id, status, amount_egp, created_by)
  values (uid, p.id, 'pending', p.price_egp, uid)
  returning * into s;
  return jsonb_build_object('ok', true, 'subscription_id', s.id, 'status', s.status, 'amount_egp', s.amount_egp);
end $function$
;

CREATE OR REPLACE FUNCTION public.teacher_reset_device(p_student_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'pg_temp'
AS $function$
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
end $function$
;

CREATE OR REPLACE FUNCTION public.teacher_reset_student_code(p_student_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'pg_temp'
AS $function$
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
end $function$
;

CREATE OR REPLACE FUNCTION public.teacher_student_count(p_teacher uuid)
 RETURNS integer
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select count(*)::int
    from public.students s
    join public.classes c on c.id = s.class_id
   where c.teacher_id = p_teacher and s.deleted_at is null;
$function$
;

CREATE OR REPLACE FUNCTION public.teacher_students()
 RETURNS TABLE(student_id uuid, name text, phone_last4 text, shared_phone boolean, class_id uuid, class_code text, class_name text, has_code boolean, device_bound boolean, device_conflict boolean, attempts bigint, correct bigint, accuracy integer, mastered bigint, last_seen_at timestamp with time zone, joined_at timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'pg_temp'
AS $function$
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
end $function$
;

CREATE OR REPLACE FUNCTION public.token_hash(p_token text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public', 'extensions', 'pg_temp'
AS $function$
  select encode(digest(coalesce(p_token, ''), 'sha256'), 'hex');
$function$
;

CREATE OR REPLACE FUNCTION public.whoami()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_uid uuid := auth.uid();
  t public.teachers;
  em text;
begin
  if v_uid is null then
    raise exception 'not_signed_in' using errcode = '28000';
  end if;
  select * into t from public.teachers x where x.user_id = v_uid;
  select u.email into em from auth.users u where u.id = v_uid;
  return jsonb_build_object(
    'user_id', v_uid,
    'email', em,
    'admin', public.is_admin(),
    'teacher_uid', t.uid,
    'teacher_name', t.full_name,
    'teacher_disabled', coalesce(t.disabled, false),
    'has_teacher_row', t.user_id is not null
  );
end $function$
;

alter table public.admins enable row level security;
alter table public.attempts enable row level security;
alter table public.classes enable row level security;
alter table public.curriculum_book_docs enable row level security;
alter table public.curriculum_books enable row level security;
alter table public.curriculum_tabs enable row level security;
alter table public.device_conflicts enable row level security;
alter table public.docs enable row level security;
alter table public.login_attempts enable row level security;
alter table public.login_locks enable row level security;
alter table public.mastery enable row level security;
alter table public.monsters enable row level security;
alter table public.plans enable row level security;
alter table public.questions enable row level security;
alter table public.recovery_throttle enable row level security;
alter table public.schools enable row level security;
alter table public.student_state enable row level security;
alter table public.students enable row level security;
alter table public.teacher_subscriptions enable row level security;
alter table public.teachers enable row level security;

create policy attempts_teacher_read on public.attempts for select to authenticated using ((EXISTS ( SELECT 1
   FROM (students s
     JOIN classes c ON ((c.id = s.class_id)))
  WHERE ((s.id = attempts.student_id) AND (c.teacher_id = auth.uid())))));
create policy classes_teacher_all on public.classes for all to authenticated using ((teacher_id = auth.uid())) with check ((teacher_id = auth.uid()));
create policy docs_public_read on public.docs for select to anon, authenticated using (((status = 'published'::text) AND (review_state = 'approved'::text) AND (deleted_at IS NULL)));
create policy mastery_teacher_read on public.mastery for select to authenticated using ((EXISTS ( SELECT 1
   FROM (students s
     JOIN classes c ON ((c.id = s.class_id)))
  WHERE ((s.id = mastery.student_id) AND (c.teacher_id = auth.uid())))));
create policy monsters_public_read on public.monsters for select to anon, authenticated using (((enabled = true) AND (deleted_at IS NULL)));
create policy questions_public_read on public.questions for select to anon, authenticated using (((status = 'published'::text) AND (review_state = 'approved'::text) AND (deleted_at IS NULL)));
create policy state_teacher_read on public.student_state for select to authenticated using ((EXISTS ( SELECT 1
   FROM (students s
     JOIN classes c ON ((c.id = s.class_id)))
  WHERE ((s.id = student_state.student_id) AND (c.teacher_id = auth.uid())))));
create policy students_teacher_read on public.students for select to authenticated using ((EXISTS ( SELECT 1
   FROM classes c
  WHERE ((c.id = students.class_id) AND (c.teacher_id = auth.uid())))));

CREATE TRIGGER docs_guard_publish BEFORE INSERT OR UPDATE ON public.docs FOR EACH ROW EXECUTE FUNCTION guard_publish();
CREATE TRIGGER questions_guard_publish BEFORE INSERT OR UPDATE ON public.questions FOR EACH ROW EXECUTE FUNCTION guard_publish();

grant DELETE, INSERT, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE on public.attempts to authenticated;
grant DELETE, INSERT, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE on public.classes to authenticated;
grant SELECT on public.docs to anon;
grant SELECT on public.docs to authenticated;
grant DELETE, INSERT, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE on public.mastery to authenticated;
grant SELECT on public.questions to anon;
grant SELECT on public.questions to authenticated;
grant DELETE, INSERT, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE on public.student_state to authenticated;

grant execute on function public.admin_activate_subscription(p_sub_id uuid, p_days integer) to authenticated;
grant execute on function public.admin_classes_list() to authenticated;
grant execute on function public.admin_create_student(p_class_id uuid, p_name text, p_phone text) to authenticated;
grant execute on function public.admin_curriculum() to authenticated;
grant execute on function public.admin_curriculum_book_delete(p_id text) to authenticated;
grant execute on function public.admin_curriculum_book_save(p_id text, p_tab text, p_name text, p_sub text, p_icon text, p_note text, p_is_ref boolean, p_sort integer, p_active boolean, p_docs text[]) to authenticated;
grant execute on function public.admin_curriculum_tab_delete(p_id text) to authenticated;
grant execute on function public.admin_curriculum_tab_save(p_id text, p_name text, p_sub text, p_icon text, p_sort integer, p_active boolean) to authenticated;
grant execute on function public.admin_doc_delete(p_id uuid) to authenticated;
grant execute on function public.admin_doc_save(p_id uuid, p_slug text, p_title text, p_subject text, p_grade integer, p_order integer, p_body jsonb, p_status text) to authenticated;
grant execute on function public.admin_docs_list() to authenticated;
revoke all on function public.admin_guard() from public, anon, authenticated;
grant execute on function public.admin_monster_save(p_id uuid, p_slug text, p_level integer, p_enabled boolean, p_power integer, p_attribute text, p_mode text, p_gold integer, p_notes text) to authenticated;
grant execute on function public.admin_monsters_list() to authenticated;
grant execute on function public.admin_overview() to authenticated;
grant execute on function public.admin_plan_save(p_id uuid, p_name text, p_max integer, p_price integer, p_days integer, p_active boolean, p_sort integer) to authenticated;
grant execute on function public.admin_publish(p_kind text, p_id uuid, p_on boolean) to authenticated;
grant execute on function public.admin_question_delete(p_id uuid) to authenticated;
grant execute on function public.admin_question_levels(p_rows jsonb) to authenticated;
grant execute on function public.admin_question_save(p_id uuid, p_doc_id uuid, p_order integer, p_prompt text, p_choices jsonb, p_answer integer, p_explanation text, p_status text, p_level text) to authenticated;
grant execute on function public.admin_question_set_level(p_id uuid, p_level text) to authenticated;
grant execute on function public.admin_questions_list(p_doc_id uuid) to authenticated;
grant execute on function public.admin_review(p_kind text, p_id uuid, p_state text) to authenticated;
grant execute on function public.admin_school_save(p_id uuid, p_name text, p_archived boolean) to authenticated;
grant execute on function public.admin_schools_list() to authenticated;
grant execute on function public.admin_soft_delete(p_kind text, p_id uuid) to authenticated;
grant execute on function public.admin_stats() to authenticated;
grant execute on function public.admin_students_list(p_limit integer) to authenticated;
grant execute on function public.admin_subscriptions_list() to authenticated;
grant execute on function public.admin_teacher_reserve_uid(p_user_id uuid) to authenticated;
grant execute on function public.admin_teacher_save(p_user_id uuid, p_school_id uuid, p_full_name text, p_disabled boolean) to authenticated;
grant execute on function public.admin_teachers_list() to anon, authenticated;
revoke all on function public.auth_student(p_token text) from public, anon, authenticated;
grant execute on function public.bind_device(p_student students, p_device_id text) to anon, authenticated;
grant execute on function public.class_questions(p_class_id uuid, p_limit integer) to authenticated;
grant execute on function public.class_report(p_class_id uuid) to authenticated;
grant execute on function public.create_class(p_name text) to authenticated;
grant execute on function public.curriculum_public() to anon, authenticated;
grant execute on function public.get_state(p_token text) to anon, authenticated;
grant execute on function public.guard_publish() to anon, authenticated;
grant execute on function public.health() to anon, authenticated;
grant execute on function public.is_admin() to authenticated;
revoke all on function public.join_class(p_code text, p_device_key text, p_name text) from public, anon, authenticated;
grant execute on function public.list_classes() to authenticated;
revoke all on function public.merge_progress(a jsonb, b jsonb) from public, anon, authenticated;
revoke all on function public.mk_class_code() from public, anon, authenticated;
revoke all on function public.mk_recovery_code(p_class_id uuid) from public, anon, authenticated;
grant execute on function public.mk_student_code() to anon, authenticated;
revoke all on function public.norm_code(p text) from public, anon, authenticated;
grant execute on function public.norm_name(p text) to anon, authenticated;
grant execute on function public.norm_student_code(p text) to anon, authenticated;
grant execute on function public.phone_digits(p text) to anon, authenticated;
grant execute on function public.plans_list() to anon, authenticated;
grant execute on function public.push_attempts(p_token text, p_rows jsonb) to anon, authenticated;
grant execute on function public.put_state(p_token text, p_state jsonb, p_rev bigint) to anon, authenticated;
revoke all on function public.rate_guard(p_key text) from public, anon, authenticated;
revoke all on function public.rate_record(p_key text, p_ok boolean) from public, anon, authenticated;
grant execute on function public.recover_student(p_code text, p_recovery text, p_device_key text, p_name text) to anon, authenticated;
revoke all on function public.recovery_digest(p_class_id uuid, p_code text) from public, anon, authenticated;
grant execute on function public.renew_recovery(p_student_id uuid) to authenticated;
grant execute on function public.rls_auto_enable() to anon, authenticated;
grant execute on function public.student_change_phone(p_code text, p_name text, p_new_phone text) to anon, authenticated;
grant execute on function public.student_detail(p_student_id uuid) to authenticated;
grant execute on function public.student_login(p_code text, p_device_id text) to anon, authenticated;
revoke all on function public.student_login_by_phone(p_phone text) from public, anon, authenticated;
grant execute on function public.student_login_phone(p_phone text, p_device_id text) to anon, authenticated;
grant execute on function public.student_logout(p_token text) to anon, authenticated;
grant execute on function public.student_me(p_token text) to anon, authenticated;
grant execute on function public.student_public(p_student students, p_class classes) to anon, authenticated;
revoke all on function public.student_register(p_code text, p_name text, p_phone text) from public, anon, authenticated;
grant execute on function public.student_save_progress(p_token text, p_state jsonb, p_rev bigint) to anon, authenticated;
grant execute on function public.student_sync_progress(p_token text, p_state jsonb) to anon, authenticated;
grant execute on function public.teacher_active_plan(p_teacher uuid) to anon, authenticated;
grant execute on function public.teacher_create_student(p_class_id uuid, p_name text, p_phone text) to authenticated;
revoke all on function public.teacher_login_lookup(p_uid text) from public, anon, authenticated;
grant execute on function public.teacher_me() to authenticated;
grant execute on function public.teacher_my_plan() to authenticated;
grant execute on function public.teacher_over_limit(p_teacher uuid) to anon, authenticated;
grant execute on function public.teacher_request_plan(p_plan_id uuid) to authenticated;
grant execute on function public.teacher_reset_device(p_student_id uuid) to authenticated;
grant execute on function public.teacher_reset_student_code(p_student_id uuid) to authenticated;
grant execute on function public.teacher_student_count(p_teacher uuid) to anon, authenticated;
grant execute on function public.teacher_students() to authenticated;
revoke all on function public.token_hash(p_token text) from public, anon, authenticated;
grant execute on function public.whoami() to authenticated;
