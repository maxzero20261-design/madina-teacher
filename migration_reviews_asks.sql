-- ============================================================
-- مدينة العلم — المراجعة المتباعدة + «مش فاهم»
-- المصدر: 2026-12-23_reviews_asks.sql (اللي بعته محمد)
-- اتظبط في نسختين بس (الباقي زي ما هو):
--   ١) student_id_by_token كان بيقرا students.token — العمود ده مش موجود
--      في الجدول (فيه token_hash)، فبقى يستخدم public.token_hash().
--   ٢) teacher_student_reviews وstudent_id_by_token: سحب EXECUTE من
--      public/anon (security definer + Postgres بيدي EXECUTE لـPUBLIC).
-- التحقق على القاعدة الحية (٢٣ ديسمبر): الجدولين public.asks وpublic.reviews
-- موجودين (الرد 42501 صلاحيات، مش 404)، والدوال الخمسة مش موجودة (404 PGRST202)
-- — يعني الملف ده ما اتنفذش على الحي قبل كده.
-- آمن التكرار: كل الأوامر IF NOT EXISTS / CREATE OR REPLACE.
-- ============================================================

-- 1) جدول المراجعة -------------------------------------------------
create table if not exists public.reviews (
  id          uuid primary key default gen_random_uuid(),
  student_id  uuid not null,
  doc_id      uuid not null,
  q_index     int  not null,
  stage       int  not null default 1,
  due_on      date not null default (current_date + 1),
  wrong_count int  not null default 0,
  right_count int  not null default 0,
  graduated   boolean not null default false,
  last_seen_at timestamptz not null default now(),
  created_at  timestamptz not null default now(),
  unique (student_id, doc_id, q_index)
);

create index if not exists reviews_due_idx
  on public.reviews (student_id, due_on)
  where graduated = false;

alter table public.reviews enable row level security;

-- 2) جدول «مش فاهم» ------------------------------------------------
create table if not exists public.asks (
  id         uuid primary key default gen_random_uuid(),
  student_id uuid not null,
  doc_id     uuid not null,
  para_index int  not null,
  note       text,
  resolved   boolean not null default false,
  created_at timestamptz not null default now(),
  unique (student_id, doc_id, para_index)
);

create index if not exists asks_open_idx
  on public.asks (student_id, created_at desc)
  where resolved = false;

alter table public.asks enable row level security;

-- 3) دالة مساعدة: من التوكن للطالب --------------------------------
-- ⚠️ لو اسم عمود التوكن في جدول students مش "token"، عدّل السطر اللي
--    جوّه الـ SELECT بس. باقي الملف مش هيتأثر.
create or replace function public.student_id_by_token(p_token text)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare v uuid;
begin
  -- ⚠️ اتعدّل: جدول students مفيهوش عمود token، فيه token_hash
  --    فبنستخدم public.token_hash() زي باقي دوال المشروع.
  select id into v from public.students where token_hash = public.token_hash(p_token) limit 1;
  return v;
end $$;

-- 4) RPC: مزامنة قايمة المراجعة من اللعبة ---------------------------
-- p_items = [{ "doc": "<uuid>", "q": 3, "stage": 2, "due": "2026-12-26",
--              "wrong": 1, "right": 2, "graduated": false }, ...]
create or replace function public.student_review_sync(p_token text, p_items jsonb)
returns int
language plpgsql
security definer
set search_path = public
as $$
declare
  v_student uuid := public.student_id_by_token(p_token);
  v_count int := 0;
  it jsonb;
begin
  if v_student is null then
    raise exception 'bad token' using errcode = '28000';
  end if;

  for it in select * from jsonb_array_elements(coalesce(p_items, '[]'::jsonb)) loop
    insert into public.reviews as r
      (student_id, doc_id, q_index, stage, due_on, wrong_count, right_count, graduated, last_seen_at)
    values
      (v_student,
       (it->>'doc')::uuid,
       (it->>'q')::int,
       coalesce((it->>'stage')::int, 1),
       coalesce((it->>'due')::date, current_date + 1),
       coalesce((it->>'wrong')::int, 0),
       coalesce((it->>'right')::int, 0),
       coalesce((it->>'graduated')::boolean, false),
       now())
    on conflict (student_id, doc_id, q_index) do update set
      stage        = excluded.stage,
      due_on       = excluded.due_on,
      wrong_count  = excluded.wrong_count,
      right_count  = excluded.right_count,
      graduated    = excluded.graduated,
      last_seen_at = now();
    v_count := v_count + 1;
  end loop;

  return v_count;
