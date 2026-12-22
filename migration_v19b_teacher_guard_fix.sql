-- migration_v19b_teacher_guard_fix.sql
-- Fixes: "column reference uid is ambiguous" inside teacher_guard().
-- public.teachers has a column named uid, so the plpgsql variable must not be called uid.
-- Safe to run once, after migration_v19_book_levels.sql.
begin;

create or replace function public.teacher_guard()
 returns uuid
 language plpgsql
 stable security definer
 set search_path to 'public', 'pg_temp'
as $function$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    raise exception 'not_signed_in' using errcode = '28000';
  end if;
  if not exists (select 1 from public.teachers t
                  where t.user_id = v_uid and t.disabled = false and t.deleted_at is null) then
    raise exception 'not_teacher' using errcode = '42501';
  end if;
  return v_uid;
end $function$;

revoke all on function public.teacher_guard() from public, anon, authenticated;

create or replace function public.class_doc_level_set(p_doc_id text, p_level integer, p_class_id uuid default null)
 returns jsonb
 language plpgsql
 security definer
 set search_path to 'public', 'pg_temp'
as $function$
declare
  v_uid uuid := public.teacher_guard();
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
     where c.teacher_id = v_uid and c.archived = false
     order by c.created_at
     limit 1;
    if v_class is null then
      raise exception 'no_class' using errcode = 'P0002';
    end if;
  else
    if not exists (select 1 from public.classes c where c.id = p_class_id and c.teacher_id = v_uid) then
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

create or replace function public.teacher_curriculum(p_class_id uuid default null)
 returns jsonb
 language plpgsql
 stable security definer
 set search_path to 'public', 'pg_temp'
as $function$
declare
  v_uid uuid := public.teacher_guard();
  v_class uuid;
  v_name text;
  v_tabs jsonb;
begin
  if p_class_id is null then
    select c.id, c.name into v_class, v_name
      from public.classes c
     where c.teacher_id = v_uid and c.archived = false
     order by c.created_at
     limit 1;
  else
    select c.id, c.name into v_class, v_name
      from public.classes c
     where c.id = p_class_id and c.teacher_id = v_uid;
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
        where c.teacher_id = v_uid and c.archived = false), '[]'::jsonb),
    'tabs', coalesce(v_tabs, '[]'::jsonb));
end $function$;

-- verify: no function body should mention the bare word uid as a variable any more
select proname,
       (prosrc ~ '\muid uuid') as still_uses_uid_var
  from pg_proc
 where proname in ('teacher_guard', 'class_doc_level_set', 'teacher_curriculum')
 order by proname;

commit;
