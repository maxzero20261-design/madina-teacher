-- ============================================================================
-- migration_v35_state_sync_lww.sql
-- مزامنة حالة الطالب: last-write-wins بدل الدمج المونوتوني.
--
-- المشكلة (تقرير المراجعة، P0 #١) — متحققة على القاعدة الحية:
--   student_sync_progress بتدمج حالة العميل مع المخزّنة بـ merge_progress،
--   والدمج بياخد الأعلى للأرقام والاتحاد للمصفوفات، فالحالة مبتنقصش أبداً:
--     • الكارت المستخدم بيرجع (اختبرت: بعت {c1:1} والسيرفر رجّع {c1:2}).
--     • تحدي اليوم بيفضل «خلص» للأبد وإجابات الأمس بترجع
--       (اختبرت: يوم جديد done:false رجع {done:true, ans:[false,true]}).
--   الذهب سليم على القاعدة الحية (بيجي من دفتر السيرفر) — مش بنلمسه.
--
-- الحل: دالة جديدة student_state_push بتكتب الحالة زي ما هي (LWW بتايم ستامب
-- العميل، وأي حالة أقدم من المخزّنة بترجع من غير كتابة)، وبتاخد الذهب من
-- player_profiles مش من العميل. الدالة القديمة student_sync_progress بتفضل
-- زي ما هي عشان العملاء القدامى ما يقفوش؛ العميل الجديد بينادي الجديدة
-- وبيرجع للقديمة لو الجديدة مش موجودة (fallback).
--
-- idempotent: يتنفذ أكتر من مرة بأمان.
-- ============================================================================
begin;

-- ١) تايم ستامب العميل على صف الحالة
alter table public.student_state
  add column if not exists client_ts bigint not null default 0;

comment on column public.student_state.client_ts is
  'وقت آخر كتابة من العميل (ms). أساس last-write-wins في student_state_push.';

-- ٢) دفتر الذهب: أي طالب عنده ذهب في حالته وملوش صف في player_profiles ياخد صف
--    (عشان ما يخسرش ذهبه لما الذهب يبقى مصدره السيرفر)
insert into public.player_profiles (student_id, gold)
select s.student_id,
       greatest(0, coalesce(nullif(s.state -> 'res' ->> 'gold', '')::bigint, 0))
  from public.student_state s
 where jsonb_typeof(s.state -> 'res') = 'object'
   and coalesce(nullif(s.state -> 'res' ->> 'gold', '')::bigint, 0) > 0
   and not exists (select 1 from public.player_profiles p where p.student_id = s.student_id)
on conflict (student_id) do nothing;

-- ٣) الحالة اللي بترجع للعميل: الذهب والمستوى من دفتر السيرفر، مش من العميل
create or replace function public.state_authoritative(p_state jsonb, p_student uuid)
 returns jsonb
 language plpgsql
 stable
 security definer
 set search_path to 'public', 'pg_temp'
as $function$
declare
  v jsonb := coalesce(p_state, '{}'::jsonb);
  g bigint;
begin
  select gold into g from public.player_profiles where student_id = p_student;
  if g is null then
    g := greatest(0, coalesce(nullif(v -> 'res' ->> 'gold', '')::bigint, 0));
    insert into public.player_profiles (student_id, gold) values (p_student, g)
    on conflict (student_id) do nothing;
  end if;
  if jsonb_typeof(v -> 'res') = 'object' then
    v := jsonb_set(v, '{res,gold}', to_jsonb(g), true);
  else
    v := jsonb_set(v, '{res}', jsonb_build_object('gold', g), true);
  end if;
  return v;
end $function$
;

-- ٤) المزامنة الجديدة: LWW، مفيش دمج، والذهب من السيرفر
create or replace function public.student_state_push(
  p_token text,
  p_state jsonb,
  p_client_ts bigint
)
 returns jsonb
 language plpgsql
 security definer
 set search_path to 'public', 'extensions', 'pg_temp'
as $function$
declare
  st public.students;
  cur jsonb;
  v_rev bigint := 0;
  v_stored_ts bigint := 0;
  v_ts bigint;
  incoming jsonb;
  v_now_ms bigint := (extract(epoch from clock_timestamp()) * 1000)::bigint;
begin
  st := public.auth_student(p_token);

  if p_state is null or jsonb_typeof(p_state) <> 'object' then
    raise exception 'bad_state' using errcode = '22023';
  end if;
  if octet_length(p_state::text) > 262144 then
    raise exception 'state_too_big' using errcode = '54000';
  end if;

  -- ساعة العميل مقصوصة على وقت السيرفر: ساعة متقدمة مش بتسبق، وساعة متأخرة
  -- (أو null) بتتحسب دلوقتي — عشان العميل ما يقفلش نفسه بره اللعبة
  v_ts := case
            when p_client_ts is null then v_now_ms
            when p_client_ts > v_now_ms then v_now_ms
            when p_client_ts < v_now_ms - 86400000 then v_now_ms - 86400000
            else p_client_ts
          end;

  select state, rev, client_ts into cur, v_rev, v_stored_ts
    from public.student_state
   where student_id = st.id
     for update;

  -- حالة أقدم من المخزّنة: بنرجّع المخزّن زي ما هو من غير كتابة
  if cur is not null and v_ts < coalesce(v_stored_ts, 0) then
    update public.students set last_seen = now() where id = st.id;
    return jsonb_build_object(
      'ok', true, 'rev', v_rev, 'stale', true,
      'state', public.state_authoritative(cur, st.id));
  end if;

  -- العميل مش بيكتب الذهب: بيتشال من الحالة الجاية وبيتحط من الدفتر في الرد
  incoming := p_state;
  if jsonb_typeof(incoming -> 'res') = 'object' then
    incoming := jsonb_set(incoming, '{res}', (incoming -> 'res') - 'gold');
  end if;

  if cur is null then
    insert into public.student_state (student_id, state, rev, client_ts)
    values (st.id, incoming, 1, v_ts)
    returning rev into v_rev;
  else
    update public.student_state
       set state = incoming, rev = coalesce(v_rev, 0) + 1, client_ts = v_ts, updated_at = now()
     where student_id = st.id
     returning rev into v_rev;
  end if;

  update public.students set last_seen = now() where id = st.id;

  return jsonb_build_object(
    'ok', true, 'rev', v_rev,
    'state', public.state_authoritative(incoming, st.id));
end $function$
;

revoke all on function public.student_state_push(text, jsonb, bigint) from public;
grant execute on function public.student_state_push(text, jsonb, bigint) to anon, authenticated;

-- ٥) نبلّغ PostgREST يقرأ الـschema من جديد
notify pgrst, 'reload schema';

commit;
