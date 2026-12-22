-- =====================================================================
-- مدينة العلم — ترقية ٣: الوحوش
--   اسم الوحش = «وحش مستوى N» (من level)، والصفة تفضل في القاعدة بس
--   وعمرها ما تتصدّر للعبة.
-- =====================================================================

alter table public.monsters add column if not exists level integer;
alter table public.monsters add column if not exists attribute text;
alter table public.monsters add column if not exists mode text;
alter table public.monsters add column if not exists settings jsonb not null default '{}'::jsonb;

-- ١) الاسم القديم (الكذب/الشك/...) بيتحفظ في عمود الصفة
update public.monsters set attribute = name where attribute is null;

-- ٢) التأثير والإعدادات من الـnotes القديمة (كانت JSON كامل)
update public.monsters
   set mode = coalesce(mode, notes::jsonb ->> 'mode'),
       settings = case when settings = '{}'::jsonb then (notes::jsonb - 'mode') else settings end
 where notes is not null and btrim(notes) like '{%';

-- ٣) توزيع المستويات بالترتيب المتصاعد (hp/gold) والاسم من المستوى
update public.monsters m
   set level = v.lvl,
       name  = 'وحش مستوى ' || v.lvl
  from (values
          ('mon-kizb', 1),
          ('mon-ghafla', 2),
          ('mon-isti3jal', 3),
          ('mon-shakk', 4),
          ('mon-hasad', 5),
          ('mon-kibr', 6)
       ) as v(slug, lvl)
 where m.slug = v.slug;

-- أي وحش تاني مالوش مستوى: نكمّل من آخر رقم
update public.monsters
   set level = coalesce(level, 1),
       name  = 'وحش مستوى ' || coalesce(level, 1)
 where level is null;

alter table public.monsters alter column level set default 1;
alter table public.monsters alter column level set not null;

do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'monsters_level_range') then
    alter table public.monsters add constraint monsters_level_range check (level between 1 and 99);
  end if;
end $$;

-- ٤) الصفة تفضل جوّه القاعدة: صلاحيات على مستوى الأعمدة
--    (RLS لوحده مش كفاية لأن anon معاه grant select على الجدول كله)
revoke select on public.monsters from anon, authenticated;
grant select (id, slug, name, enabled, power, level, updated_at) on public.monsters to anon, authenticated;

-- ٥) حفظ الوحش بكل حقوله (الاسم بيتولّد من المستوى)
drop function if exists public.admin_monster_save(uuid, text, text, boolean, integer, text);
create or replace function public.admin_monster_save(
  p_id uuid, p_slug text, p_level integer, p_enabled boolean, p_power integer,
  p_attribute text, p_mode text, p_gold integer, p_notes text
) returns public.monsters
language plpgsql security definer set search_path = public, pg_temp as $$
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
end $$;

revoke all on function public.admin_monster_save(uuid,text,integer,boolean,integer,text,text,integer,text) from public, anon;
grant execute on function public.admin_monster_save(uuid,text,integer,boolean,integer,text,text,integer,text) to authenticated;

revoke all on function public.admin_monsters_list() from public, anon;
grant execute on function public.admin_monsters_list() to authenticated;
