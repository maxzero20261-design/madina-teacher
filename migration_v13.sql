-- migration_v13: game_config (dashboard-editable game content overrides)
create table if not exists public.game_config (
  key text primary key,
  value jsonb not null,
  updated_by uuid,
  updated_at timestamp with time zone not null default now()
);
alter table public.game_config enable row level security;
revoke all on public.game_config from anon, authenticated;

create or replace function public.game_config_public()
returns jsonb
language plpgsql
security definer
set search_path to 'public', 'extensions', 'pg_temp'
as $function$
declare v jsonb;
begin
  select coalesce(jsonb_object_agg(gc.key, gc.value), '{}'::jsonb) into v from public.game_config gc;
  return jsonb_build_object('ok', true, 'sections', v);
end $function$;

create or replace function public.admin_game_config_save(p_key text, p_value jsonb)
returns jsonb
language plpgsql
security definer
set search_path to 'public', 'extensions', 'pg_temp'
as $function$
begin
  perform public.admin_guard();
  if p_key is null or btrim(p_key) = '' then
    raise exception 'bad_key' using errcode = '22023';
  end if;
  if p_value is null then
    raise exception 'bad_value' using errcode = '22023';
  end if;
  insert into public.game_config as gc (key, value, updated_by, updated_at)
  values (p_key, p_value, auth.uid(), now())
  on conflict (key) do update set value = excluded.value, updated_by = excluded.updated_by, updated_at = now();
  return jsonb_build_object('ok', true);
end $function$;

create or replace function public.admin_game_config_delete(p_key text)
returns jsonb
language plpgsql
security definer
set search_path to 'public', 'extensions', 'pg_temp'
as $function$
begin
  perform public.admin_guard();
  delete from public.game_config where key = p_key;
  return jsonb_build_object('ok', true);
end $function$;

revoke all on function public.game_config_public() from public;
grant execute on function public.game_config_public() to anon, authenticated;
revoke all on function public.admin_game_config_save(text, jsonb) from public;
grant execute on function public.admin_game_config_save(text, jsonb) to authenticated;
revoke all on function public.admin_game_config_delete(text) from public;
grant execute on function public.admin_game_config_delete(text) to authenticated;
