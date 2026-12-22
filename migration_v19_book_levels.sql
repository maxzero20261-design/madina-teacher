-- migration_v19_book_levels.sql
-- Book = container (pdf_url + docs). Every doc has a level.
-- Admin sets the global doc level (docs.level); a teacher sets an override for his own class only.
-- Effective level = coalesce(class_doc_levels.level, docs.level).
-- Safe to run once. Everything is inside one transaction.
begin;

-- ---------------------------------------------------------------- 1) data
alter table public.curriculum_books add column if not exists pdf_url text;

alter table public.docs add column if not exists level integer not null default 1;
update public.docs set level = 1 where level is null;
alter table public.docs alter column level set default 1;
alter table public.docs alter column level set not null;
alter table public.docs drop constraint if exists docs_level_range;
alter table public.docs add constraint docs_level_range check (level >= 1 and level <= 10);

create table if not exists public.class_doc_levels (
  class_id uuid not null references public.classes(id) on delete cascade,
  doc_id text not null,
  level integer not null,
  updated_at timestamp with time zone not null default now(),
  primary key (class_id, doc_id)
);
alter table public.class_doc_levels drop constraint if exists class_doc_levels_level_range;
alter table public.class_doc_levels add constraint class_doc_levels_level_range check (level >= 1 and level <= 10);
create index if not exists class_doc_levels_doc_idx on public.class_doc_levels (doc_id);

alter table public.class_doc_levels enable row level security;
-- locked on purpose: no policies, no table grants. all writes go through the rpcs below.
revoke all on public.class_doc_levels from public;
revoke all on public.class_doc_levels from anon;
revoke all on public.class_doc_levels from authenticated;

-- ---------------------------------------------------------------- 2) guards
create or replace function public.teacher_guard()
 returns uuid
 language plpgsql
 stable security definer
 set search_path to 'public', 'pg_temp'
as $function$
declare
  uid uuid := auth.uid();
begin
  if uid is null then
    raise exception 'not_signed_in' using errcode = '28000';
  end if;
  if not exists (select 1 from public.teachers t
                  where t.user_id = uid and t.disabled = false and t.deleted_at is null) then
    raise exception 'not_teacher' using errcode = '42501';
  end if;
  return uid;
end $function$;

revoke all on function public.teacher_guard() from public, anon, authenticated;

-- ---------------------------------------------------------------- 3) level writes
-- admin: global level for one doc (affects everyone)
create or replace function public.admin_doc_level_set(p_doc_id text, p_level integer)
 returns jsonb
 language plpgsql
 security definer
 set search_path to 'public', 'pg_temp'
as $function$
declare
  v_doc text := btrim(coalesce(p_doc_id, ''));
begin
  perform public.admin_guard();
  if v_doc = '' then
    raise exception 'missing_doc' using errcode = '22023';
  end if;
  if p_level is null or p_level < 1 or p_level > 10 then
    raise exception 'bad_level' using errcode = '22023';
  end if;
  update public.docs set level = p_level, updated_at = now()
   where slug = v_doc and deleted_at is null;
  if not found then
    raise exception 'doc_not_found' using errcode = 'P0002';
  end if;
  return jsonb_build_object('ok', true, 'doc_id', v_doc, 'level', p_level, 'scope', 'all');
end $function$;

revoke all on function public.admin_doc_level_set(text, integer) from public, anon;
grant execute on function public.admin_doc_level_set(text, integer) to authenticated;

-- teacher: override for one of his own classes only
create or replace function public.class_doc_level_set(p_doc_id text, p_level integer, p_class_id uuid default null)
 returns jsonb
 language plpgsql
 security definer
 set search_path to 'public', 'pg_temp'
as $function$
declare
  uid uuid := public.teacher_guard();
  v_doc text := btrim(coalesce(p_doc_id, ''));
  v_class uuid;