end $$;

-- 5) RPC: اللي مستني مراجعة النهاردة -------------------------------
create or replace function public.student_review_due(p_token text)
returns table (doc_id uuid, q_index int, stage int, due_on date)
language plpgsql
security definer
set search_path = public
as $$
declare v_student uuid := public.student_id_by_token(p_token);
begin
  if v_student is null then
    raise exception 'bad token' using errcode = '28000';
  end if;
  return query
    select r.doc_id, r.q_index, r.stage, r.due_on
    from public.reviews r
    where r.student_id = v_student
      and r.graduated = false
      and r.due_on <= current_date
    order by r.due_on, r.q_index;
end $$;

-- 6) RPC: تسجيل «مش فاهم» ------------------------------------------
create or replace function public.student_ask_add(
  p_token text, p_doc uuid, p_para int, p_note text default null
) returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare v_student uuid := public.student_id_by_token(p_token);
        v_id uuid;
begin
  if v_student is null then
    raise exception 'bad token' using errcode = '28000';
  end if;
  insert into public.asks as a (student_id, doc_id, para_index, note)
  values (v_student, p_doc, p_para, p_note)
  on conflict (student_id, doc_id, para_index) do update
    set note = coalesce(excluded.note, a.note), resolved = false
  returning a.id into v_id;
  return v_id;
end $$;

-- 7) RPC: المعلم يشوف مراجعة طالب معيّن (اختياري) -------------------
-- لو لوحة المعلم بتستخدم teacher-api، ممكن تتنادى من هناك بـ service role.
create or replace function public.teacher_student_reviews(p_student uuid)
returns table (doc_id uuid, q_index int, stage int, due_on date, wrong_count int, right_count int, graduated boolean)
language sql
security definer
set search_path = public
as $$
  select doc_id, q_index, stage, due_on, wrong_count, right_count, graduated
  from public.reviews
  where student_id = p_student
  order by due_on, q_index;
$$;

-- 8) صلاحيات: الدوال دي بتتنادى بمفتاح anon من اللعبة ---------------
revoke all on function public.student_review_sync(text, jsonb)   from public;
revoke all on function public.student_review_due(text)           from public;
revoke all on function public.student_ask_add(text, uuid, int, text) from public;
grant execute on function public.student_review_sync(text, jsonb) to anon, authenticated;
grant execute on function public.student_review_due(text)         to anon, authenticated;
grant execute on function public.student_ask_add(text, uuid, int, text) to anon, authenticated;

-- teacher_student_reviews بتاخد student_id وبتقرا مراجعاته، فمينفعش anon
-- يناديها (Postgres بيدي EXECUTE لـPUBLIC افتراضيًا). نفس معاملة teacher_asks_list.
revoke all on function public.teacher_student_reviews(uuid) from public, anon;
revoke all on function public.student_id_by_token(text) from public, anon;

-- الجداول نفسها: مفيش وصول مباشر من anon — كل الوصول عن طريق الدوال.
revoke all on public.reviews from anon, authenticated;
revoke all on public.asks    from anon, authenticated;

-- ============================================================
-- للتأكد بعد التشغيل:
--   select count(*) from public.reviews;
--   select count(*) from public.asks;
-- للرجوع (لو حبيت):
--   drop function if exists public.student_review_sync(text, jsonb);
--   drop function if exists public.student_review_due(text);
--   drop function if exists public.student_ask_add(text, uuid, int, text);
--   drop function if exists public.teacher_student_reviews(uuid);
--   drop function if exists public.student_id_by_token(text);
--   drop table if exists public.reviews;
--   drop table if exists public.asks;
-- ============================================================
