-- migration_v30_book_covers.sql
-- Book cover images: a public Storage bucket + a cover_url column on the book,
-- exposed to the game (curriculum_public) and to the admin curriculum editor.
-- Upload path in Storage: covers/<book_id>/<timestamp>.webp (written by the dashboard).
-- Run after migration_v29_active_students.sql.
begin;

-- ------------------------------------------------------- 1) column
alter table public.curriculum_books add column if not exists cover_url text;

-- ------------------------------------------------------- 2) bucket + policies
insert into storage.buckets (id, name, public)
values ('covers', 'covers', true)
on conflict (id) do update set public = true;

drop policy if exists covers_public_read on storage.objects;
create policy covers_public_read on storage.objects
  for select to anon, authenticated
  using (bucket_id = 'covers');

drop policy if exists covers_auth_insert on storage.objects;
create policy covers_auth_insert on storage.objects
  for insert to authenticated
  with check (bucket_id = 'covers');

drop policy if exists covers_auth_update on storage.objects;
create policy covers_auth_update on storage.objects
  for update to authenticated
  using (bucket_id = 'covers')
  with check (bucket_id = 'covers');

drop policy if exists covers_auth_delete on storage.objects;
create policy covers_auth_delete on storage.objects
  for delete to authenticated
  using (bucket_id = 'covers');

-- ------------------------------------------------------- 3) setter (admin only)
create or replace function public.admin_book_cover_set(p_book_id text, p_url text)
returns jsonb
language plpgsql security definer set search_path to 'public', 'pg_temp' as $$
declare
  v_id text := btrim(coalesce(p_book_id, ''));
  v_url text := nullif(btrim(coalesce(p_url, '')), '');
begin
  perform public.admin_guard();
  if not exists (select 1 from public.curriculum_books where id = v_id) then
    raise exception 'book_not_found' using errcode = 'P0002';
  end if;
  update public.curriculum_books set cover_url = v_url, updated_at = now() where id = v_id;
  return jsonb_build_object('ok', true, 'book_id', v_id, 'cover_url', v_url);
end $$;

revoke all on function public.admin_book_cover_set(text, text) from public, anon;
grant execute on function public.admin_book_cover_set(text, text) to authenticated;

-- ------------------------------------------------------- 4) game payload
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
                       'cover_url', b.cover_url,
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
$function$;

grant execute on function public.curriculum_public() to anon, authenticated;

-- ------------------------------------------------------- 5) admin editor payload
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
                         'sort', b.sort, 'active', b.active, 'cover_url', b.cover_url,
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
end $function$;

revoke all on function public.admin_curriculum() from public, anon;
grant execute on function public.admin_curriculum() to authenticated;

-- ------------------------------------------------------- 6) verify
select 'cover_url column' as check, count(*)::text as n
  from information_schema.columns
 where table_schema = 'public' and table_name = 'curriculum_books' and column_name = 'cover_url'
union all
select 'bucket covers', count(*)::text from storage.buckets where id = 'covers'
union all
select 'policies on covers', count(*)::text from pg_policies
 where schemaname = 'storage' and tablename = 'objects' and policyname like 'covers_%'
union all
select 'fn admin_book_cover_set', count(*)::text from pg_proc where proname = 'admin_book_cover_set'
union all
select 'curriculum_public has cover_url',
       case when position('cover_url' in pg_get_functiondef('public.curriculum_public()'::regprocedure)) > 0 then '1' else '0' end
union all
select 'admin_curriculum has cover_url',
       case when position('cover_url' in pg_get_functiondef('public.admin_curriculum()'::regprocedure)) > 0 then '1' else '0' end;

commit;
