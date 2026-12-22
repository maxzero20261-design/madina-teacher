-- migration_v31_space_storage.sql
-- Include Storage usage in the admin space counter.
-- Until now admin_space_total() measured only Postgres rows; book covers live in the
-- Storage bucket "covers", which has its own 1 GB quota on the free plan.
-- This adds storage_bytes / storage_objects / storage_limit_bytes / storage_buckets
-- and total_used_bytes (database + storage). Still an ESTIMATE for the database part:
-- no indexes, no WAL, no shared curriculum tables.
-- Run after migration_v30_book_covers.sql.
begin;

create or replace function public.admin_space_total()
returns jsonb
language plpgsql stable security definer set search_path to 'public', 'pg_temp' as $$
declare
  v_db bigint;
  v_students bigint;
  v_attempts bigint;
  v_storage bigint := 0;
  v_objects bigint := 0;
  v_buckets jsonb := '[]'::jsonb;
begin
  perform public.admin_guard();
  select pg_database_size(current_database()) into v_db;
  select coalesce(sum(pg_column_size(s)), 0) into v_students
    from public.students s where s.deleted_at is null;
  select coalesce(sum(pg_column_size(a)), 0) into v_attempts from public.attempts a;
  begin
    select coalesce(sum(case when (o.metadata->>'size') ~ '^[0-9]+$'
                             then (o.metadata->>'size')::bigint else 0 end), 0),
           count(*)
      into v_storage, v_objects
      from storage.objects o
     where o.bucket_id = 'covers';
    select coalesce(jsonb_agg(jsonb_build_object('bucket', x.bucket_id, 'objects', x.n, 'bytes', x.b))
                    order by x.b desc, x.bucket_id), '[]'::jsonb)
      into v_buckets
      from (
        select o.bucket_id,
               count(*) as n,
               coalesce(sum(case when (o.metadata->>'size') ~ '^[0-9]+$'
                                 then (o.metadata->>'size')::bigint else 0 end), 0) as b
          from storage.objects o
         group by 1
      ) x;
  exception when insufficient_privilege then
    v_storage := 0;
    v_objects := 0;
    v_buckets := '[]'::jsonb;
  end;
  return jsonb_build_object(
    'db_bytes', v_db,
    'students_bytes', v_students,
    'attempts_bytes', v_attempts,
    'free_plan_db_limit_bytes', 524288000,
    'storage_bytes', v_storage,
    'storage_objects', v_objects,
    'storage_limit_bytes', 1073741824,
    'storage_buckets', v_buckets,
    'total_used_bytes', v_db + v_storage
  );
end $$;

revoke all on function public.admin_space_total() from public, anon;
grant execute on function public.admin_space_total() to authenticated;

select 'fn admin_space_total' as check, count(*)::text as n
  from pg_proc where proname = 'admin_space_total'
union all
select 'has storage_bytes',
       case when position('storage_bytes' in pg_get_functiondef('public.admin_space_total()'::regprocedure)) > 0
            then '1' else '0' end
union all
select 'exec (authenticated)',
       has_function_privilege('authenticated', 'public.admin_space_total()', 'execute')::text
union all
select 'covers bucket', count(*)::text from storage.buckets where id = 'covers'
union all
select 'cover objects', count(*)::text from storage.objects where bucket_id = 'covers';

commit;
