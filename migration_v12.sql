-- migration_v12: student_reset_progress (game reset button) + cleanup of temp schema-dump helpers
create or replace function public.student_reset_progress(p_token text)
returns jsonb
language plpgsql
security definer
set search_path to 'public', 'extensions', 'pg_temp'
as $function$
declare st public.students;
begin
  st := public.auth_student(p_token);
  delete from public.student_state where student_id = st.id;
  update public.students set last_seen = now() where id = st.id;
  return jsonb_build_object('ok', true);
end $function$;

revoke all on function public.student_reset_progress(text) from public;
grant execute on function public.student_reset_progress(text) to anon, authenticated;

drop function if exists public.admin_schema_dump();
drop function if exists public.__ddl();