begin
  if v_doc = '' then
    raise exception 'missing_doc' using errcode = '22023';
  end if;
  if p_level is null or p_level < 1 or p_level > 10 then
    raise exception 'bad_level' using errcode = '22023';
  end if;
  if not exists (select 1 from public.docs d where d.slug = v_doc and d.deleted_at is null) then
    raise exception 'doc_not_found' using errcode = 'P0002';
  end if;

  if p_class_id is null then
    select c.id into v_class
      from public.classes c
     where c.teacher_id = uid and c.archived = false
     order by c.created_at
     limit 1;
    if v_class is null then
      raise exception 'no_class' using errcode = 'P0002';
    end if;
  else
    if not exists (select 1 from public.classes c where c.id = p_class_id and c.teacher_id = uid) then
      raise exception 'not_your_class' using errcode = '42501';
    end if;
    v_class := p_class_id;
  end if;

  insert into public.class_doc_levels (class_id, doc_id, level, updated_at)
  values (v_class, v_doc, p_level, now())
  on conflict (class_id, doc_id) do update
     set level = excluded.level, updated_at = now();

  return jsonb_build_object('ok', true, 'class_id', v_class, 'doc_id', v_doc, 'level', p_level, 'scope', 'class');
end $function$;

revoke all on function public.class_doc_level_set(text, integer, uuid) from public, anon;
grant execute on function public.class_doc_level_set(text, integer, uuid) to authenticated;

-- ---------------------------------------------------------------- 4) contracts
-- public (the game): docs become objects {id, level, questions}
create or replace function public.curriculum_public()
 returns jsonb
 language sql
 stable security definer
 set search_path to 'public', 'pg_temp'
as $function$
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', t.id, 'name', t.name, 'sub', t.sub, 'icon', t.icon, 'sort', t.sort,
           'books', coalesce((
              select jsonb_agg(jsonb_build_object(
                       'id', b.id, 'name', b.name, 'sub', b.sub, 'icon', b.icon,
                       'note', b.note, 'is_ref', b.is_ref, 'sort', b.sort,
                       'pdf_url', b.pdf_url,
                       'docs', coalesce((
                          select jsonb_agg(jsonb_build_object(
                                   'id', l.doc_id,
                                   'level', d.level,
                                   'questions', (select count(*) from public.questions q
                                                  where q.doc_id = d.id
                                                    and q.deleted_at is null
                                                    and q.status = 'published'
                                                    and q.review_state = 'approved'))
                                 order by l.position)
                            from public.curriculum_book_docs l
                            join public.docs d on d.slug = l.doc_id
                             and d.deleted_at is null and d.status = 'published' and d.review_state = 'approved'
                           where l.book_id = b.id), '[]'::jsonb))
                    order by b.sort, b.name)
               from public.curriculum_books b where b.tab_id = t.id and b.active), '[]'::jsonb))
         order by t.sort, t.name), '[]'::jsonb)
    from public.curriculum_tabs t
   where t.active;
$function$;

-- admin panel: same shape + pdf_url + global level per doc
create or replace function public.admin_curriculum()
 returns jsonb
 language plpgsql
 stable security definer
 set search_path to 'public', 'pg_temp'
as $function$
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
                         'sort', b.sort, 'active', b.active, 'pdf_url', b.pdf_url,
                         'docs', coalesce((
                            select jsonb_agg(jsonb_build_object(
                                     'slug', l.doc_id,
                                     'title', d.title,
                                     'exists', d.id is not null,
                                     'level', d.level,
                                     'questions', (select count(*) from public.questions q
                                                    where q.doc_id = d.id
                                                      and q.deleted_at is null
                                                      and q.status = 'published'
                                                      and q.review_state = 'approved'))
                                   order by l.position)
                              from public.curriculum_book_docs l
                              left join public.docs d on d.slug = l.doc_id and d.deleted_at is null
                             where l.book_id = b.id), '[]'::jsonb))
                       order by b.sort, b.name)
                from public.curriculum_books b where b.tab_id = t.id), '[]'::jsonb))
           order by t.sort, t.name)
      from public.curriculum_tabs t), '[]'::jsonb);
end $function$;

-- teacher panel: same shape + effective level for one of his classes
create or replace function public.teacher_curriculum(p_class_id uuid default null)
 returns jsonb
 language plpgsql
 stable security definer
 set search_path to 'public', 'pg_temp'
as $function$
declare
  uid uuid := public.teacher_guard();
  v_class uuid;
  v_name text;
  v_tabs jsonb;
begin
  if p_class_id is null then
    select c.id, c.name into v_class, v_name
      from public.classes c
     where c.teacher_id = uid and c.archived = false
     order by c.created_at
     limit 1;
  else
    select c.id, c.name into v_class, v_name
      from public.classes c
     where c.id = p_class_id and c.teacher_id = uid;
    if v_class is null then
      raise exception 'not_your_class' using errcode = '42501';
    end if;
  end if;

  select coalesce(jsonb_agg(jsonb_build_object(
           'id', t.id, 'name', t.name, 'sub', t.sub, 'icon', t.icon,
           'sort', t.sort, 'active', t.active,
           'books', coalesce((
              select jsonb_agg(jsonb_build_object(
                       'id', b.id, 'tab', b.tab_id, 'name', b.name, 'sub', b.sub,
                       'icon', b.icon, 'note', b.note, 'is_ref', b.is_ref,
                       'sort', b.sort, 'active', b.active, 'pdf_url', b.pdf_url,
                       'docs', coalesce((
                          select jsonb_agg(jsonb_build_object(
                                   'slug', l.doc_id,
                                   'title', d.title,
                                   'exists', d.id is not null,
                                   'base_level', d.level,
                                   'level', coalesce(cdl.level, d.level),
                                   'class_level', cdl.level,
                                   'questions', (select count(*) from public.questions q
                                                  where q.doc_id = d.id
                                                    and q.deleted_at is null
                                                    and q.status = 'published'
                                                    and q.review_state = 'approved'))
                                 order by l.position)
                            from public.curriculum_book_docs l
                            left join public.docs d on d.slug = l.doc_id and d.deleted_at is null
                            left join public.class_doc_levels cdl
                                   on cdl.doc_id = l.doc_id and cdl.class_id = v_class
                           where l.book_id = b.id), '[]'::jsonb))
                    order by b.sort, b.name)
               from public.curriculum_books b where b.tab_id = t.id and b.active), '[]'::jsonb))
         order by t.sort, t.name), '[]'::jsonb)
    into v_tabs
    from public.curriculum_tabs t
   where t.active;

  return jsonb_build_object(
    'class_id', v_class,
    'class_name', v_name,
    'classes', coalesce((
       select jsonb_agg(jsonb_build_object('id', c.id, 'code', c.code, 'name', c.name)
                        order by c.created_at)
         from public.classes c
        where c.teacher_id = uid and c.archived = false), '[]'::jsonb),
    'tabs', coalesce(v_tabs, '[]'::jsonb));
end $function$;

-- ---------------------------------------------------------------- 5) existing save functions
-- admin_doc_save: add p_level (drop the old 8-arg version so there is no overload)
drop function if exists public.admin_doc_save(uuid, text, text, text, integer, integer, jsonb, text);

create or replace function public.admin_doc_save(p_id uuid, p_slug text, p_title text, p_subject text, p_grade integer, p_order integer, p_body jsonb, p_status text, p_level integer default null)
 returns public.docs
 language plpgsql
 security definer
 set search_path to 'public', 'pg_temp'
as $function$
declare
  uid uuid := public.admin_guard();
  d public.docs;
begin
  if p_level is not null and (p_level < 1 or p_level > 10) then
    raise exception 'bad_level' using errcode = '22023';
  end if;
  if p_id is null then
    insert into public.docs (slug, title, subject, grade, order_index, body, status, level)
    values (p_slug, p_title, p_subject, p_grade, coalesce(p_order, 0), coalesce(p_body, '{}'::jsonb), coalesce(p_status, 'draft'), coalesce(p_level, 1))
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
           level = coalesce(p_level, level),
           updated_at = now()
     where id = p_id
     returning * into d;
    if d.id is null then raise exception 'doc_not_found' using errcode = 'P0002'; end if;
  end if;
  return d;
end $function$;

revoke all on function public.admin_doc_save(uuid, text, text, text, integer, integer, jsonb, text, integer) from public, anon;
grant execute on function public.admin_doc_save(uuid, text, text, text, integer, integer, jsonb, text, integer) to authenticated;

-- admin_curriculum_book_save: add p_pdf_url (drop the old version so there is no overload)
drop function if exists public.admin_curriculum_book_save(text, text, text, text, text, text, boolean, integer, boolean, text[]);

create or replace function public.admin_curriculum_book_save(p_id text, p_tab text, p_name text, p_sub text, p_icon text, p_note text, p_is_ref boolean, p_sort integer, p_active boolean, p_docs text[], p_pdf_url text default null)
 returns jsonb
 language plpgsql
 security definer
 set search_path to 'public', 'pg_temp'
as $function$
declare
  v_id text := btrim(coalesce(p_id, ''));
  v_name text := btrim(coalesce(p_name, ''));
  v_tab text := btrim(coalesce(p_tab, ''));
  v_pdf text := nullif(btrim(coalesce(p_pdf_url, '')), '');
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
  if v_pdf is not null and v_pdf !~* '^https?://' then
    raise exception 'bad_pdf_url' using errcode = '22023';
  end if;
  insert into public.curriculum_books (id, tab_id, name, sub, icon, note, is_ref, sort, active, pdf_url, updated_at)
  values (v_id, v_tab, v_name, nullif(btrim(coalesce(p_sub, '')), ''), nullif(btrim(coalesce(p_icon, '')), ''),
          nullif(btrim(coalesce(p_note, '')), ''), coalesce(p_is_ref, false), coalesce(p_sort, 0),
          coalesce(p_active, true), v_pdf, now())
  on conflict (id) do update
     set tab_id = excluded.tab_id, name = excluded.name, sub = excluded.sub, icon = excluded.icon,
         note = excluded.note, is_ref = excluded.is_ref, sort = excluded.sort,
         active = excluded.active, pdf_url = excluded.pdf_url, updated_at = now();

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
  return jsonb_build_object('ok', true, 'id', v_id, 'docs', v_pos, 'pdf_url', v_pdf);
end $function$;

revoke all on function public.admin_curriculum_book_save(text, text, text, text, text, text, boolean, integer, boolean, text[], text) from public, anon;
grant execute on function public.admin_curriculum_book_save(text, text, text, text, text, text, boolean, integer, boolean, text[], text) to authenticated;

-- ---------------------------------------------------------------- 6) verify
select 'curriculum_books.pdf_url' as check, count(*) as n
  from information_schema.columns
 where table_schema = 'public' and table_name = 'curriculum_books' and column_name = 'pdf_url'
union all
select 'docs.level', count(*)
  from information_schema.columns
 where table_schema = 'public' and table_name = 'docs' and column_name = 'level'
union all
select 'class_doc_levels table', count(*)
  from information_schema.tables
 where table_schema = 'public' and table_name = 'class_doc_levels'
union all
select 'fn teacher_guard', count(*) from pg_proc where proname = 'teacher_guard'
union all
select 'fn admin_doc_level_set', count(*) from pg_proc where proname = 'admin_doc_level_set'
union all
select 'fn class_doc_level_set', count(*) from pg_proc where proname = 'class_doc_level_set'
union all
select 'fn teacher_curriculum', count(*) from pg_proc where proname = 'teacher_curriculum'
union all
select 'fn admin_doc_save (one overload only)', count(*) from pg_proc where proname = 'admin_doc_save'
union all
select 'fn admin_curriculum_book_save (one overload only)', count(*) from pg_proc where proname = 'admin_curriculum_book_save'
union all
select 'docs with level null', count(*) from public.docs where level is null;

commit;
