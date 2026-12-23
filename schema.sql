-- =====================================================================
-- مدينة العلم — مخطط القاعدة الكامل (single source of truth)
-- اتولّد: ٢٤ ديسمبر ٢٠٢٦، من ميجريشنز الريبو v2 → v36 (مع schema_legacy_dump.sql كأساس للجداول)
-- ---------------------------------------------------------------------
-- قواعد التوليد (اتّبعتت حرفيًا):
--   • الدالة: النسخة الأخيرة اللي اتعرفت بيها (بمفتاح الاسم + أنواع الوسائط).
--   • الجدول: التعريف اللي فيه أكبر عدد أعمدة، وكل `alter table add column` اللي بعده محفوظ.
--   • الفهرس: أول تعريف (وكله بـ if not exists).
--   • السياسة: آخر تعريف، ومسبوق بـ drop policy if exists.
--   • الترتيب: إضافات → جداول → أعمدة → مفاتيح أساسية → مفاتيح أجنبية → قيود →
--     فهارس → دوال → سياسات وtriggers وصلاحيات وفحوصات.
--
-- التحقق (٢٤ ديسمبر ٢٠٢٦):
--   • الملف بيبني قاعدة فاضية بالكامل على PostgreSQL 16 من غير ولا خطأ واحد.
--   • ١٢٢ من ١٢٩ دالة في الملف موجودة على القاعدة الحية بنفس الاسم والوسائط.
--     الثلاثة الناقصين: guard_publish (دالة trigger مش بتتعرض على الـAPI)،
--     وstate_authoritative + student_state_push (من migration_v35 ولسه ما اتنفذتش).
--   • ٣١ جدول كلهم موجودين على القاعدة الحية.
--
-- ⚠️ حاجات موجودة على القاعدة الحية ومش في الريبو (فمش هنا):
--   1) migration_v33 / v34 — الإشعارات: جدول notifications ودوال
--      notif_list / notif_read / notif_unread. اللوحة بتستخدمهم.
--   2) دوال الاقتصاد: student_econ_claim / student_econ_credit /
--      student_econ_spend / student_review_sync.
--   3) النسخة الحية من student_sync_progress (بترجّع xp/level/rank من
--      player_profiles) — اللي هنا نسخة الريبو القديمة.
--   أي بناء جديد للقاعدة لازم ياخد التلاتة دول من القاعدة الحية الأول.
--
-- ⚠️ تصحيح مقصود واحد: admin_space_total في migration_v31_space_storage.sql
-- فيها خطأ صياغة (order by مكتوب برّه أقواس jsonb_agg) فالميجريشن ده ما كانش
-- بيتنفذ أصلاً. هنا اتصحّح مكان الـorder by جوه jsonb_agg، والمنطق زي ما هو.
--
-- ملاحظة: create extension pgcrypto/uuid-ossp محتاجة تكون متاحة؛ على Supabase متاحة.
-- =====================================================================


-- ======================== 0) الإضافات ========================

-- =====================================================================
-- مدينة العلم — مخطط القاعدة الكامل (public)
-- تم التصدير من القاعدة الحية: 2026-12-22 16:58 UTC
-- =====================================================================

create extension if not exists pgcrypto;

create extension if not exists "uuid-ossp";

-- ======================== 1) الجداول ========================

create table if not exists public.admins (user_id uuid not null,
  note text,
  created_at timestamp with time zone default now() not null)
;

create table if not exists public.app_settings (key text primary key,
  value integer not null,
  updated_at timestamp with time zone not null default now(),
  updated_by uuid)
;

create table if not exists public.attempts (id bigint generated always as identity not null,
  student_id uuid not null,
  doc_id text not null,
  question_id text,
  q_text text,
  ok boolean not null,
  ms integer,
  client_id text not null,
  at timestamp with time zone default now() not null)
;

create table if not exists public.classes (id uuid default gen_random_uuid() not null,
  code text not null,
  name text not null,
  teacher_id uuid not null,
  created_at timestamp with time zone default now() not null,
  archived boolean default false not null,
  school_id uuid)
;

create table if not exists public.class_doc_levels (class_id uuid not null,
  doc_id text not null,
  level integer not null,
  updated_at timestamp with time zone not null default now(),
  primary key (class_id, doc_id))
;

create table if not exists public.students (id uuid default gen_random_uuid() not null,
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
  device_bound_at timestamp with time zone)
;

create table if not exists public.class_events (id bigint generated always as identity primary key,
  class_id uuid not null,
  student_id uuid not null,
  kind text not null check (kind in ('mastery', 'level')),
  payload jsonb not null default '{}'::jsonb,
  created_at timestamp with time zone not null default now())
;

create table if not exists public.curriculum_books (id text not null,
  tab_id text not null,
  name text not null,
  sub text,
  icon text,
  note text,
  is_ref boolean default false not null,
  sort integer default 0 not null,
  active boolean default true not null,
  updated_at timestamp with time zone default now() not null)
;

create table if not exists public.curriculum_book_docs (book_id  text not null,
  doc_id   text not null,
  position integer not null default 0,
  primary key (book_id, doc_id))
;

create table if not exists public.curriculum_tabs (id text not null,
  name text not null,
  sub text,
  icon text,
  sort integer default 0 not null,
  active boolean default true not null,
  updated_at timestamp with time zone default now() not null)
;

create table if not exists public.missions (id uuid primary key default gen_random_uuid(),
  slug text not null,
  title text not null,
  sub text,
  kind text not null,
  doc_ids text[] not null default '{}',
  target_correct integer not null default 5,
  time_limit_sec integer,
  xp_reward integer not null default 0,
  gold_reward integer not null default 0,
  level_min integer not null default 1,
  daily_cap integer not null default 1,
  enabled boolean not null default true,
  sort integer not null default 0,
  settings jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  constraint missions_kind_check check (kind in ('daily', 'compensation', 'dungeon', 'gate')),
  constraint missions_target_check check (target_correct >= 1))
;

create table if not exists public.daily_assignments (student_id uuid not null,
  day date not null,
  mission_id uuid not null,
  status text not null default 'assigned',
  run_id uuid,
  xp_awarded integer not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  primary key (student_id, day),
  constraint daily_assignments_status_check check (status in ('assigned', 'passed', 'failed', 'compensated', 'expired')))
;

create table if not exists public.device_conflicts (id bigint generated always as identity not null,
  student_id uuid not null,
  at timestamp with time zone default now() not null,
  resolved boolean default false not null)
;

create table if not exists public.device_transfer_attempts (id bigserial primary key,
  student_id uuid not null,
  ok boolean not null default false,
  created_at timestamp with time zone not null default now())
;

create table if not exists public.docs (id uuid default gen_random_uuid() not null,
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
  deleted_at timestamp with time zone)
;

create table if not exists public.game_config (key text primary key,
  value jsonb not null,
  updated_by uuid,
  updated_at timestamp with time zone not null default now())
;

create table if not exists public.login_attempts (id bigint generated always as identity not null,
  key_hash text not null,
  ok boolean not null,
  at timestamp with time zone default now() not null)
;

create table if not exists public.login_locks (key_hash text not null,
  until timestamp with time zone not null,
  reason text)
;

create table if not exists public.mastery (student_id uuid not null,
  doc_id text not null,
  stamped boolean default false not null,
  attempts integer default 0 not null,
  correct integer default 0 not null,
  updated_at timestamp with time zone default now() not null)
;

create table if not exists public.mission_runs (id uuid primary key default gen_random_uuid(),
  mission_id uuid not null,
  student_id uuid not null,
  kind text not null default 'daily',
  status text not null default 'open',
  correct integer not null default 0,
  wrong integer not null default 0,
  started_at timestamptz not null default now(),
  ends_at timestamptz,
  finished_at timestamptz,
  xp_awarded integer not null default 0,
  gold_awarded integer not null default 0,
  comp_day date,
  meta jsonb not null default '{}'::jsonb,
  deleted_at timestamptz,
  constraint mission_runs_status_check check (status in ('open', 'passed', 'failed', 'expired', 'canceled')))
;

create table if not exists public.monsters (id uuid default gen_random_uuid() not null,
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
  settings jsonb default '{}'::jsonb not null)
;

create table if not exists public.plans (id uuid default gen_random_uuid() not null,
  name text not null,
  max_students integer,
  price_egp integer default 0 not null,
  duration_days integer default 30 not null,
  active boolean default true not null,
  sort integer default 0 not null,
  created_at timestamp with time zone default now() not null)
;

create table if not exists public.player_profiles (student_id uuid primary key,
  xp bigint not null default 0,
  level integer not null default 1,
  rank text not null default 'E',
  streak_days integer not null default 0,
  best_streak integer not null default 0,
  last_daily_on date,
  gold bigint not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz)
;

create table if not exists public.questions (id uuid default gen_random_uuid() not null,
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
  deleted_at timestamp with time zone)
;

create table if not exists public.recovery_throttle (class_id uuid not null,
  fails integer default 0 not null,
  window_start timestamp with time zone default now() not null)
;

create table if not exists public.schools (id uuid default gen_random_uuid() not null,
  name text not null,
  archived boolean default false not null,
  created_at timestamp with time zone default now() not null,
  deleted_at timestamp with time zone)
;

create table if not exists public.student_moves (id bigserial primary key,
  student_id uuid not null,
  from_class_id uuid,
  to_class_id uuid,
  moved_by uuid,
  moved_at timestamp with time zone not null default now())
;

create table if not exists public.student_state (student_id uuid not null,
  state jsonb not null,
  rev bigint default 1 not null,
  updated_at timestamp with time zone default now() not null)
;

create table if not exists public.teacher_subscriptions (id uuid default gen_random_uuid() not null,
  teacher_id uuid not null,
  plan_id uuid not null,
  status text default 'pending'::text not null,
  starts_at timestamp with time zone,
  expires_at timestamp with time zone,
  amount_egp integer default 0 not null,
  payment_ref text,
  created_by uuid,
  created_at timestamp with time zone default now() not null)
;

create table if not exists public.teachers (user_id uuid not null,
  school_id uuid,
  full_name text,
  disabled boolean default false not null,
  created_at timestamp with time zone default now() not null,
  uid text,
  deleted_at timestamp with time zone)
;

create table if not exists public.xp_events (id bigint generated always as identity primary key,
  student_id uuid not null,
  kind text not null,
  xp integer not null default 0,
  gold integer not null default 0,
  ref_id uuid,
  note text,
  at timestamptz not null default now(),
  deleted_at timestamptz)
;

-- ======================== 2) الأعمدة المضافة ========================

-- =====================================================================
-- مدينة العلم — ترقية ٢
--   ١) كود المعلم (UID) القصير: TCH-XXXXX للدخول بدل UUID
--   ٢) عمود الصعوبة (level) في جدول questions
-- =====================================================================

-- ---------------------------- ١) كود المعلم ----------------------------
alter table public.teachers add column if not exists uid text;

-- ---------------------------- ٢) صعوبة السؤال ----------------------------
alter table public.questions add column if not exists level text;

-- =====================================================================
-- ٣) حذف ناعم (deleted_at) + إخفاء المحذوف من اللوحة ومن اللعبة
-- =====================================================================
alter table public.docs      add column if not exists deleted_at timestamptz;

alter table public.questions add column if not exists deleted_at timestamptz;

alter table public.monsters  add column if not exists deleted_at timestamptz;

alter table public.schools   add column if not exists deleted_at timestamptz;

alter table public.teachers  add column if not exists deleted_at timestamptz;

-- =====================================================================
-- مدينة العلم — ترقية ٣: الوحوش
--   اسم الوحش = «وحش مستوى N» (من level)، والصفة تفضل في القاعدة بس
--   وعمرها ما تتصدّر للعبة.
-- =====================================================================

alter table public.monsters add column if not exists level integer;

alter table public.monsters add column if not exists attribute text;

alter table public.monsters add column if not exists mode text;

alter table public.monsters add column if not exists settings jsonb not null default '{}'::jsonb;

-- =====================================================================
-- مدينة العلم — ترقية ٤: تسجيل الطالب
--   الطالب يسجّل مرة واحدة: كود الفصل + الاسم + رقم التليفون (اختياري)
--   وبعدها بيدخل بتوكن على الموبايل، أو يسترجع حسابه بالكود/الرقم.
-- =====================================================================

-- ---------------------------- الأعمدة الناقصة ----------------------------
alter table public.students add column if not exists phone text;

alter table public.students add column if not exists deleted_at timestamptz;

-- =====================================================================
-- مدينة العلم — ترقية ٧: تسجيل الطالب النهائي
--   • كل طالب ليه كود شخصي (٨ خانات) = كلمة السر
--   • اللعبة مفتوحة للجميع؛ الكود اختياري ويربط الطالب بمدرس
--   • ربط الجهاز + تنبيه device_conflict
--   • Rate limit في القاعدة: ٥ محاولات/دقيقة ثم قفل ١٥ دقيقة
--   • رسالة فشل موحّدة (مفيش enumeration)
-- =====================================================================

alter table public.students add column if not exists code_hash text;

alter table public.students add column if not exists code_set_at timestamptz;

alter table public.students add column if not exists device_bound_at timestamptz;

alter table public.students add column if not exists code_plain text;

-- =====================================================================
-- migration_v16: plan class limit (max_classes)
-- ---------------------------------------------------------------------
-- plans.max_classes is NULLABLE and NULL means NO LIMIT (not zero).
-- The dashboard gate only applies when a plan carries a number.
-- Safe to re-run.
-- =====================================================================

alter table public.plans add column if not exists max_classes integer;

-- ---------------------------------------------------------------- 1) data
alter table public.curriculum_books add column if not exists pdf_url text;

alter table public.docs add column if not exists level integer not null default 1;

-- ------------------------------------------------------- 1) contact phone
alter table public.teacher_subscriptions add column if not exists contact_phone text;

-- ------------------------------------------------------- 1) column
alter table public.curriculum_books add column if not exists cover_url text;

-- ١) تايم ستامب العميل على صف الحالة
alter table public.student_state
  add column if not exists client_ts bigint not null default 0;

-- ======================== 3) المفاتيح الأساسية والقيود الفريدة ========================

alter table public.admins add constraint admins_pkey PRIMARY KEY (user_id);

alter table public.attempts add constraint attempts_pkey PRIMARY KEY (id);

alter table public.attempts add constraint attempts_student_id_client_id_key UNIQUE (student_id, client_id);

alter table public.classes add constraint classes_pkey PRIMARY KEY (id);

alter table public.classes add constraint classes_code_key UNIQUE (code);

alter table public.curriculum_books add constraint curriculum_books_pkey PRIMARY KEY (id);

alter table public.curriculum_tabs add constraint curriculum_tabs_pkey PRIMARY KEY (id);

alter table public.device_conflicts add constraint device_conflicts_pkey PRIMARY KEY (id);

alter table public.docs add constraint docs_pkey PRIMARY KEY (id);

alter table public.docs add constraint docs_slug_key UNIQUE (slug);

alter table public.login_attempts add constraint login_attempts_pkey PRIMARY KEY (id);

alter table public.login_locks add constraint login_locks_pkey PRIMARY KEY (key_hash);

alter table public.mastery add constraint mastery_pkey PRIMARY KEY (student_id, doc_id);

alter table public.monsters add constraint monsters_pkey PRIMARY KEY (id);

alter table public.monsters add constraint monsters_slug_key UNIQUE (slug);

alter table public.plans add constraint plans_pkey PRIMARY KEY (id);

alter table public.questions add constraint questions_pkey PRIMARY KEY (id);

alter table public.recovery_throttle add constraint recovery_throttle_pkey PRIMARY KEY (class_id);

alter table public.schools add constraint schools_pkey PRIMARY KEY (id);

alter table public.student_state add constraint student_state_pkey PRIMARY KEY (student_id);

alter table public.students add constraint students_pkey PRIMARY KEY (id);

alter table public.teacher_subscriptions add constraint teacher_subscriptions_pkey PRIMARY KEY (id);

alter table public.teachers add constraint teachers_pkey PRIMARY KEY (user_id);

-- ======================== 4) المفاتيح الأجنبية ========================

alter table public.admins add constraint admins_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

alter table public.attempts add constraint attempts_student_id_fkey FOREIGN KEY (student_id) REFERENCES students(id) ON DELETE CASCADE;

alter table public.classes add constraint classes_school_id_fkey FOREIGN KEY (school_id) REFERENCES schools(id) ON DELETE SET NULL;

alter table public.classes add constraint classes_teacher_id_fkey FOREIGN KEY (teacher_id) REFERENCES auth.users(id) ON DELETE CASCADE;

alter table public.curriculum_book_docs add constraint curriculum_book_docs_book_id_fkey FOREIGN KEY (book_id) REFERENCES curriculum_books(id) ON DELETE CASCADE;

alter table public.curriculum_books add constraint curriculum_books_tab_id_fkey FOREIGN KEY (tab_id) REFERENCES curriculum_tabs(id) ON DELETE CASCADE;

alter table public.device_conflicts add constraint device_conflicts_student_id_fkey FOREIGN KEY (student_id) REFERENCES students(id) ON DELETE CASCADE;

alter table public.docs add constraint docs_reviewed_by_fkey FOREIGN KEY (reviewed_by) REFERENCES auth.users(id);

alter table public.mastery add constraint mastery_student_id_fkey FOREIGN KEY (student_id) REFERENCES students(id) ON DELETE CASCADE;

alter table public.questions add constraint questions_doc_id_fkey FOREIGN KEY (doc_id) REFERENCES docs(id) ON DELETE CASCADE;

alter table public.questions add constraint questions_reviewed_by_fkey FOREIGN KEY (reviewed_by) REFERENCES auth.users(id);

alter table public.recovery_throttle add constraint recovery_throttle_class_id_fkey FOREIGN KEY (class_id) REFERENCES classes(id) ON DELETE CASCADE;

alter table public.student_state add constraint student_state_student_id_fkey FOREIGN KEY (student_id) REFERENCES students(id) ON DELETE CASCADE;

alter table public.students add constraint students_class_id_fkey FOREIGN KEY (class_id) REFERENCES classes(id) ON DELETE CASCADE;

alter table public.teacher_subscriptions add constraint teacher_subscriptions_created_by_fkey FOREIGN KEY (created_by) REFERENCES auth.users(id);

alter table public.teacher_subscriptions add constraint teacher_subscriptions_plan_id_fkey FOREIGN KEY (plan_id) REFERENCES plans(id);

alter table public.teacher_subscriptions add constraint teacher_subscriptions_teacher_id_fkey FOREIGN KEY (teacher_id) REFERENCES auth.users(id) ON DELETE CASCADE;

alter table public.teachers add constraint teachers_school_id_fkey FOREIGN KEY (school_id) REFERENCES schools(id) ON DELETE SET NULL;

alter table public.teachers add constraint teachers_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

-- ======================== 4ب) مفاتيح أجنبية كانت مدمجة في تعريف الجدول ========================

alter table class_doc_levels add constraint class_doc_levels_class_id_fkey foreign key (class_id) references public.classes(id) on delete cascade;

alter table class_events add constraint class_events_class_id_fkey foreign key (class_id) references public.classes(id) on delete cascade;

alter table class_events add constraint class_events_student_id_fkey foreign key (student_id) references public.students(id) on delete cascade;

alter table daily_assignments add constraint daily_assignments_student_id_fkey foreign key (student_id) references public.students(id) on delete cascade;

alter table daily_assignments add constraint daily_assignments_mission_id_fkey foreign key (mission_id) references public.missions(id) on delete cascade;

alter table device_transfer_attempts add constraint device_transfer_attempts_student_id_fkey foreign key (student_id) references public.students(id) on delete cascade;

alter table mission_runs add constraint mission_runs_mission_id_fkey foreign key (mission_id) references public.missions(id) on delete cascade;

alter table mission_runs add constraint mission_runs_student_id_fkey foreign key (student_id) references public.students(id) on delete cascade;

alter table player_profiles add constraint player_profiles_student_id_fkey foreign key (student_id) references public.students(id) on delete cascade;

alter table student_moves add constraint student_moves_student_id_fkey foreign key (student_id) references public.students(id) on delete cascade;

alter table xp_events add constraint xp_events_student_id_fkey foreign key (student_id) references public.students(id) on delete cascade;

-- ======================== 5) قيود أخرى ========================

alter table public.attempts add constraint attempts_ms_check CHECK (((ms IS NULL) OR ((ms >= 0) AND (ms <= 3600000))));

alter table public.classes add constraint classes_code_check CHECK ((code ~ '^[0-9A-Z]{6}$'::text));

alter table public.classes add constraint classes_name_check CHECK (((char_length(name) >= 1) AND (char_length(name) <= 80)));

alter table public.docs add constraint docs_review_state_check CHECK ((review_state = ANY (ARRAY['pending'::text, 'approved'::text, 'rejected'::text])));

alter table public.docs add constraint docs_status_check CHECK ((status = ANY (ARRAY['draft'::text, 'published'::text, 'archived'::text])));

alter table public.docs add constraint docs_title_check CHECK (((char_length(title) >= 1) AND (char_length(title) <= 200)));

alter table public.monsters add constraint monsters_level_range CHECK (((level >= 1) AND (level <= 99)));

alter table public.monsters add constraint monsters_power_check CHECK (((power >= 0) AND (power <= 100)));

alter table public.plans add constraint plans_duration_days_check CHECK (((duration_days >= 1) AND (duration_days <= 3650)));

alter table public.plans add constraint plans_price_egp_check CHECK ((price_egp >= 0));

alter table public.questions add constraint questions_level_shape CHECK (((level IS NULL) OR ((char_length(level) >= 1) AND (char_length(level) <= 20))));

alter table public.questions add constraint questions_prompt_check CHECK (((char_length(prompt) >= 1) AND (char_length(prompt) <= 500)));

alter table public.questions add constraint questions_review_state_check CHECK ((review_state = ANY (ARRAY['pending'::text, 'approved'::text, 'rejected'::text])));

alter table public.questions add constraint questions_status_check CHECK ((status = ANY (ARRAY['draft'::text, 'published'::text, 'archived'::text])));

alter table public.schools add constraint schools_name_check CHECK (((char_length(name) >= 1) AND (char_length(name) <= 120)));

alter table public.students add constraint students_display_name_check CHECK (((char_length(display_name) >= 1) AND (char_length(display_name) <= 40)));

alter table public.students add constraint students_phone_shape CHECK (((phone IS NULL) OR (phone ~ '^[0-9]{8,15}$'::text)));

alter table public.teacher_subscriptions add constraint teacher_subscriptions_status_check CHECK ((status = ANY (ARRAY['pending'::text, 'active'::text, 'expired'::text, 'cancelled'::text])));

alter table public.teachers add constraint teachers_uid_shape CHECK (((uid IS NULL) OR (uid ~ '^TCH-[2-9A-HJ-NP-Z]{5}$'::text)));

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

alter table public.monsters alter column level set default 1;

alter table public.monsters alter column level set not null;

alter table public.plans enable row level security;

alter table public.teacher_subscriptions enable row level security;

alter table public.login_attempts enable row level security;

alter table public.login_locks enable row level security;

alter table public.device_conflicts enable row level security;

alter table public.curriculum_tabs enable row level security;

alter table public.curriculum_books enable row level security;

alter table public.curriculum_book_docs enable row level security;

alter table public.game_config enable row level security;

-- migration_v14: 25 ready-made student codes per class (nullable name) + teacher/student naming
alter table public.students alter column display_name drop not null;

alter table public.class_events enable row level security;

alter table public.docs alter column level set default 1;

alter table public.docs alter column level set not null;

alter table public.docs drop constraint if exists docs_level_range;

alter table public.docs add constraint docs_level_range check (level >= 1 and level <= 10);

alter table public.class_doc_levels drop constraint if exists class_doc_levels_level_range;

alter table public.class_doc_levels add constraint class_doc_levels_level_range check (level >= 1 and level <= 10);

alter table public.class_doc_levels enable row level security;

alter table public.device_transfer_attempts enable row level security;

alter table public.app_settings enable row level security;

alter table public.student_moves enable row level security;

-- ------------------------------------------------------------------ 3) rls
alter table public.player_profiles enable row level security;

alter table public.missions enable row level security;

alter table public.mission_runs enable row level security;

alter table public.daily_assignments enable row level security;

alter table public.xp_events enable row level security;

-- ======================== 6) الفهارس ========================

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

-- الرقم فريد جوه الفصل (لو موجود)
create unique index if not exists students_class_phone_uniq
  on public.students (class_id, phone) where phone is not null and deleted_at is null;

create index if not exists students_phone_idx
  on public.students (phone) where phone is not null;

create unique index if not exists class_events_once
  on public.class_events (student_id, kind, (coalesce(payload->>'doc', '')));

create index if not exists class_events_class_time
  on public.class_events (class_id, created_at desc);

create index if not exists class_doc_levels_doc_idx on public.class_doc_levels (doc_id);

create index if not exists device_transfer_attempts_student_idx
  on public.device_transfer_attempts (student_id, created_at desc);

create unique index if not exists subs_one_pending_per_teacher
  on public.teacher_subscriptions (teacher_id)
  where status = 'pending';

create unique index if not exists missions_slug_uq
  on public.missions (slug) where deleted_at is null;

create index if not exists mission_runs_student_idx
  on public.mission_runs (student_id, started_at desc);

create index if not exists mission_runs_open_idx
  on public.mission_runs (student_id, status) where status = 'open';

create unique index if not exists mission_runs_comp_uq
  on public.mission_runs (student_id, mission_id, comp_day)
  where comp_day is not null and deleted_at is null;

create index if not exists xp_events_student_idx
  on public.xp_events (student_id, at desc);

create unique index if not exists xp_events_once_uq
  on public.xp_events (student_id, kind, ref_id)
  where ref_id is not null and deleted_at is null;

-- ======================== 7) إسقاط تعريفات قديمة ========================

drop function if exists public.admin_teachers_list();

-- حفظ السؤال بقى بياخد الصعوبة (توقيع جديد، فبنعيد إنشاء الدالة)
drop function if exists public.admin_question_save(uuid,uuid,integer,text,jsonb,integer,text,text);

drop policy if exists docs_public_read on public.docs;

drop policy if exists questions_public_read on public.questions;

drop policy if exists monsters_public_read on public.monsters;

drop function if exists public.admin_teachers_list();

-- ٥) حفظ الوحش بكل حقوله (الاسم بيتولّد من المستوى)
drop function if exists public.admin_monster_save(uuid, text, text, boolean, integer, text);

-- ---------------------------- تسجيل طالب جديد ----------------------------
drop function if exists public.student_register(text, text, text);

-- ---------------------------- دخول / استرجاع ----------------------------
-- p_key: كود الفصل أو رقم التليفون. p_name: مطلوب لما يدخل بكود الفصل.
drop function if exists public.student_login(text, text);

-- ---------------------------- بيانات الطالب ----------------------------
drop function if exists public.student_me(text);

-- ---------------------------- حفظ التقدم ----------------------------
drop function if exists public.student_save_progress(text, jsonb, bigint);

-- ---------------------------- طلاب المعلم ----------------------------
-- بتحتاج جلسة معلم (JWT) — مش توكن طالب.
drop function if exists public.teacher_students();

-- الدخول/الاسترجاع: كود الفصل + الاسم. مفيش بحث بالرقم خالص.
drop function if exists public.student_login(text, text);

-- ---------------------------- ٥) تسجيل الطالب: من غير قيد على الرقم + علامة over_limit ----------------------------
drop function if exists public.student_register(text, text, text);

-- ---------------------------- الدخول بالكود + الاسم ----------------------------
drop function if exists public.student_login(text, text);

-- ---------------------------- تسجيل الطالب: تطبيع الاسم ----------------------------
drop function if exists public.student_register(text, text, text);

-- ---------------------------- دخول الطالب ----------------------------
drop function if exists public.student_login(text, text);

-- ---------------------------- قائمة طلاب المعلم ----------------------------
drop function if exists public.teacher_students();

-- =====================================================================
-- مدينة العلم — ترقية ٧٫١: إصلاح rate limit + عقد الأخطاء الجديد
--   (الملف ده بيستبدل rate_guard/rate_record/student_login/student_login_phone
--    اللي في migration_v7.sql — نفّذه بعد migration_v7.sql)
-- =====================================================================

drop function if exists public.rate_guard(text);

drop function if exists public.student_login(text, text);

drop function if exists public.student_login_phone(text, text);

-- =====================================================================
-- مدينة العلم — ترقية ٩: تشديد الصلاحيات + دالة الدور للواجهة الموحّدة
-- =====================================================================

-- ١) دوال اختبار اتسيبت في القاعدة وبتتنفذ من anon — تتشال
drop function if exists public.__diag();

drop function if exists public.__v7_test();

drop function if exists public.admin_schema_dump();

drop function if exists public.__ddl();

-- ---------------------------------------------------------------- 5) existing save functions
-- admin_doc_save: add p_level (drop the old 8-arg version so there is no overload)
drop function if exists public.admin_doc_save(uuid, text, text, text, integer, integer, jsonb, text);

-- admin_curriculum_book_save: add p_pdf_url (drop the old version so there is no overload)
drop function if exists public.admin_curriculum_book_save(text, text, text, text, text, text, boolean, integer, boolean, text[]);

drop function if exists public.teacher_class_codes(uuid);

-- ------------------------------------------------ 2) admin list with the number
drop function if exists public.admin_students_list(integer);

-- ------------------------------------------------------- 3) request a plan
drop function if exists public.teacher_request_plan(uuid);

-- ------------------------------------------------------- 7) request list + phone
drop function if exists public.admin_subscriptions_list();

drop policy if exists covers_public_read on storage.objects;

drop policy if exists covers_auth_insert on storage.objects;

drop policy if exists covers_auth_update on storage.objects;

drop policy if exists covers_auth_delete on storage.objects;

-- تعطيل فحص أجسام الدوال وقت الإنشاء (دوال SQL بتستدعي دوال معرّفة بعدها)
set check_function_bodies = off;

-- ======================== 8) الدوال ========================

create or replace function public.admin_activate_subscription(p_sub_id uuid, p_days integer default null)
returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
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
end $$;

create or replace function public.admin_classes_list()
returns table (
  class_id uuid, code text, name text, teacher_name text, school_name text,
  students bigint, attempts bigint, created_at timestamptz, archived boolean
)
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform public.admin_guard();
  return query
    select c.id, c.code, c.name, t.full_name, sc.name,
           coalesce(st.n, 0), coalesce(at.n, 0), c.created_at, c.archived
      from public.classes c
      left join public.teachers t on t.user_id = c.teacher_id
      left join public.schools sc on sc.id = c.school_id
      left join (select class_id, count(*) n from public.students group by 1) st on st.class_id = c.id
      left join (select s.class_id, count(*) n from public.attempts a
                   join public.students s on s.id = a.student_id group by 1) at on at.class_id = c.id
     order by c.created_at desc;
end $$;

-- نفس الدالة للأدمن
create or replace function public.admin_create_student(p_class_id uuid, p_name text, p_phone text default null)
returns jsonb language sql security definer set search_path = public, pg_temp as $$
  select public.teacher_create_student(p_class_id, p_name, p_phone);
$$;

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

create or replace function public.admin_curriculum_book_delete(p_id text)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  perform public.admin_guard();
  delete from public.curriculum_books where id = p_id;
  return jsonb_build_object('ok', true);
end $$;

create or replace function public.admin_curriculum_book_save(
  p_id text, p_tab text, p_name text, p_sub text, p_icon text,
  p_note text, p_is_ref boolean, p_sort integer, p_active boolean, p_docs text[]
) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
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
end $$;

create or replace function public.admin_curriculum_tab_delete(p_id text)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  perform public.admin_guard();
  delete from public.curriculum_tabs where id = p_id;
  return jsonb_build_object('ok', true);
end $$;

-- ---------------------------- حفظ من الإدارة ----------------------------
create or replace function public.admin_curriculum_tab_save(
  p_id text, p_name text, p_sub text, p_icon text, p_sort integer, p_active boolean
) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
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
end $$;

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

-- القوائم بتخفي المحذوف
create or replace function public.admin_docs_list()
returns setof public.docs
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform public.admin_guard();
  return query select * from public.docs where deleted_at is null order by order_index, created_at;
end $$;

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

create or replace function public.admin_monsters_list()
returns setof public.monsters
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform public.admin_guard();
  return query select * from public.monsters where deleted_at is null order by slug;
end $$;

-- =====================================================================
-- migration_v15: admin_overview ignores archived / soft-deleted rows
-- ---------------------------------------------------------------------
-- The overview counters counted rows that were already archived or
-- soft-deleted (e.g. an archived doc still showed up in docs_pending).
-- This replaces the function so every counter filters those out.
-- Run in Supabase SQL Editor. Safe to re-run.
-- =====================================================================

create or replace function public.admin_overview()
returns jsonb
language plpgsql
stable security definer
set search_path to 'public', 'pg_temp'
as $function$
declare out jsonb;
begin
  perform public.admin_guard();
  select jsonb_build_object(
    'schools', (select count(*) from public.schools where not archived and deleted_at is null),
    'teachers', (select count(*) from public.teachers where not disabled and deleted_at is null),
    'classes', (select count(*) from public.classes where not archived),
    'students', (select count(*) from public.students where deleted_at is null),
    'attempts', (select count(*) from public.attempts),
    'docs_pending', (select count(*) from public.docs where review_state = 'pending' and deleted_at is null),
    'questions_pending', (select count(*) from public.questions where review_state = 'pending' and deleted_at is null),
    'docs_published', (select count(*) from public.docs where status = 'published' and deleted_at is null),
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
end $function$;

create or replace function public.admin_plan_save(
  p_id uuid, p_name text, p_max integer, p_price integer, p_days integer, p_active boolean, p_sort integer
) returns public.plans
language plpgsql security definer set search_path = public, pg_temp as $$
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
end $$;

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

-- تعبئة الصعوبة دفعة واحدة: [{slug, ord, lvl}, ...]
create or replace function public.admin_question_levels(p_rows jsonb)
returns integer
language plpgsql security definer set search_path = public, pg_temp as $$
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
end $$;

create or replace function public.admin_question_save(
  p_id uuid, p_doc_id uuid, p_order integer, p_prompt text,
  p_choices jsonb, p_answer integer, p_explanation text, p_status text, p_level text
) returns public.questions
language plpgsql security definer set search_path = public, pg_temp as $$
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
end $$;

-- تغيير الصعوبة بس (من الجدول في اللوحة)
create or replace function public.admin_question_set_level(p_id uuid, p_level text)
returns text
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  perform public.admin_guard();
  update public.questions
     set level = nullif(btrim(coalesce(p_level, '')), ''), updated_at = now()
   where id = p_id;
  if not found then raise exception 'question_not_found' using errcode = 'P0002'; end if;
  return p_level;
end $$;

create or replace function public.admin_questions_list(p_doc_id uuid)
returns setof public.questions
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform public.admin_guard();
  return query select * from public.questions
                where doc_id = p_doc_id and deleted_at is null
                order by order_index, created_at;
end $$;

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

create or replace function public.admin_schools_list()
returns setof public.schools
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform public.admin_guard();
  return query select * from public.schools where deleted_at is null order by created_at;
end $$;

-- الحذف الناعم: بيرجّع عدد الأسئلة اللي اتشالت مع الوثيقة
create or replace function public.admin_soft_delete(p_kind text, p_id uuid)
returns integer
language plpgsql security definer set search_path = public, pg_temp as $$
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
end $$;

create or replace function public.admin_stats()
returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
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
end $$;

-- ------------------------------------------------------- 1) fixed function
create or replace function public.admin_students_list(p_limit integer default 300)
returns table (
  student_id uuid, display_name text, class_id uuid, class_code text, class_name text,
  teacher_name text, attempts bigint, correct bigint, last_seen timestamptz, joined_at timestamptz, mastered bigint,
  phone text, device_bound boolean
)
language plpgsql stable security definer set search_path = public, pg_temp as $$
#variable_conflict use_column
begin
  perform public.admin_guard();
  return query
    select s.id, s.display_name, s.class_id, c.code, c.name, t.full_name,
           coalesce(a.n, 0), coalesce(a.ok, 0), s.last_seen, s.joined_at, coalesce(m.n, 0),
           coalesce(public.norm_phone(s.phone), '')::text, (s.device_hash is not null)
      from public.students s
      join public.classes c on c.id = s.class_id
      left join public.teachers t on t.user_id = c.teacher_id
      left join (select student_id, count(*) n, count(*) filter (where ok) ok
                   from public.attempts group by 1) a on a.student_id = s.id
      left join (select student_id, count(*) n from public.mastery
                  where stamped group by 1) m on m.student_id = s.id
     where s.deleted_at is null
     order by coalesce(s.last_seen, s.joined_at) desc
     limit greatest(1, least(coalesce(p_limit, 300), 1000));
end $$;

create or replace function public.admin_subscriptions_list()
returns table (
  subscription_id uuid, teacher_id uuid, teacher_name text, teacher_uid text,
  plan_id uuid, plan_name text, status text, amount_egp integer,
  starts_at timestamptz, expires_at timestamptz, days_left integer,
  students integer, max_students integer, created_at timestamptz, contact_phone text
)
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform public.admin_guard();
  return query
    select ts.id, ts.teacher_id, t.full_name, t.uid,
           ts.plan_id, p.name, ts.status, ts.amount_egp,
           ts.starts_at, ts.expires_at,
           case when ts.expires_at is null then null
                else greatest(0, ceil(extract(epoch from (ts.expires_at - now())) / 86400))::int end,
           public.teacher_student_count(ts.teacher_id), p.max_students, ts.created_at,
           coalesce(public.norm_phone(ts.contact_phone), '')::text
      from public.teacher_subscriptions ts
      left join public.teachers t on t.user_id = ts.teacher_id
      left join public.plans p on p.id = ts.plan_id
     order by ts.created_at desc;
end $$;

-- توليد كود فريد لمعلّم، مع إعادة المحاولة لو حصل تصادم
create or replace function public.admin_teacher_reserve_uid(p_user_id uuid)
returns text
language plpgsql security definer set search_path = public, pg_temp as $$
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
end $$;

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

create or replace function public.admin_teachers_list()
returns table (user_id uuid, uid text, email text, full_name text, school_id uuid, school_name text, disabled boolean, created_at timestamptz)
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform public.admin_guard();
  return query
    select t.user_id, t.uid, u.email::text, t.full_name, t.school_id, s.name, t.disabled, t.created_at
      from public.teachers t
      left join auth.users u on u.id = t.user_id
      left join public.schools s on s.id = t.school_id
     where t.deleted_at is null
     order by t.created_at;
end $$;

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

-- ------------------------------------------------------- 1) class limit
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
  v_limit int;
  v_count int;
begin
  if uid is null then
    raise exception 'not_signed_in' using errcode = '28000';
  end if;
  if char_length(clean) < 1 then clean := 'فصل جديد'; end if;

  v_limit := public.setting_int('max_classes_per_teacher', 0);
  if v_limit > 0 then
    select count(*) into v_count
      from public.classes
     where teacher_id = uid and archived = false;
    if v_count >= v_limit then
      raise exception 'classes_limit:%', v_limit using errcode = '23514';
    end if;
  end if;

  insert into public.classes (code, name, teacher_id)
  values (public.mk_class_code(), left(clean, 80), uid)
  returning * into c;

  return jsonb_build_object('class_id', c.id, 'code', c.code, 'name', c.name);
end $function$;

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

-- =====================================================================
-- مدينة العلم — ترقية ١١: دمج تقدم الطالب + الخروج
--   student_sync_progress: بيدمج تقدم اللعبة مع اللي على السيرفر (مفيش مسح)
--   student_logout: بيبطّل التوكن
-- =====================================================================

create or replace function public.merge_progress(a jsonb, b jsonb)
returns jsonb language sql immutable set search_path = public, pg_temp as $$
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
$$;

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

-- ---------------------------- توليد الكود ----------------------------
create or replace function public.mk_student_code()
returns text language plpgsql volatile set search_path = public, extensions, pg_temp as $$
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
end $$;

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

-- =====================================================================
-- مدينة العلم — ترقية ٦ (الشكل النهائي لتسجيل الطالب)
--   الدخول: كود الفصل + الاسم، أو رقم التليفون المسجل، أو التوكن المحلي.
--   تغيير الرقم: بكود الفصل بس.
-- =====================================================================

create or replace function public.norm_name(p text) returns text
language sql immutable set search_path = public, pg_temp as $$
  select lower(regexp_replace(btrim(coalesce(p, '')), '\s+', ' ', 'g'));
$$;

create or replace function public.norm_student_code(p text)
returns text language sql immutable set search_path = public, pg_temp as $$
  select upper(regexp_replace(coalesce(p, ''), '[^A-Za-z0-9]', '', 'g'));
$$;

-- ---------------------------- أدوات ----------------------------
create or replace function public.phone_digits(p text) returns text
language sql immutable set search_path = public, pg_temp as $$
  select nullif(regexp_replace(coalesce(p, ''), '\D', '', 'g'), '');
$$;

create or replace function public.plans_list()
returns setof public.plans
language sql stable security definer set search_path = public, pg_temp as $$
  select * from public.plans where active order by sort, price_egp;
$$;

-- ---------- 4) push_attempts: unchanged behaviour + real events ----------
create or replace function public.push_attempts(p_token text, p_rows jsonb)
returns integer
language plpgsql
security definer
set search_path to 'public', 'extensions', 'pg_temp'
as $function$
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
  v_was boolean;
  v_now boolean;
  v_mastered bigint;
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

    v_at := least(greatest(coalesce(nullif(r->>'at', '')::timestamptz, now()), now() - interval '7 days'), now());

    select stamped into v_was from public.mastery where student_id = st.id and doc_id = v_doc;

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

      select stamped into v_now from public.mastery where student_id = st.id and doc_id = v_doc;

      if coalesce(v_now, false) and not coalesce(v_was, false) then
        perform public.class_event_log(st.id, 'mastery', v_doc);
        select count(*) into v_mastered from public.mastery
         where student_id = st.id and stamped;
        if v_mastered > 0 and v_mastered % 3 = 0 then
          perform public.class_event_log(st.id, 'level', v_mastered::text);
        end if;
      end if;
    end if;
  end loop;

  update public.students set last_seen = now() where id = st.id;
  return n;
end $function$;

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

create or replace function public.rate_guard(p_key text)
returns text language plpgsql security definer set search_path = public, extensions, pg_temp as $$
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
end $$;

create or replace function public.rate_record(p_key text, p_ok boolean)
returns void language plpgsql security definer set search_path = public, extensions, pg_temp as $$
declare
  v_key text := encode(digest(coalesce(p_key, ''), 'sha256'), 'hex');
begin
  insert into public.login_attempts (key_hash, ok) values (v_key, p_ok);
  if p_ok then
    delete from public.login_locks where key_hash = v_key;
    delete from public.login_attempts where key_hash = v_key and not ok;
  end if;
end $$;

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

-- ---------------------------- تغيير الرقم (بكود الفصل) ----------------------------
create or replace function public.student_change_phone(p_code text, p_name text, p_new_phone text)
returns jsonb
language plpgsql security definer set search_path = public, extensions, pg_temp as $$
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
end $$;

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

-- ---------------------------------------------------------------- 1) login
create or replace function public.student_login(p_code text, p_device_id text default null)
 returns jsonb
 language plpgsql
 security definer
 set search_path to 'public', 'extensions', 'pg_temp'
as $function$
declare
  v_code text := public.norm_student_code(p_code);
  v_dev text := btrim(coalesce(p_device_id, ''));
  v_key text := 'code:' || public.norm_student_code(p_code);
  v_hash text;
  v_guard text;
  st public.students;
  c public.classes;
  v_token text;
begin
  if char_length(v_code) < 6 then
    return jsonb_build_object('ok', false, 'error', 'invalid_code');
  end if;
  if char_length(v_dev) < 8 then
    return jsonb_build_object('ok', false, 'error', 'device_required');
  end if;

  v_guard := public.rate_guard(v_key);
  if v_guard is not null then
    return jsonb_build_object('ok', false, 'error', v_guard);
  end if;

  select * into st from public.students
   where code_hash = public.token_hash(v_code) and deleted_at is null
   limit 1;
  if st.id is null then
    perform public.rate_record(v_key, false);
    return jsonb_build_object('ok', false, 'error', 'invalid_code');
  end if;
  perform public.rate_record(v_key, true);

  v_hash := public.token_hash(v_dev);

  if st.device_hash is null then
    update public.students
       set device_hash = v_hash, device_bound_at = now(), last_seen = now()
     where id = st.id
     returning * into st;
  elsif st.device_hash <> v_hash then
    insert into public.device_conflicts (student_id) values (st.id);
    update public.students set last_seen = now() where id = st.id;
    return jsonb_build_object(
      'ok', false,
      'error', 'device_taken',
      'can_transfer', (public.norm_phone(st.phone) <> '')
    );
  else
    update public.students set last_seen = now() where id = st.id;
  end if;

  select * into c from public.classes where id = st.class_id;
  v_token := encode(gen_random_bytes(24), 'hex');
  update public.students set token_hash = public.token_hash(v_token) where id = st.id;

  return jsonb_build_object('ok', true, 'token', v_token, 'student', public.student_public(st, c));
end $function$;

-- ---------------------------- الدخول بالرقم المسجل ----------------------------
create or replace function public.student_login_by_phone(p_phone text)
returns jsonb
language plpgsql security definer set search_path = public, extensions, pg_temp as $$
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
end $$;

create or replace function public.student_login_phone(p_phone text, p_device_id text default null)
returns jsonb language plpgsql security definer set search_path = public, extensions, pg_temp as $$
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
end $$;

create or replace function public.student_logout(p_token text)
returns jsonb
language plpgsql security definer set search_path = public, extensions, pg_temp as $$
declare
  st public.students;
begin
  st := public.auth_student(p_token);
  update public.students
     set token_hash = public.token_hash(encode(gen_random_bytes(24), 'hex'))
   where id = st.id;
  return jsonb_build_object('ok', true);
end $$;

create or replace function public.student_me(p_token text)
returns jsonb
language plpgsql security definer set search_path = public, extensions, pg_temp as $$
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
end $$;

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

create or replace function public.student_register(p_code text, p_name text, p_phone text default null)
returns jsonb
language plpgsql security definer set search_path = public, extensions, pg_temp as $$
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
end $$;

create or replace function public.student_save_progress(p_token text, p_state jsonb, p_rev bigint default null)
returns jsonb
language plpgsql security definer set search_path = public, extensions, pg_temp as $$
declare
  v_rev bigint;
begin
  v_rev := public.put_state(p_token, p_state, p_rev);
  return jsonb_build_object('ok', true, 'rev', v_rev);
end $$;

create or replace function public.student_sync_progress(p_token text, p_state jsonb)
returns jsonb
language plpgsql security definer set search_path = public, extensions, pg_temp as $$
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
end $$;

-- الباقة السارية للمعلم (بتتحدد من expires_at في السيرفر)
create or replace function public.teacher_active_plan(p_teacher uuid)
returns public.teacher_subscriptions
language sql stable security definer set search_path = public, pg_temp as $$
  select ts.* from public.teacher_subscriptions ts
   where ts.teacher_id = p_teacher and ts.status = 'active'
     and ts.expires_at is not null and ts.expires_at > now()
   order by ts.expires_at desc limit 1;
$$;

-- ------------------------------------------------------- 1) add a student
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
  v_cap int;
  v_count int;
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

  v_cap := public.setting_int('max_students_per_class', 30);
  if v_cap > 0 then
    select count(*) into v_count
      from public.students s
     where s.class_id = c.id
       and s.deleted_at is null
       and (coalesce(btrim(s.display_name), '') <> '' or s.last_seen is not null);
    if v_count >= v_cap then
      raise exception 'class_full:%', v_cap using errcode = '23514';
    end if;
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
end $function$;

-- بحث الدخول بالكود: بيرجّع إيميل الحساب الداخلي (خدمة السيرفر بس)
create or replace function public.teacher_login_lookup(p_uid text)
returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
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
$$;

-- بيانات المعلم نفسه (لرأس الصفحة)
create or replace function public.teacher_me()
returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('uid', t.uid, 'full_name', t.full_name, 'school', s.name, 'disabled', t.disabled)
    from public.teachers t
    left join public.schools s on s.id = t.school_id
   where t.user_id = auth.uid();
$$;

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
    'plan', jsonb_build_object('id', p.id, 'name', p.name, 'max_students', p.max_students, 'max_classes', p.max_classes,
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

create or replace function public.teacher_over_limit(p_teacher uuid)
returns boolean language plpgsql stable security definer set search_path = public, pg_temp as $$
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
end $$;

create or replace function public.teacher_request_plan(p_plan_id uuid)
returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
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
end $$;

create or replace function public.teacher_reset_device(p_student_id uuid)
returns jsonb language plpgsql security definer set search_path = public, extensions, pg_temp as $$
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
end $$;

create or replace function public.teacher_reset_student_code(p_student_id uuid)
returns jsonb language plpgsql security definer set search_path = public, extensions, pg_temp as $$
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
end $$;

-- عدد طلاب المعلم
create or replace function public.teacher_student_count(p_teacher uuid)
returns integer language sql stable security definer set search_path = public, pg_temp as $$
  select count(*)::int
    from public.students s
    join public.classes c on c.id = s.class_id
   where c.teacher_id = p_teacher and s.deleted_at is null;
$$;

create or replace function public.teacher_students()
returns table (
  student_id uuid, name text, phone_last4 text, shared_phone boolean,
  class_id uuid, class_code text, class_name text,
  has_code boolean, device_bound boolean, device_conflict boolean,
  attempts bigint, correct bigint, accuracy integer,
  mastered bigint, last_seen_at timestamptz, joined_at timestamptz
)
language plpgsql stable security definer set search_path = public, extensions, pg_temp as $$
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
end $$;

CREATE OR REPLACE FUNCTION public.token_hash(p_token text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public', 'extensions', 'pg_temp'
AS $function$
  select encode(digest(coalesce(p_token, ''), 'sha256'), 'hex');
$function$
;

-- ٣) دالة الدور: الواجهة بتعرف بيها مين داخل (أدمن/معلم) قبل ما ترسم التنقل
create or replace function public.whoami()
returns jsonb language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  uid uuid := auth.uid();
  t public.teachers;
  em text;
begin
  if uid is null then
    raise exception 'not_signed_in' using errcode = '28000';
  end if;
  select * into t from public.teachers where user_id = uid;
  select email into em from auth.users where id = uid;
  return jsonb_build_object(
    'user_id', uid,
    'email', em,
    'admin', public.is_admin(),
    'teacher_uid', t.uid,
    'teacher_name', t.full_name,
    'teacher_disabled', coalesce(t.disabled, false),
    'has_teacher_row', t.user_id is not null
  );
end $$;

create or replace function public.student_public(p_student public.students, p_class public.classes)
returns jsonb
language sql immutable set search_path = public, pg_temp as $$
  select jsonb_build_object(
    'id', p_student.id,
    'name', p_student.display_name,
    'phone_last4', case when p_student.phone is null then null else right(p_student.phone, 4) end,
    'joined_at', p_student.joined_at,
    'last_seen_at', p_student.last_seen,
    'class', jsonb_build_object('code', p_class.code, 'name', p_class.name)
  );
$$;

-- ---------------------------- ربط الجهاز ----------------------------
create or replace function public.bind_device(p_student public.students, p_device_id text)
returns public.students
language plpgsql security definer set search_path = public, extensions, pg_temp as $$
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
end $$;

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

-- ------------------------------------------------------- 3) 30 codes per class
create or replace function public.teacher_generate_codes(p_class_id uuid, p_count int default 30)
returns jsonb
language plpgsql
security definer
set search_path to 'public', 'extensions', 'pg_temp'
as $function$
declare
  uid uuid := auth.uid();
  c public.classes;
  n int := least(greatest(coalesce(p_count, 30), 1), 200);
  i int := 0;
  tries int;
  v_code text;
  v_codes text[] := '{}';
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
  while i < n loop
    tries := 0;
    loop
      tries := tries + 1;
      v_code := public.mk_student_code();
      exit when not exists (select 1 from public.students where code_hash = public.token_hash(v_code));
      if tries > 40 then
        raise exception 'code_exhausted' using errcode = 'P0001';
      end if;
    end loop;
    insert into public.students (class_id, display_name, token_hash, code_hash, code_plain, code_set_at)
    values (c.id, null, public.token_hash(encode(gen_random_bytes(24), 'hex')),
            public.token_hash(v_code), v_code, now());
    v_codes := v_codes || v_code;
    i := i + 1;
  end loop;
  return jsonb_build_object('ok', true, 'count', n, 'codes', to_jsonb(v_codes));
end $function$;

create or replace function public.teacher_class_codes(p_class_id uuid)
returns table (
  code text,
  student_name text,
  used boolean,
  last_seen timestamp with time zone,
  student_id uuid,
  phone text,
  device_bound boolean
)
language plpgsql
security definer
set search_path to 'public', 'extensions', 'pg_temp'
as $function$
declare
  uid uuid := auth.uid();
  c public.classes;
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
  return query
    select coalesce(s.code_plain, '—')::text,
           s.display_name,
           (s.last_seen is not null),
           s.last_seen,
           s.id,
           coalesce(public.norm_phone(s.phone), '')::text,
           (s.device_hash is not null)
      from public.students s
     where s.class_id = c.id and s.deleted_at is null
     order by (s.code_plain is null), s.code_plain nulls last, s.joined_at;
end $function$;

create or replace function public.teacher_set_student_name(p_student_id uuid, p_name text)
returns jsonb
language plpgsql
security definer
set search_path to 'public', 'extensions', 'pg_temp'
as $function$
declare
  uid uuid := auth.uid();
  st public.students;
  c public.classes;
  v_name text := left(regexp_replace(btrim(coalesce(p_name, '')), '\s+', ' ', 'g'), 40);
begin
  if uid is null then
    raise exception 'not_signed_in' using errcode = '28000';
  end if;
  select * into st from public.students where id = p_student_id and deleted_at is null;
  if st.id is null then
    raise exception 'student_not_found' using errcode = 'P0002';
  end if;
  select * into c from public.classes where id = st.class_id;
  if c.teacher_id <> uid and not public.is_admin() then
    raise exception 'not_your_student' using errcode = '42501';
  end if;
  if char_length(v_name) < 2 then
    raise exception 'bad_name' using errcode = '22023';
  end if;
  if exists (select 1 from public.students
              where class_id = st.class_id and id <> st.id and deleted_at is null
                and public.norm_name(display_name) = public.norm_name(v_name)) then
    raise exception 'name_taken' using errcode = '23505';
  end if;
  update public.students set display_name = v_name where id = st.id;
  return jsonb_build_object('ok', true, 'student_id', st.id, 'name', v_name);
end $function$;

create or replace function public.student_set_name(p_token text, p_name text)
returns jsonb
language plpgsql
security definer
set search_path to 'public', 'extensions', 'pg_temp'
as $function$
declare
  st public.students;
  v_name text := left(regexp_replace(btrim(coalesce(p_name, '')), '\s+', ' ', 'g'), 40);
begin
  st := public.auth_student(p_token);
  if char_length(v_name) < 2 then
    raise exception 'bad_name' using errcode = '22023';
  end if;
  if exists (select 1 from public.students
              where class_id = st.class_id and id <> st.id and deleted_at is null
                and public.norm_name(display_name) = public.norm_name(v_name)) then
    raise exception 'name_taken' using errcode = '23505';
  end if;
  update public.students set display_name = v_name, last_seen = now() where id = st.id;
  return jsonb_build_object('ok', true, 'name', v_name);
end $function$;

-- ---------- 1) leaderboard ------------------------------------------------
create or replace function public.class_leaderboard(p_token text)
returns jsonb
language plpgsql
stable security definer
set search_path to 'public', 'pg_temp'
as $function$
declare
  st public.students;
  v_top jsonb;
  v_me jsonb;
begin
  st := public.auth_student(p_token);
  if st.class_id is null then
    return jsonb_build_object('ok', true, 'top', '[]'::jsonb, 'me', null);
  end if;

  with agg as (
    select s.id,
           coalesce(nullif(btrim(s.display_name), ''), 'طالب') as name,
           (select count(*) from public.mastery m where m.student_id = s.id and m.stamped) as mastered,
           (select count(*) from public.attempts a where a.student_id = s.id and a.ok) as correct
      from public.students s
     where s.class_id = st.class_id
       and s.deleted_at is null
  ), ranked as (
    select id, name, mastered, correct,
           (mastered * 100 + correct * 5)::bigint as points,
           (1 + floor(mastered / 3.0))::int as level,
           row_number() over (order by mastered desc, correct desc, name asc) as rnk
      from agg
  )
  select coalesce(jsonb_agg(jsonb_build_object('rank', rnk, 'name', name, 'points', points, 'level', level) order by rnk), '[]'::jsonb)
    into v_top
    from (select * from ranked order by rnk limit 10) t;

  select jsonb_build_object('rank', rnk, 'points', points)
    into v_me
    from ranked where id = st.id;

  return jsonb_build_object('ok', true, 'top', v_top, 'me', v_me);
end $function$;

-- no policies on purpose: only the SECURITY DEFINER functions below touch it.

-- ---------- 3) internal writer -------------------------------------------
create or replace function public.class_event_log(p_student_id uuid, p_kind text, p_doc text)
returns void
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $function$
declare
  v_class uuid;
begin
  select class_id into v_class from public.students where id = p_student_id;
  if v_class is null then return; end if;
  insert into public.class_events (class_id, student_id, kind, payload)
  values (v_class, p_student_id, p_kind, jsonb_build_object('doc', coalesce(p_doc, '')))
  on conflict (student_id, kind, (coalesce(payload->>'doc', ''))) do nothing;
end $function$;

-- ---------- 5) feed ------------------------------------------------------
create or replace function public.class_events_feed(p_token text)
returns jsonb
language plpgsql
stable security definer
set search_path to 'public', 'pg_temp'
as $function$
declare
  st public.students;
  v_events jsonb;
begin
  st := public.auth_student(p_token);
  if st.class_id is null then
    return jsonb_build_object('ok', true, 'events', '[]'::jsonb);
  end if;

  select coalesce(jsonb_agg(e order by ord), '[]'::jsonb) into v_events
    from (
      select jsonb_build_object(
               'name', coalesce(nullif(btrim(s.display_name), ''), 'طالب'),
               'kind', ce.kind,
               'level', case when ce.kind = 'level' then nullif(ce.payload->>'doc', '')::int else null end,
               'at', ce.created_at
             ) as e,
             row_number() over (order by ce.created_at desc) as ord
        from public.class_events ce
        join public.students s on s.id = ce.student_id
       where ce.class_id = st.class_id
       order by ce.created_at desc
       limit 3
    ) t;

  return jsonb_build_object('ok', true, 'events', v_events);
end $function$;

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

-- ------------------------------------------------------- phone normalisation
create or replace function public.norm_phone(p_phone text)
 returns text
 language sql
 immutable
as $function$
  select case
    when d = '' then ''
    when left(d, 4) = '0020' then right(d, length(d) - 4)
    when left(d, 2) = '20' and length(d) >= 11 then right(d, length(d) - 2)
    when left(d, 1) = '0' then right(d, length(d) - 1)
    else d
  end
  from (
    select regexp_replace(coalesce(p_phone, ''), '[^0-9]', '', 'g') as d
  ) s;
$function$;

-- --------------------------------------------------- 2) student moves device
create or replace function public.student_transfer_device(
  p_code text,
  p_phone text,
  p_device_id text default null
)
 returns jsonb
 language plpgsql
 security definer
 set search_path to 'public', 'extensions', 'pg_temp'
as $function$
declare
  v_code text := public.norm_student_code(p_code);
  v_dev text := btrim(coalesce(p_device_id, ''));
  v_tries int;
  st public.students;
  c public.classes;
  v_token text;
begin
  if char_length(v_code) < 6 then
    return jsonb_build_object('ok', false, 'error', 'invalid_code');
  end if;
  if char_length(v_dev) < 8 then
    return jsonb_build_object('ok', false, 'error', 'device_required');
  end if;

  select * into st from public.students
   where code_hash = public.token_hash(v_code) and deleted_at is null
   limit 1;
  if st.id is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_code');
  end if;

  if public.norm_phone(st.phone) = '' then
    return jsonb_build_object('ok', false, 'error', 'no_phone');
  end if;

  select count(*) into v_tries
    from public.device_transfer_attempts a
   where a.student_id = st.id and a.created_at > now() - interval '1 day';
  if v_tries >= 3 then
    return jsonb_build_object('ok', false, 'error', 'too_many_attempts');
  end if;

  if public.norm_phone(p_phone) = '' or public.norm_phone(p_phone) <> public.norm_phone(st.phone) then
    insert into public.device_transfer_attempts (student_id, ok) values (st.id, false);
    return jsonb_build_object('ok', false, 'error', 'phone_mismatch');
  end if;

  insert into public.device_transfer_attempts (student_id, ok) values (st.id, true);
  delete from public.device_conflicts where student_id = st.id;

  v_token := encode(gen_random_bytes(24), 'hex');
  update public.students
     set device_hash = public.token_hash(v_dev),
         device_bound_at = now(),
         last_seen = now(),
         token_hash = public.token_hash(v_token)
   where id = st.id
   returning * into st;

  select * into c from public.classes where id = st.class_id;
  return jsonb_build_object('ok', true, 'token', v_token, 'student', public.student_public(st, c));
end $function$;

-- ------------------------------------------------------- 3) teacher releases
create or replace function public.teacher_release_device(p_student_id uuid)
 returns jsonb
 language plpgsql
 security definer
 set search_path to 'public', 'pg_temp'
as $function$
declare
  v_uid uuid := public.teacher_guard();
  v_ok boolean := false;
begin
  select true into v_ok
    from public.students s
    join public.classes c on c.id = s.class_id
   where s.id = p_student_id
     and s.deleted_at is null
     and (c.teacher_id = v_uid or public.is_admin());
  if not coalesce(v_ok, false) then
    raise exception 'not_your_student' using errcode = '42501';
  end if;

  update public.students
     set device_hash = null, device_bound_at = null
   where id = p_student_id;
  delete from public.device_conflicts where student_id = p_student_id;

  return jsonb_build_object('ok', true, 'student_id', p_student_id);
end $function$;

-- ------------------------------------------------ 4) teacher saves the phone
create or replace function public.teacher_set_guardian_phone(p_student_id uuid, p_phone text)
 returns jsonb
 language plpgsql
 security definer
 set search_path to 'public', 'pg_temp'
as $function$
declare
  v_uid uuid := public.teacher_guard();
  v_ok boolean := false;
  v_phone text := public.norm_phone(p_phone);
begin
  select true into v_ok
    from public.students s
    join public.classes c on c.id = s.class_id
   where s.id = p_student_id
     and s.deleted_at is null
     and (c.teacher_id = v_uid or public.is_admin());
  if not coalesce(v_ok, false) then
    raise exception 'not_your_student' using errcode = '42501';
  end if;

  if v_phone <> '' and char_length(v_phone) < 10 then
    raise exception 'bad_phone' using errcode = '22023';
  end if;

  update public.students set phone = nullif(v_phone, '') where id = p_student_id;
  return jsonb_build_object('ok', true, 'phone', v_phone);
end $function$;

-- ------------------------------------------------ 1) student saves own number
create or replace function public.student_set_phone(
  p_token text,
  p_phone text,
  p_device_id text default null
)
 returns jsonb
 language plpgsql
 security definer
 set search_path to 'public', 'extensions', 'pg_temp'
as $function$
declare
  v_tok text := btrim(coalesce(p_token, ''));
  v_dev text := btrim(coalesce(p_device_id, ''));
  v_phone text := public.norm_phone(p_phone);
  st public.students;
begin
  if char_length(v_tok) < 16 then
    return jsonb_build_object('ok', false, 'error', 'not_signed_in');
  end if;

  select * into st from public.students
   where token_hash = public.token_hash(v_tok) and deleted_at is null
   limit 1;
  if st.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_signed_in');
  end if;

  if v_dev <> '' and st.device_hash is not null and st.device_hash <> public.token_hash(v_dev) then
    return jsonb_build_object('ok', false, 'error', 'device_taken');
  end if;

  if public.norm_phone(st.phone) <> '' then
    return jsonb_build_object('ok', true, 'already', true, 'phone', public.norm_phone(st.phone));
  end if;

  if char_length(v_phone) < 10 then
    return jsonb_build_object('ok', false, 'error', 'bad_phone');
  end if;

  update public.students set phone = v_phone where id = st.id;
  return jsonb_build_object('ok', true, 'already', false, 'phone', v_phone);
end $function$;

create or replace function public.teacher_request_plan(p_plan_id uuid, p_phone text default null)
returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  uid uuid := auth.uid();
  p public.plans;
  pend public.teacher_subscriptions;
  oldp public.plans;
  v_phone text := public.norm_phone(p_phone);
  s public.teacher_subscriptions;
begin
  if uid is null then
    raise exception 'not_signed_in' using errcode = '28000';
  end if;

  select * into p from public.plans where id = p_plan_id and active;
  if p.id is null then
    raise exception 'plan_not_found' using errcode = 'P0002';
  end if;

  if char_length(v_phone) < 10 then
    raise exception 'phone_required' using errcode = '22023';
  end if;

  select * into pend from public.teacher_subscriptions
   where teacher_id = uid and status = 'pending'
   order by created_at desc limit 1;

  if pend.id is null then
    insert into public.teacher_subscriptions (teacher_id, plan_id, status, amount_egp, created_by, contact_phone)
    values (uid, p.id, 'pending', p.price_egp, uid, v_phone)
    returning * into s;
    return jsonb_build_object('ok', true, 'upgraded', false, 'subscription_id', s.id,
                              'plan_name', p.name, 'amount_egp', s.amount_egp);
  end if;

  select * into oldp from public.plans where id = pend.plan_id;

  -- higher plan only: compare (price_egp, sort, created_at)
  if (p.price_egp, p.sort, p.created_at) > (coalesce(oldp.price_egp, 0), coalesce(oldp.sort, 0), coalesce(oldp.created_at, now())) then
    update public.teacher_subscriptions
       set plan_id = p.id, amount_egp = p.price_egp, contact_phone = v_phone
     where id = pend.id
     returning * into s;
    return jsonb_build_object('ok', true, 'upgraded', true, 'subscription_id', s.id,
                              'plan_name', p.name, 'amount_egp', s.amount_egp,
                              'previous_plan', coalesce(oldp.name, ''));
  end if;

  return jsonb_build_object('ok', false, 'error', 'pending_exists',
                            'pending_plan', coalesce(oldp.name, ''), 'subscription_id', pend.id);
end $$;

-- ------------------------------------------------------- 4) admin: delete request
create or replace function public.admin_subscription_delete(p_sub_id uuid)
returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  perform public.admin_guard();
  delete from public.teacher_subscriptions where id = p_sub_id;
  if not found then
    raise exception 'subscription_not_found' using errcode = 'P0002';
  end if;
  return jsonb_build_object('ok', true, 'deleted', p_sub_id);
end $$;

-- ------------------------------------------------------- 5) admin: delete plan
create or replace function public.admin_plan_delete(p_plan_id uuid)
returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_teachers int;
  v_name text;
begin
  perform public.admin_guard();
  select name into v_name from public.plans where id = p_plan_id;
  if v_name is null then
    raise exception 'plan_not_found' using errcode = 'P0002';
  end if;

  select count(distinct ts.teacher_id) into v_teachers
    from public.teacher_subscriptions ts
   where ts.plan_id = p_plan_id;

  if v_teachers > 0 then
    raise exception 'plan_in_use:%', v_teachers using errcode = '23503';
  end if;

  delete from public.plans where id = p_plan_id;
  return jsonb_build_object('ok', true, 'deleted', p_plan_id, 'name', v_name);
end $$;

-- ------------------------------------------------------- 6) admin plan list
create or replace function public.admin_plans_list()
returns table (
  plan_id uuid, name text, max_students integer, max_classes integer,
  price_egp integer, duration_days integer, active boolean, sort integer,
  subscribers bigint, created_at timestamptz
)
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform public.admin_guard();
  return query
    select p.id, p.name, p.max_students, p.max_classes, p.price_egp, p.duration_days,
           p.active, p.sort,
           (select count(distinct ts.teacher_id) from public.teacher_subscriptions ts where ts.plan_id = p.id),
           p.created_at
      from public.plans p
     order by p.price_egp, p.sort, p.created_at;
end $$;

create or replace function public.setting_int(p_key text, p_default integer)
returns integer
language sql stable security definer set search_path to 'public', 'pg_temp' as $$
  select coalesce((select s.value from public.app_settings s where s.key = p_key), p_default);
$$;

create or replace function public.admin_settings_get()
returns jsonb
language plpgsql stable security definer set search_path to 'public', 'pg_temp' as $$
begin
  perform public.admin_guard();
  return jsonb_build_object(
    'max_classes_per_teacher', public.setting_int('max_classes_per_teacher', 0),
    'max_students_per_class', public.setting_int('max_students_per_class', 30),
    'codes_per_class', public.setting_int('codes_per_class', 30)
  );
end $$;

create or replace function public.admin_settings_set(p_key text, p_value integer)
returns jsonb
language plpgsql security definer set search_path to 'public', 'pg_temp' as $$
begin
  perform public.admin_guard();
  if p_key not in ('max_classes_per_teacher', 'max_students_per_class', 'codes_per_class') then
    raise exception 'unknown_setting' using errcode = '22023';
  end if;
  if p_value < 0 or p_value > 10000 then
    raise exception 'bad_value' using errcode = '22023';
  end if;
  insert into public.app_settings (key, value, updated_at, updated_by)
  values (p_key, p_value, now(), auth.uid())
  on conflict (key) do update set value = excluded.value, updated_at = now(), updated_by = auth.uid();
  return jsonb_build_object('ok', true, 'key', p_key, 'value', p_value);
end $$;

-- ------------------------------------------------------- 2) move a student
create or replace function public.admin_move_student(p_student_id uuid, p_to_class_id uuid)
returns jsonb
language plpgsql security definer set search_path to 'public', 'pg_temp' as $$
#variable_conflict use_column
declare
  v_from uuid;
  v_from_teacher uuid;
  v_to_teacher uuid;
  v_to_name text;
  v_count int;
  v_cap int;
begin
  perform public.admin_guard();

  select s.class_id into v_from
    from public.students s
   where s.id = p_student_id and s.deleted_at is null;
  if v_from is null then
    raise exception 'student_not_found' using errcode = 'P0002';
  end if;
  if v_from = p_to_class_id then
    raise exception 'same_class' using errcode = '22023';
  end if;

  select c.teacher_id, c.name into v_to_teacher, v_to_name
    from public.classes c
   where c.id = p_to_class_id and c.archived = false;
  if v_to_teacher is null then
    raise exception 'class_not_found' using errcode = 'P0002';
  end if;

  select c.teacher_id into v_from_teacher from public.classes c where c.id = v_from;
  if v_from_teacher = v_to_teacher then
    raise exception 'same_teacher' using errcode = '22023';
  end if;

  v_cap := public.setting_int('max_students_per_class', 30);
  if v_cap > 0 then
    select count(*) into v_count
      from public.students s
     where s.class_id = p_to_class_id
       and s.deleted_at is null
       and (coalesce(btrim(s.display_name), '') <> '' or s.last_seen is not null);
    if v_count >= v_cap then
      raise exception 'class_full:%', v_cap using errcode = '23514';
    end if;
  end if;

  update public.students set class_id = p_to_class_id where id = p_student_id;

  insert into public.student_moves (student_id, from_class_id, to_class_id, moved_by)
  values (p_student_id, v_from, p_to_class_id, auth.uid());

  return jsonb_build_object('ok', true, 'student_id', p_student_id,
                            'from_class', v_from, 'to_class', p_to_class_id,
                            'to_class_name', v_to_name);
end $$;

create or replace function public.admin_space_report()
returns table (
  teacher_id uuid,
  teacher_name text,
  teacher_uid text,
  students bigint,
  student_bytes bigint,
  attempt_bytes bigint,
  state_bytes bigint,
  mastery_bytes bigint,
  total_bytes bigint
)
language plpgsql stable security definer set search_path to 'public', 'pg_temp' as $$
#variable_conflict use_column
begin
  perform public.admin_guard();
  return query
  with mine as (
    select s.id as sid, c.teacher_id as tid
      from public.students s
      join public.classes c on c.id = s.class_id
     where s.deleted_at is null
  ),
  sb as (
    select m.tid, count(*) as n, coalesce(sum(pg_column_size(s)), 0) as b
      from mine m join public.students s on s.id = m.sid
     group by 1
  ),
  ab as (
    select m.tid, coalesce(sum(pg_column_size(a)), 0) as b
      from mine m join public.attempts a on a.student_id = m.sid
     group by 1
  ),
  stb as (
    select m.tid, coalesce(sum(pg_column_size(x)), 0) as b
      from mine m join public.student_state x on x.student_id = m.sid
     group by 1
  ),
  mb as (
    select m.tid, coalesce(sum(pg_column_size(y)), 0) as b
      from mine m join public.mastery y on y.student_id = m.sid
     group by 1
  )
  select t.user_id,
         t.full_name,
         t.uid,
         coalesce(sb.n, 0)::bigint,
         coalesce(sb.b, 0)::bigint,
         coalesce(ab.b, 0)::bigint,
         coalesce(stb.b, 0)::bigint,
         coalesce(mb.b, 0)::bigint,
         (coalesce(sb.b, 0) + coalesce(ab.b, 0) + coalesce(stb.b, 0) + coalesce(mb.b, 0))::bigint
    from public.teachers t
    left join sb on sb.tid = t.user_id
    left join ab on ab.tid = t.user_id
    left join stb on stb.tid = t.user_id
    left join mb on mb.tid = t.user_id
   where t.deleted_at is null
   order by 9 desc;
end $$;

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
    select coalesce(jsonb_agg(jsonb_build_object('bucket', x.bucket_id, 'objects', x.n, 'bytes', x.b)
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

-- ------------------------------------------------------- 1) delete a student
create or replace function public.admin_delete_student(p_student_id uuid)
returns jsonb
language plpgsql security definer set search_path to 'public', 'pg_temp' as $$
#variable_conflict use_column
declare
  st public.students;
begin
  perform public.admin_guard();
  select * into st from public.students where id = p_student_id and deleted_at is null;
  if st.id is null then
    raise exception 'student_not_found' using errcode = 'P0002';
  end if;
  update public.students
     set deleted_at = now(),
         device_hash = null,
         device_bound_at = null
   where id = p_student_id;
  delete from public.device_conflicts where student_id = p_student_id;
  return jsonb_build_object('ok', true, 'deleted', p_student_id, 'name', st.display_name);
end $$;

-- ------------------------------------------------------- 2) delete a class
create or replace function public.admin_delete_class(p_class_id uuid, p_force boolean default false)
returns jsonb
language plpgsql security definer set search_path to 'public', 'pg_temp' as $$
#variable_conflict use_column
declare
  c public.classes;
  v_students int;
begin
  perform public.admin_guard();
  select * into c from public.classes where id = p_class_id;
  if c.id is null then
    raise exception 'class_not_found' using errcode = 'P0002';
  end if;

  select count(*) into v_students from public.students
   where class_id = p_class_id and deleted_at is null;

  if v_students > 0 and not coalesce(p_force, false) then
    raise exception 'class_not_empty:%', v_students using errcode = '23503';
  end if;

  if v_students > 0 then
    update public.students
       set deleted_at = now(), device_hash = null, device_bound_at = null
     where class_id = p_class_id and deleted_at is null;
    delete from public.device_conflicts
     where student_id in (select id from public.students where class_id = p_class_id);
  end if;

  update public.classes set archived = true where id = p_class_id;

  return jsonb_build_object('ok', true, 'class_id', p_class_id, 'name', c.name,
                            'students_deleted', v_students);
end $$;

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

-- ------------------------------------------------------------------ 1) curve
-- level L starts at 50*(L-1)^2 xp.  L2=50, L3=200, L4=450, L5=800, L10=4050 ...
create or replace function public.solo_level_for_xp(p_xp bigint)
returns integer language sql immutable as $$
  select greatest(1, (floor(sqrt(greatest(coalesce(p_xp, 0), 0)::numeric / 50))::int + 1));
$$;

create or replace function public.solo_xp_for_level(p_level integer)
returns bigint language sql immutable as $$
  select (50::bigint * greatest(coalesce(p_level, 1) - 1, 0)::bigint * greatest(coalesce(p_level, 1) - 1, 0)::bigint);
$$;

-- rank bands: 1-4 E, 5-9 D, 10-14 C, 15-19 B, 20-24 A, 25+ S
create or replace function public.solo_rank_for_level(p_level integer)
returns text language sql immutable as $$
  select case
    when coalesce(p_level, 1) >= 25 then 'S'
    when p_level >= 20 then 'A'
    when p_level >= 15 then 'B'
    when p_level >= 10 then 'C'
    when p_level >= 5  then 'D'
    else 'E' end;
$$;

-- -------------------------------------------------- 4) internal helpers
-- create the profile row on first touch; returns it
create or replace function public.solo_ensure_profile(p_student uuid)
returns public.player_profiles
language plpgsql security definer set search_path to 'public', 'pg_temp' as $$
declare
  p public.player_profiles;
begin
  select * into p from public.player_profiles where student_id = p_student;
  if p.student_id is null then
    insert into public.player_profiles (student_id) values (p_student) returning * into p;
  end if;
  return p;
end $$;

-- recompute level + rank from the ledger total (single source of truth)
create or replace function public.solo_recalc(p_student uuid)
returns public.player_profiles
language plpgsql security definer set search_path to 'public', 'pg_temp' as $$
declare
  v_xp bigint;
  v_gold bigint;
  v_lvl integer;
  p public.player_profiles;
begin
  perform public.solo_ensure_profile(p_student);
  select coalesce(sum(xp), 0), coalesce(sum(gold), 0)
    into v_xp, v_gold
    from public.xp_events
   where student_id = p_student and deleted_at is null;
  v_xp := greatest(v_xp, 0);
  v_lvl := public.solo_level_for_xp(v_xp);
  update public.player_profiles
     set xp = v_xp,
         gold = greatest(v_gold, 0),
         level = v_lvl,
         rank = public.solo_rank_for_level(v_lvl),
         updated_at = now()
   where student_id = p_student
   returning * into p;
  return p;
end $$;

-- today's mission for a student, created on demand (deterministic per day)
create or replace function public.solo_daily_row(p_student uuid, p_day date)
returns public.daily_assignments
language plpgsql security definer set search_path to 'public', 'pg_temp' as $$
declare
  d public.daily_assignments;
  v_mission uuid;
  v_n integer;
  v_off integer;
begin
  select * into d from public.daily_assignments
   where student_id = p_student and day = p_day;
  if d.student_id is not null then
    return d;
  end if;

  select count(*) into v_n from public.missions
   where kind = 'daily' and enabled and deleted_at is null;
  if v_n = 0 then
    return null;
  end if;
  v_off := (p_day - date '2026-01-01') % v_n;
  select m.id into v_mission
    from public.missions m
   where m.kind = 'daily' and m.enabled and m.deleted_at is null
   order by m.sort, m.slug
   offset v_off limit 1;
  if v_mission is null then
    return null;
  end if;

  insert into public.daily_assignments (student_id, day, mission_id)
  values (p_student, p_day, v_mission)
  on conflict (student_id, day) do nothing;

  select * into d from public.daily_assignments
   where student_id = p_student and day = p_day;
  return d;
end $$;

-- ------------------------------------------------- 5) student-facing RPCs
create or replace function public.solo_status(p_token text)
returns jsonb
language plpgsql security definer set search_path to 'public', 'pg_temp' as $$
declare
  st public.students;
  p public.player_profiles;
  d public.daily_assignments;
  v_m public.missions;
  v_next bigint;
  v_gates jsonb;
  v_dungeons jsonb;
  v_comp jsonb;
  v_today date := (now() at time zone 'Africa/Cairo')::date;
begin
  st := public.auth_student(p_token);
  p := public.solo_recalc(st.id);
  d := public.solo_daily_row(st.id, v_today);
  if d.mission_id is not null then
    select * into v_m from public.missions where id = d.mission_id;
  end if;
  v_next := public.solo_xp_for_level(p.level + 1);

  select coalesce(jsonb_agg(jsonb_build_object(
           'id', m.id, 'slug', m.slug, 'title', m.title, 'sub', m.sub,
           'target_correct', m.target_correct, 'time_limit_sec', m.time_limit_sec,
           'xp_reward', m.xp_reward, 'gold_reward', m.gold_reward,
           'level_min', m.level_min, 'doc_ids', m.doc_ids) order by m.sort, m.slug), '[]'::jsonb)
    into v_gates
    from public.missions m
   where m.kind = 'gate' and m.enabled and m.deleted_at is null
     and m.level_min <= p.level;

  select coalesce(jsonb_agg(jsonb_build_object(
           'id', m.id, 'slug', m.slug, 'title', m.title, 'sub', m.sub,
           'target_correct', m.target_correct, 'time_limit_sec', m.time_limit_sec,
           'xp_reward', m.xp_reward, 'gold_reward', m.gold_reward,
           'left_today', greatest(m.daily_cap - (
              select count(*) from public.mission_runs r
               where r.student_id = st.id and r.mission_id = m.id
                 and r.deleted_at is null
                 and r.started_at >= (v_today::timestamp at time zone 'Africa/Cairo')), 0)) order by m.sort, m.slug), '[]'::jsonb)
    into v_dungeons
    from public.missions m
   where m.kind = 'dungeon' and m.enabled and m.deleted_at is null
     and m.level_min <= p.level;

  select coalesce(jsonb_agg(jsonb_build_object('day', a.day, 'mission_id', a.mission_id, 'title', mm.title)), '[]'::jsonb)
    into v_comp
    from public.daily_assignments a
    join public.missions mm on mm.id = a.mission_id
   where a.student_id = st.id
     and a.day < v_today and a.day >= v_today - 3
     and a.status in ('assigned', 'failed', 'expired')
     and a.deleted_at is null
     and not exists (select 1 from public.mission_runs r
                      where r.student_id = st.id and r.comp_day = a.day and r.deleted_at is null);

  return jsonb_build_object(
    'ok', true,
    'profile', jsonb_build_object(
      'xp', p.xp, 'level', p.level, 'rank', p.rank,
      'streak_days', p.streak_days, 'best_streak', p.best_streak,
      'gold', p.gold, 'xp_next', v_next, 'last_daily_on', p.last_daily_on),
    'today', case when d.mission_id is null then null else jsonb_build_object(
      'day', d.day, 'status', d.status, 'mission_id', d.mission_id, 'title', v_m.title,
      'sub', v_m.sub, 'target_correct', v_m.target_correct, 'time_limit_sec', v_m.time_limit_sec,
      'xp_reward', v_m.xp_reward, 'gold_reward', v_m.gold_reward, 'doc_ids', v_m.doc_ids) end,
    'gates', v_gates,
    'dungeons', v_dungeons,
    'compensation', v_comp,
    'open_runs', coalesce((
      select jsonb_agg(jsonb_build_object('id', r.id, 'mission_id', r.mission_id, 'kind', r.kind,
                                          'ends_at', r.ends_at, 'correct', r.correct, 'wrong', r.wrong))
        from public.mission_runs r
       where r.student_id = st.id and r.status = 'open' and r.deleted_at is null), '[]'::jsonb)
  );
end $$;

-- start a run. p_day only for a compensation run.
create or replace function public.solo_start(p_token text, p_mission_id uuid, p_day date default null)
returns jsonb
language plpgsql security definer set search_path to 'public', 'pg_temp' as $$
declare
  st public.students;
  p public.player_profiles;
  m public.missions;
  d public.daily_assignments;
  r public.mission_runs;
  v_today date := (now() at time zone 'Africa/Cairo')::date;
  v_used integer;
  v_ends timestamptz;
begin
  st := public.auth_student(p_token);
  p := public.solo_recalc(st.id);
  select * into m from public.missions where id = p_mission_id and deleted_at is null;
  if m.id is null or not m.enabled then
    raise exception 'mission_not_found' using errcode = 'P0002';
  end if;
  if m.level_min > p.level then
    raise exception 'level_too_low' using errcode = '42501';
  end if;

  if p_day is not null then
    select * into d from public.daily_assignments
     where student_id = st.id and day = p_day and deleted_at is null;
    if d.student_id is null then
      raise exception 'no_missed_daily' using errcode = 'P0002';
    end if;
    if d.status not in ('assigned', 'failed', 'expired') then
      raise exception 'not_compensable' using errcode = '22023';
    end if;
    if exists (select 1 from public.mission_runs x
                where x.student_id = st.id and x.comp_day = p_day and x.deleted_at is null) then
      raise exception 'already_compensated' using errcode = '23505';
    end if;
  elsif m.kind = 'daily' then
    d := public.solo_daily_row(st.id, v_today);
    if d.mission_id is distinct from m.id then
      raise exception 'not_todays_mission' using errcode = '22023';
    end if;
    if d.status = 'passed' then
      raise exception 'daily_done' using errcode = '23505';
    end if;
  else
    select count(*) into v_used from public.mission_runs x
     where x.student_id = st.id and x.mission_id = m.id and x.deleted_at is null
       and x.started_at >= (v_today::timestamp at time zone 'Africa/Cairo');
    if v_used >= greatest(m.daily_cap, 0) then
      raise exception 'daily_cap_reached' using errcode = '23505';
    end if;
  end if;

  -- a mission with nothing to answer cannot start (clear message, not an empty run)
  if not exists (
       select 1 from public.questions q
         join public.docs d on d.id = q.doc_id
        where q.deleted_at is null and q.status = 'published'
          and (coalesce(array_length(m.doc_ids, 1), 0) = 0 or d.slug = any (m.doc_ids))) then
    raise exception 'no_questions' using errcode = 'P0002';
  end if;

  v_ends := case when m.time_limit_sec is null then null
                 else now() + make_interval(secs => m.time_limit_sec) end;

  insert into public.mission_runs (mission_id, student_id, kind, ends_at, comp_day)
  values (m.id, st.id, case when p_day is null then m.kind else 'compensation' end, v_ends, p_day)
  returning * into r;

  if p_day is null and m.kind = 'daily' then
    update public.daily_assignments set run_id = r.id, updated_at = now()
     where student_id = st.id and day = v_today;
  end if;

  return jsonb_build_object('ok', true, 'run_id', r.id, 'ends_at', r.ends_at,
    'target_correct', m.target_correct, 'time_limit_sec', m.time_limit_sec,
    'doc_ids', m.doc_ids, 'title', m.title);
end $$;

-- one answer inside a run. the server checks the answer itself.
create or replace function public.solo_answer(p_token text, p_run_id uuid, p_question_id uuid, p_choice integer, p_ms integer default null)
returns jsonb
language plpgsql security definer set search_path to 'public', 'pg_temp' as $$
declare
  st public.students;
  r public.mission_runs;
  m public.missions;
  q public.questions;
  v_slug text;
  v_ok boolean;
  v_ai integer;
  v_choices jsonb;
begin
  st := public.auth_student(p_token);
  select * into r from public.mission_runs
   where id = p_run_id and student_id = st.id and deleted_at is null;
  if r.id is null then
    raise exception 'run_not_found' using errcode = 'P0002';
  end if;
  if r.status <> 'open' then
    raise exception 'run_closed' using errcode = '22023';
  end if;
  if r.ends_at is not null and now() > r.ends_at then
    update public.mission_runs set status = 'expired', finished_at = now() where id = r.id;
    return jsonb_build_object('ok', false, 'status', 'expired', 'correct', r.correct, 'wrong', r.wrong);
  end if;

  select * into m from public.missions where id = r.mission_id;
  select qq.* into q from public.questions qq
   where qq.id = p_question_id and qq.deleted_at is null and qq.status = 'published';
  if q.id is null then
    raise exception 'question_not_found' using errcode = 'P0002';
  end if;
  select d.slug into v_slug from public.docs d where d.id = q.doc_id;
  if coalesce(array_length(m.doc_ids, 1), 0) > 0 and not (v_slug = any (m.doc_ids)) then
    raise exception 'question_not_in_mission' using errcode = '22023';
  end if;

  v_choices := coalesce(q.choices, '[]'::jsonb);
  v_ai := q.answer_index;
  v_ok := (v_ai is not null and p_choice = v_ai);

  insert into public.attempts (student_id, doc_id, question_id, ok, ms, client_id)
  values (st.id, coalesce(v_slug, ''), q.id::text, v_ok, p_ms,
          'solo:' || r.id::text || ':' || q.id::text)
  on conflict (student_id, client_id) do nothing;

  if found then
    insert into public.mastery (student_id, doc_id, attempts, correct, updated_at)
    values (st.id, coalesce(v_slug, ''), 1, case when v_ok then 1 else 0 end, now())
    on conflict (student_id, doc_id) do update
      set attempts = public.mastery.attempts + 1,
          correct = public.mastery.correct + case when v_ok then 1 else 0 end,
          updated_at = now();
    update public.mission_runs
       set correct = correct + case when v_ok then 1 else 0 end,
           wrong = wrong + case when v_ok then 0 else 1 end
     where id = r.id
     returning * into r;
  end if;

  return jsonb_build_object('ok', true, 'correct_answer', v_ok, 'answer_index', v_ai,
    'correct', r.correct, 'wrong', r.wrong, 'target_correct', m.target_correct);
end $$;

-- close a run: award xp/gold once, update level, streak, daily row
create or replace function public.solo_finish(p_token text, p_run_id uuid)
returns jsonb
language plpgsql security definer set search_path to 'public', 'pg_temp' as $$
declare
  st public.students;
  r public.mission_runs;
  m public.missions;
  p public.player_profiles;
  v_today date := (now() at time zone 'Africa/Cairo')::date;
  v_pass boolean;
  v_xp integer := 0;
  v_gold integer := 0;
  v_factor numeric := 1;
  v_pen integer := 0;
  v_next bigint;
begin
  st := public.auth_student(p_token);
  select * into r from public.mission_runs
   where id = p_run_id and student_id = st.id and deleted_at is null;
  if r.id is null then
    raise exception 'run_not_found' using errcode = 'P0002';
  end if;
  if r.status <> 'open' then
    raise exception 'run_closed' using errcode = '22023';
  end if;
  select * into m from public.missions where id = r.mission_id;

  v_pass := (r.correct >= m.target_correct)
            and (r.ends_at is null or now() <= r.ends_at);

  if v_pass then
    v_factor := case when r.kind = 'compensation'
                     then coalesce((m.settings->>'comp_factor')::numeric, 0.5)
                     else 1 end;
    v_xp := greatest(round(m.xp_reward * v_factor)::int, 0);
    -- phase 1: XP only. gold_reward is kept for later and never paid out.
    v_gold := 0;
  else
    -- failing never blocks study; the penalty is opt-in per mission, default 0
    v_pen := greatest(coalesce((m.settings->>'xp_penalty_on_fail')::int, 0), 0);
    v_xp := -v_pen;
    v_gold := 0;
  end if;

  update public.mission_runs
     set status = case when v_pass then 'passed' else 'failed' end,
         finished_at = now(),
         xp_awarded = v_xp,
         gold_awarded = v_gold
   where id = r.id
   returning * into r;

  if v_xp <> 0 or v_gold <> 0 then
    insert into public.xp_events (student_id, kind, xp, gold, ref_id, note)
    values (st.id, case when r.kind = 'compensation' then 'compensation'
                        when m.kind = 'gate' then 'gate'
                        when m.kind = 'dungeon' then 'dungeon'
                        else 'daily' end,
            v_xp, v_gold, r.id, m.slug)
    on conflict (student_id, kind, ref_id) where ref_id is not null and deleted_at is null
    do nothing;
  end if;

  if r.kind = 'daily' or r.kind = 'compensation' then
    update public.daily_assignments
       set status = case when v_pass and r.kind = 'daily' then 'passed'
                         when v_pass then 'compensated'
                         else 'failed' end,
           xp_awarded = v_xp,
           updated_at = now()
     where student_id = st.id and day = coalesce(r.comp_day, v_today);
  end if;

  p := public.solo_recalc(st.id);

  if v_pass and r.kind = 'daily' then
    update public.player_profiles
       set streak_days = case
             when last_daily_on = v_today then streak_days
             when last_daily_on = v_today - 1 then streak_days + 1
             else 1 end,
           best_streak = greatest(best_streak,
             case when last_daily_on = v_today then streak_days
                  when last_daily_on = v_today - 1 then streak_days + 1
                  else 1 end),
           last_daily_on = v_today,
           updated_at = now()
     where student_id = st.id
     returning * into p;
  end if;

  v_next := public.solo_xp_for_level(p.level + 1);
  return jsonb_build_object('ok', true, 'status', r.status, 'passed', v_pass,
    'correct', r.correct, 'wrong', r.wrong, 'target_correct', m.target_correct,
    'xp', v_xp, 'gold', v_gold,
    'profile', jsonb_build_object('xp', p.xp, 'level', p.level, 'rank', p.rank,
      'streak_days', p.streak_days, 'best_streak', p.best_streak, 'gold', p.gold, 'xp_next', v_next));
end $$;

-- questions for an open run: prompt + choices only, never answer_index
create or replace function public.solo_questions(p_token text, p_run_id uuid, p_limit integer default 20)
returns table (question_id uuid, doc_id text, prompt text, choices jsonb, ord integer)
language plpgsql security definer set search_path to 'public', 'pg_temp' as $$
#variable_conflict use_column
declare
  st public.students;
  r public.mission_runs;
  m public.missions;
begin
  st := public.auth_student(p_token);
  select * into r from public.mission_runs
   where id = p_run_id and student_id = st.id and deleted_at is null;
  if r.id is null then
    raise exception 'run_not_found' using errcode = 'P0002';
  end if;
  select * into m from public.missions where id = r.mission_id;
  return query
    select q.id, d.slug, q.prompt, coalesce(q.choices, '[]'::jsonb), q.order_index
      from public.questions q
      join public.docs d on d.id = q.doc_id
     where q.deleted_at is null and q.status = 'published'
       and (coalesce(array_length(m.doc_ids, 1), 0) = 0 or d.slug = any (m.doc_ids))
     order by q.order_index, q.id
     limit greatest(1, least(coalesce(p_limit, 20), 50));
end $$;

-- ------------------------------------------------ 6) admin: missions CRUD
create or replace function public.admin_missions_list()
returns table (id uuid, slug text, title text, sub text, kind text, doc_ids text[],
               target_correct integer, time_limit_sec integer, xp_reward integer,
               gold_reward integer, level_min integer, daily_cap integer,
               enabled boolean, sort integer, settings jsonb, runs bigint)
language plpgsql stable security definer set search_path to 'public', 'pg_temp' as $$
#variable_conflict use_column
begin
  perform public.admin_guard();
  return query
    select m.id, m.slug, m.title, m.sub, m.kind, m.doc_ids, m.target_correct,
           m.time_limit_sec, m.xp_reward, m.gold_reward, m.level_min, m.daily_cap,
           m.enabled, m.sort, m.settings,
           (select count(*) from public.mission_runs r
             where r.mission_id = m.id and r.deleted_at is null)::bigint
      from public.missions m
     where m.deleted_at is null
     order by m.kind, m.sort, m.slug;
end $$;

create or replace function public.admin_mission_save(
  p_id uuid, p_slug text, p_title text, p_sub text, p_kind text,
  p_doc_ids text[], p_target_correct integer, p_time_limit_sec integer,
  p_xp_reward integer, p_gold_reward integer, p_level_min integer,
  p_daily_cap integer, p_enabled boolean, p_sort integer, p_settings jsonb)
returns jsonb
language plpgsql security definer set search_path to 'public', 'pg_temp' as $$
declare
  v_id uuid := p_id;
  v_avail integer := 0;
begin
  perform public.admin_guard();
  if coalesce(btrim(p_slug), '') = '' or coalesce(btrim(p_title), '') = '' then
    raise exception 'slug_and_title_required' using errcode = '22023';
  end if;
  if p_kind not in ('daily', 'compensation', 'dungeon', 'gate') then
    raise exception 'bad_kind' using errcode = '22023';
  end if;
  -- a mission can never be passed if it asks for more correct answers than the
  -- documents it covers actually have. refuse the save instead of shipping a trap.
  if coalesce(array_length(p_doc_ids, 1), 0) > 0 then
    select count(*) into v_avail
      from public.questions q
      join public.docs d on d.id = q.doc_id
     where q.deleted_at is null and q.status = 'published'
       and d.slug = any (p_doc_ids);
    if greatest(coalesce(p_target_correct, 5), 1) > v_avail then
      raise exception 'target_exceeds_questions: the chosen documents have % published questions', v_avail
        using errcode = '22023';
    end if;
  end if;
  if v_id is null then
    insert into public.missions (slug, title, sub, kind, doc_ids, target_correct,
                                 time_limit_sec, xp_reward, gold_reward, level_min,
                                 daily_cap, enabled, sort, settings)
    values (btrim(p_slug), btrim(p_title), p_sub, p_kind, coalesce(p_doc_ids, '{}'),
            greatest(coalesce(p_target_correct, 5), 1), p_time_limit_sec,
            greatest(coalesce(p_xp_reward, 0), 0), 0,  -- gold stays 0 in phase 1
            greatest(coalesce(p_level_min, 1), 1), greatest(coalesce(p_daily_cap, 1), 0),
            coalesce(p_enabled, true), coalesce(p_sort, 0), coalesce(p_settings, '{}'::jsonb))
    returning id into v_id;
  else
    update public.missions
       set slug = btrim(p_slug), title = btrim(p_title), sub = p_sub, kind = p_kind,
           doc_ids = coalesce(p_doc_ids, '{}'),
           target_correct = greatest(coalesce(p_target_correct, 5), 1),
           time_limit_sec = p_time_limit_sec,
           xp_reward = greatest(coalesce(p_xp_reward, 0), 0),
           gold_reward = 0,  -- gold stays 0 in phase 1
           level_min = greatest(coalesce(p_level_min, 1), 1),
           daily_cap = greatest(coalesce(p_daily_cap, 1), 0),
           enabled = coalesce(p_enabled, true),
           sort = coalesce(p_sort, 0),
           settings = coalesce(p_settings, '{}'::jsonb),
           updated_at = now()
     where id = v_id and deleted_at is null;
    if not found then
      raise exception 'mission_not_found' using errcode = 'P0002';
    end if;
  end if;
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;

create or replace function public.admin_mission_delete(p_id uuid)
returns jsonb
language plpgsql security definer set search_path to 'public', 'pg_temp' as $$
declare
  v_n integer;
begin
  perform public.admin_guard();
  update public.missions set deleted_at = now(), updated_at = now(), enabled = false
   where id = p_id and deleted_at is null;
  get diagnostics v_n = row_count;
  if v_n = 0 then
    raise exception 'mission_not_found' using errcode = 'P0002';
  end if;
  return jsonb_build_object('ok', true, 'deleted', v_n);
end $$;

-- delete one student's run (and the xp it produced)
create or replace function public.admin_run_delete(p_id uuid)
returns jsonb
language plpgsql security definer set search_path to 'public', 'pg_temp' as $$
declare
  r public.mission_runs;
  v_n integer;
begin
  perform public.admin_guard();
  select * into r from public.mission_runs where id = p_id and deleted_at is null;
  if r.id is null then
    raise exception 'run_not_found' using errcode = 'P0002';
  end if;
  update public.xp_events set deleted_at = now() where ref_id = r.id and deleted_at is null;
  update public.mission_runs set deleted_at = now(), status = 'canceled' where id = r.id;
  update public.daily_assignments set status = 'assigned', run_id = null, updated_at = now()
   where student_id = r.student_id and day = coalesce(r.comp_day, r.started_at::date)
     and status in ('passed', 'failed', 'compensated');
  perform public.solo_recalc(r.student_id);
  return jsonb_build_object('ok', true, 'student_id', r.student_id);
end $$;

-- manual xp/gold adjustment (positive or negative)
create or replace function public.admin_solo_adjust(p_student_id uuid, p_xp integer, p_gold integer, p_note text)
returns jsonb
language plpgsql security definer set search_path to 'public', 'pg_temp' as $$
declare
  p public.player_profiles;
begin
  perform public.admin_guard();
  if not exists (select 1 from public.students where id = p_student_id and deleted_at is null) then
    raise exception 'student_not_found' using errcode = 'P0002';
  end if;
  insert into public.xp_events (student_id, kind, xp, gold, note)
  values (p_student_id, 'adjust', coalesce(p_xp, 0), coalesce(p_gold, 0), p_note);
  p := public.solo_recalc(p_student_id);
  return jsonb_build_object('ok', true, 'xp', p.xp, 'level', p.level, 'rank', p.rank, 'gold', p.gold);
end $$;

-- wipe a student's solo profile (ledger + runs + dailies), keep study data
create or replace function public.admin_solo_profile_delete(p_student_id uuid)
returns jsonb
language plpgsql security definer set search_path to 'public', 'pg_temp' as $$
declare
  v_runs integer;
  v_xp integer;
begin
  perform public.admin_guard();
  update public.xp_events set deleted_at = now() where student_id = p_student_id and deleted_at is null;
  get diagnostics v_xp = row_count;
  update public.mission_runs set deleted_at = now(), status = 'canceled'
   where student_id = p_student_id and deleted_at is null;
  get diagnostics v_runs = row_count;
  update public.daily_assignments set deleted_at = now() where student_id = p_student_id and deleted_at is null;
  update public.player_profiles set deleted_at = now(), xp = 0, level = 1, rank = 'E',
         streak_days = 0, best_streak = 0, last_daily_on = null, gold = 0, updated_at = now()
   where student_id = p_student_id;
  return jsonb_build_object('ok', true, 'runs_deleted', v_runs, 'xp_rows_deleted', v_xp);
end $$;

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

reset check_function_bodies;

-- ======================== 9) السياسات والصلاحيات والفحوصات والبيانات ========================

drop policy if exists attempts_teacher_read on public.attempts;
create policy attempts_teacher_read on public.attempts for select to authenticated using ((EXISTS ( SELECT 1
   FROM (students s
     JOIN classes c ON ((c.id = s.class_id)))
  WHERE ((s.id = attempts.student_id) AND (c.teacher_id = auth.uid())))));

drop policy if exists classes_teacher_all on public.classes;
create policy classes_teacher_all on public.classes for all to authenticated using ((teacher_id = auth.uid())) with check ((teacher_id = auth.uid()));

drop policy if exists mastery_teacher_read on public.mastery;
create policy mastery_teacher_read on public.mastery for select to authenticated using ((EXISTS ( SELECT 1
   FROM (students s
     JOIN classes c ON ((c.id = s.class_id)))
  WHERE ((s.id = mastery.student_id) AND (c.teacher_id = auth.uid())))));

drop policy if exists state_teacher_read on public.student_state;
create policy state_teacher_read on public.student_state for select to authenticated using ((EXISTS ( SELECT 1
   FROM (students s
     JOIN classes c ON ((c.id = s.class_id)))
  WHERE ((s.id = student_state.student_id) AND (c.teacher_id = auth.uid())))));

drop policy if exists students_teacher_read on public.students;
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

do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'teachers_uid_shape') then
    alter table public.teachers
      add constraint teachers_uid_shape
      check (uid is null or uid ~ '^TCH-[2-9A-HJ-NP-Z]{5}$');
  end if;
end $$;

do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'questions_level_shape') then
    alter table public.questions
      add constraint questions_level_shape
      check (level is null or char_length(level) between 1 and 20);
  end if;
end $$;

-- ---------------------------- الصلاحيات ----------------------------
revoke all on function public.admin_teachers_list() from public, anon;

grant execute on function public.admin_teachers_list() to authenticated;

revoke all on function public.admin_teacher_reserve_uid(uuid) from public, anon;

grant execute on function public.admin_teacher_reserve_uid(uuid) to authenticated;

revoke all on function public.teacher_login_lookup(text) from public, anon, authenticated;

grant execute on function public.teacher_login_lookup(text) to service_role;

revoke all on function public.teacher_me() from public, anon;

grant execute on function public.teacher_me() to authenticated;

revoke all on function public.admin_question_save(uuid,uuid,integer,text,jsonb,integer,text,text,text) from public, anon;

grant execute on function public.admin_question_save(uuid,uuid,integer,text,jsonb,integer,text,text,text) to authenticated;

revoke all on function public.admin_question_set_level(uuid,text) from public, anon;

grant execute on function public.admin_question_set_level(uuid,text) to authenticated;

revoke all on function public.admin_question_levels(jsonb) from public, anon;

grant execute on function public.admin_question_levels(jsonb) to authenticated;

drop policy if exists docs_public_read on public.docs;
create policy docs_public_read on public.docs
  for select to anon, authenticated
  using (status = 'published' and review_state = 'approved' and deleted_at is null);

drop policy if exists questions_public_read on public.questions;
create policy questions_public_read on public.questions
  for select to anon, authenticated
  using (status = 'published' and review_state = 'approved' and deleted_at is null);

drop policy if exists monsters_public_read on public.monsters;
create policy monsters_public_read on public.monsters
  for select to anon, authenticated
  using (enabled = true and deleted_at is null);

-- =====================================================================
-- ٥) الصلاحيات للدوال الجديدة
-- =====================================================================
revoke all on function public.admin_docs_list() from public, anon;

grant execute on function public.admin_docs_list() to authenticated;

revoke all on function public.admin_questions_list(uuid) from public, anon;

grant execute on function public.admin_questions_list(uuid) to authenticated;

revoke all on function public.admin_schools_list() from public, anon;

grant execute on function public.admin_schools_list() to authenticated;

revoke all on function public.admin_monsters_list() from public, anon;

grant execute on function public.admin_monsters_list() to authenticated;

revoke all on function public.admin_soft_delete(text,uuid) from public, anon;

grant execute on function public.admin_soft_delete(text,uuid) to authenticated;

revoke all on function public.admin_students_list(integer) from public, anon;

grant execute on function public.admin_students_list(integer) to authenticated;

revoke all on function public.admin_classes_list() from public, anon;

grant execute on function public.admin_classes_list() to authenticated;

revoke all on function public.admin_stats() from public, anon;

grant execute on function public.admin_stats() to authenticated;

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

revoke all on function public.admin_monster_save(uuid,text,integer,boolean,integer,text,text,integer,text) from public, anon;

grant execute on function public.admin_monster_save(uuid,text,integer,boolean,integer,text,text,integer,text) to authenticated;

revoke all on function public.admin_monsters_list() from public, anon;

grant execute on function public.admin_monsters_list() to authenticated;

do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'students_phone_shape') then
    alter table public.students
      add constraint students_phone_shape
      check (phone is null or phone ~ '^[0-9]{8,15}$');
  end if;
end $$;

-- نفس الاسم ميتكررش في نفس الفصل (تحذير قوي، بس مش بيمنع لو فيه تكرار قديم)
do $$
begin
  begin
    create unique index if not exists students_class_name_uniq
      on public.students (class_id, lower(display_name)) where deleted_at is null;
  exception when unique_violation or others then
    raise notice 'students_class_name_uniq skipped: %', sqlerrm;
  end;
end $$;

revoke all on public.students from anon, authenticated;

-- ---------------------------- الصلاحيات ----------------------------
revoke all on function public.student_register(text, text, text) from public;

grant execute on function public.student_register(text, text, text) to anon, authenticated;

revoke all on function public.student_login(text, text) from public;

grant execute on function public.student_login(text, text) to anon, authenticated;

revoke all on function public.student_me(text) from public;

grant execute on function public.student_me(text) to anon, authenticated;

revoke all on function public.student_save_progress(text, jsonb, bigint) from public;

grant execute on function public.student_save_progress(text, jsonb, bigint) to anon, authenticated;

revoke all on function public.teacher_students() from public, anon;

grant execute on function public.teacher_students() to authenticated;

-- =====================================================================
-- مدينة العلم — ترقية ٥
--   ١) تصحيح تسجيل الطالب: الدخول بكود الفصل + الاسم فقط (الرقم للتواصل)
--   ٢) باقات المعلمين + الاشتراكات (بدون دفع إلكتروني)
--   ٣) تصحيح إملائي في عنوان وثيقة (المصادقية → المصداقية)
-- =====================================================================

-- ---------------------------- ١) تصحيح مسار الطالب ----------------------------
drop index if exists public.students_class_phone_uniq;

drop index if exists public.students_phone_idx;

do $$
begin
  begin
    create unique index if not exists students_class_name_uniq
      on public.students (class_id, lower(display_name)) where deleted_at is null;
  exception when others then
    raise notice 'students_class_name_uniq skipped: %', sqlerrm;
  end;
end $$;

revoke all on function public.student_login(text, text) from public;

grant execute on function public.student_login(text, text) to anon, authenticated;

revoke all on public.plans from anon, authenticated;

revoke all on public.teacher_subscriptions from anon, authenticated;

-- القيم المبدئية (محمد يعدّلها من اللوحة بعدين)
insert into public.plans (name, max_students, price_egp, duration_days, active, sort)
select * from (values
  ('مجاني', 10, 0, 365, true, 1),
  ('أساسي', 50, 149, 30, true, 2),
  ('متقدم', 150, 299, 30, true, 3),
  ('غير محدود', null::integer, 599, 30, true, 4)
) as v(name, max_students, price_egp, duration_days, active, sort)
where not exists (select 1 from public.plans);

-- ---------------------------- ٤) تصحيح إملائي معتمد ----------------------------
update public.docs
   set title = replace(title, 'المصادقية', 'المصداقية'), updated_at = now()
 where title like '%المصادقية%';

-- ---------------------------- الصلاحيات ----------------------------
revoke all on function public.plans_list() from public;

grant execute on function public.plans_list() to anon, authenticated;

revoke all on function public.teacher_my_plan() from public, anon;

grant execute on function public.teacher_my_plan() to authenticated;

revoke all on function public.teacher_request_plan(uuid) from public, anon;

grant execute on function public.teacher_request_plan(uuid) to authenticated;

revoke all on function public.admin_subscriptions_list() from public, anon;

grant execute on function public.admin_subscriptions_list() to authenticated;

revoke all on function public.admin_activate_subscription(uuid, integer) from public, anon;

grant execute on function public.admin_activate_subscription(uuid, integer) to authenticated;

revoke all on function public.admin_plan_save(uuid, text, integer, integer, integer, boolean, integer) from public, anon;

grant execute on function public.admin_plan_save(uuid, text, integer, integer, integer, boolean, integer) to authenticated;

revoke all on function public.student_register(text, text, text) from public;

grant execute on function public.student_register(text, text, text) to anon, authenticated;

revoke all on function public.student_login(text, text) from public;

grant execute on function public.student_login(text, text) to anon, authenticated;

revoke all on function public.student_login_by_phone(text) from public;

grant execute on function public.student_login_by_phone(text) to anon, authenticated;

revoke all on function public.student_change_phone(text, text, text) from public;

grant execute on function public.student_change_phone(text, text, text) to anon, authenticated;

revoke all on function public.student_register(text, text, text) from public;

grant execute on function public.student_register(text, text, text) to anon, authenticated;

-- الرقم مش معرّف: ممكن يكون رقم ولي أمر لأكتر من طالب
drop index if exists public.students_class_phone_uniq;

revoke all on public.login_attempts from anon, authenticated;

revoke all on public.login_locks from anon, authenticated;

revoke all on public.device_conflicts from anon, authenticated;

revoke all on function public.rate_guard(text) from public, anon, authenticated;

revoke all on function public.rate_record(text, boolean) from public, anon, authenticated;

revoke all on function public.teacher_create_student(uuid, text, text) from public, anon;

grant execute on function public.teacher_create_student(uuid, text, text) to authenticated;

revoke all on function public.admin_create_student(uuid, text, text) from public, anon;

grant execute on function public.admin_create_student(uuid, text, text) to authenticated;

revoke all on function public.teacher_reset_student_code(uuid) from public, anon;

grant execute on function public.teacher_reset_student_code(uuid) to authenticated;

revoke all on function public.teacher_reset_device(uuid) from public, anon;

grant execute on function public.teacher_reset_device(uuid) to authenticated;

revoke all on function public.student_login(text, text) from public;

grant execute on function public.student_login(text, text) to anon, authenticated;

revoke all on function public.student_login_phone(text, text) from public;

grant execute on function public.student_login_phone(text, text) to anon, authenticated;

revoke all on function public.teacher_students() from public, anon;

grant execute on function public.teacher_students() to authenticated;

revoke all on function public.rate_guard(text) from public, anon, authenticated;

revoke all on function public.rate_record(text, boolean) from public, anon, authenticated;

revoke all on function public.student_login(text, text) from public;

grant execute on function public.student_login(text, text) to anon, authenticated;

revoke all on function public.student_login_phone(text, text) from public;

grant execute on function public.student_login_phone(text, text) to anon, authenticated;

revoke all on public.curriculum_tabs from anon, authenticated;

revoke all on public.curriculum_books from anon, authenticated;

revoke all on public.curriculum_book_docs from anon, authenticated;

revoke all on function public.admin_curriculum_tab_save(text, text, text, text, integer, boolean) from public, anon;

grant execute on function public.admin_curriculum_tab_save(text, text, text, text, integer, boolean) to authenticated;

revoke all on function public.admin_curriculum_book_save(text, text, text, text, text, text, boolean, integer, boolean, text[]) from public, anon;

grant execute on function public.admin_curriculum_book_save(text, text, text, text, text, text, boolean, integer, boolean, text[]) to authenticated;

revoke all on function public.admin_curriculum_tab_delete(text) from public, anon;

grant execute on function public.admin_curriculum_tab_delete(text) to authenticated;

revoke all on function public.admin_curriculum_book_delete(text) from public, anon;

grant execute on function public.admin_curriculum_book_delete(text) to authenticated;

revoke all on function public.admin_curriculum() from public, anon;

grant execute on function public.admin_curriculum() to authenticated;

revoke all on function public.curriculum_public() from public;

grant execute on function public.curriculum_public() to anon, authenticated;

-- ---------------------------- البيانات الأولية ----------------------------
insert into public.curriculum_tabs (id,name,sub,icon,sort,active) values
('ar','عربي','قراءة ونحو وإملاء','book',1,true),
('math','رياضيات','أعداد وهندسة','math',2,true),
('din','دين','قرآن وسيرة وعبادات','din',3,true),
('hist','تاريخ','مصر والعصر الذهبي','hist',4,true),
('geo','جغرافيا ودراسات','مواقع ومناخ','geo',5,true),
('sci','علوم','أحياء وكيمياء وطبيعة','sci',6,true),
('tech','تكنولوجيا','حاسب وإنترنت','tech',7,true),
('fun','منهج ممتع','ألعاب وتجارب وحكايات','fun',8,true),
('fiqh','فقه','أحكام وطهارة وصلاة','fiqh',9,true)
on conflict (id) do update set name=excluded.name, sub=excluded.sub, icon=excluded.icon, sort=excluded.sort;

insert into public.curriculum_books (id,tab_id,name,sub,icon,note,is_ref,sort,active) values
('bk-ar-nahw','ar','كتاب النحو','الجملة والفعل','book',null,false,1,true),
('bk-ar-imla','ar','كتاب الإملاء','الهمزة في أول الكلمة','book',null,false,2,true),
('bk-math-adad','math','كتاب الأعداد','الأعداد الصحيحة: جمع وطرح','math',null,false,3,true),
('bk-math-handasa','math','كتاب النسبة والهندسة','تناسب ومحيط ومساحة','math',null,false,4,true),
('bk-din-quran','din','كتاب القرآن','سورة الفاتحة ومعانيها','din',null,false,5,true),
('bk-din-ibadat','din','كتاب العبادات','أركان الإسلام والوضوء','din',null,false,6,true),
('bk-hist-misr','hist','كتاب تاريخ مصر','من مصر القديمة لفتحها','hist',null,false,7,true),
('bk-hist-abbas','hist','كتاب الدولة العباسية','بغداد وبيت الحكمة','hist',null,false,8,true),
('bk-hist-golden','hist','العصر الذهبي لعلماء المسلمين','خمسة علماء غيّروا العلم','hist','الكتاب ده هو المرجع اللي اتبنى عليه المنهج كله: الخوارزمي وابن الهيثم وابن سينا وجابر بن أفلح وابن خلدون.',true,9,true),
('bk-geo-misr','geo','كتاب مصر والخرائط','الموقع وخطوط الطول والعرض','geo',null,false,10,true),
('bk-geo-climate','geo','كتاب المناخ','الأقاليم المناخية','geo',null,false,11,true),
('bk-sci-ahya','sci','كتاب الأحياء','الخلية وحدة البناء','sci',null,false,12,true),
('bk-sci-tabia','sci','كتاب الطبيعة','الماء والقوة','sci',null,false,13,true),
('bk-tech-hasib','tech','كتاب الحاسب','المكونات','tech',null,false,14,true),
('bk-tech-net','tech','كتاب الإنترنت والأمان','شبكات وكلمات مرور','tech',null,false,15,true),
('bk-fun-games','fun','كتاب الألعاب','متاهة وكلمات متقاطعة وكنز','fun',null,false,16,true),
('bk-fun-tajarib','fun','كتاب التجارب','تجارب تعملها في البيت','fun',null,false,17,true),
('bk-fun-hikayat','fun','كتاب الحكايات','حكاية أندلسية ومسرح حروف','fun',null,false,18,true),
('bk-fiqh-tahara','fiqh','كتاب الطهارة والصلاة','أحكام المياه وشروط الصلاة','fiqh',null,false,19,true),
('bk-fiqh-zakah','fiqh','كتاب الصيام والزكاة','أحكام الصيام وحساب الزكاة','fiqh',null,false,20,true),
('bk-fiqh-adab','fiqh','كتاب الآداب','آداب الطعام والشراب','fiqh',null,false,21,true),
('bk-ar-u1-l1','ar','نص استماع «مصر مهد العلم» للدكتور أحمد زويل','منهج الصف الأول الإعدادي · الترم الأول','book',null,false,22,true),
('bk-ar-u1-l2','ar','نص قراءة «أسطورة مصرية: البطل أحمد منسي»','منهج الصف الأول الإعدادي · الترم الأول','book',null,false,23,true),
('bk-ar-u1-l3','ar','نص قراءة «رسالة إلى المرأة المصرية» لـ نعمات أحمد فؤاد','منهج الصف الأول الإعدادي · الترم الأول','book',null,false,24,true),
('bk-ar-u1-l4','ar','نص شعري «وجه الوطن» لـ فاروق جويدة','منهج الصف الأول الإعدادي · الترم الأول','book',null,false,25,true),
('bk-ar-u2-l1','ar','نص استماع «تاريخنا.. أساس لمستقبلنا» (المتحف المصري الكبير)','منهج الصف الأول الإعدادي · الترم الأول','book',null,false,26,true),
('bk-ar-u2-l2','ar','نص قراءة «أشياء صنعت مني كاتبًا» لـ العقاد','منهج الصف الأول الإعدادي · الترم الأول','book',null,false,27,true),
('bk-ar-u2-l3','ar','نص قراءة «بطولات مصرية: محمد صلاح – علي فرج – أحمد الجندي»','منهج الصف الأول الإعدادي · الترم الأول','book',null,false,28,true),
('bk-ar-u3-l2','ar','نص قراءة «رحمة تداوي وعلم يُضيء: ابن النفيس»','منهج الصف الأول الإعدادي · الترم الأول','book',null,false,29,true),
('bk-ar-u3-l1','ar','نص استماع «دروس من الحياة»','منهج الصف الأول الإعدادي · الترم الأول','book',null,false,30,true),
('bk-ar-u3-l3','ar','نص قراءة «إنسان في عصر التكنولوجيا»','منهج الصف الأول الإعدادي · الترم الأول','book',null,false,31,true),
('bk-ar-u3-l4','ar','نص شعري «دعاء شاعرة» لـ جليلة رضا','منهج الصف الأول الإعدادي · الترم الأول','book',null,false,32,true),
('bk-ar-u2-l4','ar','نص شعري «شباب اليوم.. صناع الغد» لـ إبراهيم ناجي','منهج الصف الأول الإعدادي · الترم الأول','book',null,false,33,true)
on conflict (id) do update set tab_id=excluded.tab_id, name=excluded.name, sub=excluded.sub, icon=excluded.icon, note=excluded.note, is_ref=excluded.is_ref, sort=excluded.sort;

insert into public.curriculum_book_docs (book_id,doc_id,position) values
('bk-ar-nahw','cur-ar-jumla',0),
('bk-ar-nahw','cur-ar-af3al',1),
('bk-ar-imla','cur-ar-hamza',0),
('bk-math-adad','cur-math-int',0),
('bk-math-handasa','cur-math-ratio',0),
('bk-math-handasa','cur-math-area',1),
('bk-din-quran','cur-din-fatiha',0),
('bk-din-ibadat','cur-din-arkan',0),
('bk-din-ibadat','cur-din-wudu',1),
('bk-hist-misr','cur-hist-misr',0),
('bk-hist-misr','cur-hist-fath',1),
('bk-hist-abbas','cur-hist-abbas',0),
('bk-hist-golden','cur-khwarizmi',0),
('bk-hist-golden','cur-haytham',1),
('bk-hist-golden','cur-sina',2),
('bk-hist-golden','cur-jabri',3),
('bk-hist-golden','cur-khaldun',4),
('bk-geo-misr','cur-geo-misr',0),
('bk-geo-misr','cur-geo-khotot',1),
('bk-geo-climate','cur-geo-climate',0),
('bk-sci-ahya','cur-sci-cell',0),
('bk-sci-tabia','cur-sci-water',0),
('bk-sci-tabia','cur-sci-force',1),
('bk-tech-hasib','cur-tech-pc',0),
('bk-tech-net','cur-tech-pass',0),
('bk-tech-net','cur-tech-net',1),
('bk-fun-games','fun-maze',0),
('bk-fun-games','fun-cross',1),
('bk-fun-games','fun-treasure',2),
('bk-fun-tajarib','fun-volcano',0),
('bk-fun-hikayat','fun-andalus',0),
('bk-fun-hikayat','fun-theater',1),
('bk-fiqh-tahara','fiqh-tahara',0),
('bk-fiqh-tahara','fiqh-salah',1),
('bk-fiqh-zakah','fiqh-siyam',0),
('bk-fiqh-zakah','fiqh-zakah',1),
('bk-fiqh-adab','fiqh-adab',0),
('bk-ar-u1-l1','u1-l1-c2',0),
('bk-ar-u1-l2','u1-l2-c1',0),
('bk-ar-u1-l2','u1-l2-c2',1),
('bk-ar-u1-l2','u1-l2-c3',2),
('bk-ar-u1-l2','u1-l2-c4',3),
('bk-ar-u1-l2','u1-l2-c5',4),
('bk-ar-u1-l2','u1-l2-c6',5),
('bk-ar-u1-l3','u1-l3-c1',0),
('bk-ar-u1-l3','u1-l3-c2',1),
('bk-ar-u1-l3','u1-l3-c3',2),
('bk-ar-u1-l4','u1-l4-c1',0),
('bk-ar-u1-l4','u1-l4-c2',1),
('bk-ar-u1-l4','u1-l4-c3',2),
('bk-ar-u2-l1','u2-l1-c1',0),
('bk-ar-u2-l1','u2-l1-c2',1),
('bk-ar-u2-l2','u2-l2-c1',0),
('bk-ar-u2-l2','u2-l2-c2',1),
('bk-ar-u2-l2','u2-l2-c3',2),
('bk-ar-u2-l2','u2-l2-c4',3),
('bk-ar-u2-l2','u2-l2-c5',4),
('bk-ar-u2-l2','u2-l2-c6',5),
('bk-ar-u2-l2','u2-l2-c7',6),
('bk-ar-u2-l2','u2-l2-c8',7),
('bk-ar-u2-l2','u2-l2-c9',8),
('bk-ar-u2-l2','u2-l2-c10',9),
('bk-ar-u2-l3','u2-l3-c1',0),
('bk-ar-u2-l3','u2-l3-c2',1),
('bk-ar-u2-l3','u2-l3-c3',2),
('bk-ar-u2-l3','u2-l3-c4',3),
('bk-ar-u2-l3','u2-l3-c5',4),
('bk-ar-u2-l3','u2-l3-c6',5),
('bk-ar-u3-l2','u3-l2-c1',0),
('bk-ar-u3-l2','u3-l2-c2',1),
('bk-ar-u3-l2','u3-l2-c3',2),
('bk-ar-u3-l1','u3-l1-c1',0),
('bk-ar-u3-l1','u3-l1-c2',1),
('bk-ar-u3-l1','u3-l1-c3',2),
('bk-ar-u3-l1','u3-l1-c4',3),
('bk-ar-u3-l1','u3-l1-c5',4),
('bk-ar-u3-l1','u3-l1-c6',5),
('bk-ar-u3-l3','u3-l3-c1',0),
('bk-ar-u3-l3','u3-l3-c2',1),
('bk-ar-u3-l3','u3-l3-c3',2),
('bk-ar-u3-l3','u3-l3-c4',3),
('bk-ar-u3-l3','u3-l3-c5',4),
('bk-ar-u3-l4','u3-l4-c1',0),
('bk-ar-u3-l4','u3-l4-c2',1),
('bk-ar-u3-l4','u3-l4-c3',2),
('bk-ar-u3-l4','u3-l4-c4',3),
('bk-ar-u2-l4','u2-l4-c1',0),
('bk-ar-u2-l4','u2-l4-c2',1),
('bk-ar-u2-l4','u2-l4-c3',2),
('bk-ar-u2-l4','u2-l4-c4',3),
('bk-ar-u2-l4','u2-l4-c5',4)
on conflict (book_id,doc_id) do nothing;

select (select count(*) from public.curriculum_tabs) as tabs, (select count(*) from public.curriculum_books) as books, (select count(*) from public.curriculum_book_docs) as links;

-- ٢) دوال إدارية/مساعدة كانت مفتوحة لـanon
revoke execute on function public.admin_teachers_list() from anon;

revoke execute on function public.teacher_active_plan(uuid) from anon, authenticated;

revoke execute on function public.teacher_over_limit(uuid) from anon, authenticated;

revoke execute on function public.teacher_student_count(uuid) from anon, authenticated;

revoke execute on function public.mk_student_code() from anon, authenticated;

revoke execute on function public.student_public(public.students, public.classes) from anon, authenticated;

revoke all on function public.whoami() from public, anon;

grant execute on function public.whoami() to authenticated;

-- ٤) فحص: كل دالة اسمها admin_* لازم تتحقق من الدور جوه القاعدة
do $$
declare
  f record;
  missing text[] := '{}';
begin
  for f in
    select p.oid, p.proname
      from pg_proc p join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public' and p.prokind = 'f' and p.proname like 'admin\_%'
  loop
    if f.proname <> 'admin_guard' and f.proname <> 'admin_create_student'
       and pg_get_functiondef(f.oid) not ilike '%admin_guard%' then
      missing := missing || f.proname;
    end if;
  end loop;
  if array_length(missing, 1) is not null then
    raise exception 'admin functions without guard: %', array_to_string(missing, ', ');
  end if;
end $$;

select 'ok' as hardened;

-- =====================================================================
-- مدينة العلم — ترقية ١٠: توحيد نموذج الهوية (كود فصل + كود طالب)
--   القرار: الطالب بيدخل بكوده الشخصي فقط، ومش بينضم لوحده بكود الفصل.
--   كود الفصل معرّف للفصل وملك للمعلم، مش كلمة سر للطالب.
-- =====================================================================

-- مسارات قديمة كانت بتسمح للطالب ينضم/يسجل بكود الفصل من غير كود شخصي
revoke execute on function public.student_register(text, text, text) from anon, authenticated;

revoke execute on function public.join_class(text, text, text) from anon, authenticated;

revoke execute on function public.student_login_by_phone(text) from anon, authenticated;

-- فحص اتساق: كل طالب لازم يكون ليه كود شخصي، والفصل لازم يكون ليه كود
do $$
declare
  n_students int;
  n_no_code int;
  n_classes int;
  n_no_class_code int;
begin
  select count(*), count(*) filter (where code_hash is null)
    into n_students, n_no_code
    from public.students where deleted_at is null;
  select count(*), count(*) filter (where code is null or btrim(code) = '')
    into n_classes, n_no_class_code
    from public.classes;
  raise notice 'students=% without_code=% classes=% without_class_code=%', n_students, n_no_code, n_classes, n_no_class_code;
end $$;

select 'ok' as identity_model;

revoke all on function public.merge_progress(jsonb, jsonb) from public, anon, authenticated;

revoke all on function public.student_sync_progress(text, jsonb) from public;

grant execute on function public.student_sync_progress(text, jsonb) to anon, authenticated;

revoke all on function public.student_logout(text) from public;

grant execute on function public.student_logout(text) to anon, authenticated;

select 'ok' as progress_sync;

revoke all on function public.student_reset_progress(text) from public;

grant execute on function public.student_reset_progress(text) to anon, authenticated;

revoke all on public.game_config from anon, authenticated;

revoke all on function public.game_config_public() from public;

grant execute on function public.game_config_public() to anon, authenticated;

revoke all on function public.admin_game_config_save(text, jsonb) from public;

grant execute on function public.admin_game_config_save(text, jsonb) to authenticated;

revoke all on function public.admin_game_config_delete(text) from public;

grant execute on function public.admin_game_config_delete(text) to authenticated;

revoke all on function public.teacher_generate_codes(uuid, int) from public;

grant execute on function public.teacher_generate_codes(uuid, int) to authenticated;

revoke all on function public.teacher_class_codes(uuid) from public;

grant execute on function public.teacher_class_codes(uuid) to authenticated;

revoke all on function public.teacher_set_student_name(uuid, text) from public;

grant execute on function public.teacher_set_student_name(uuid, text) to authenticated;

revoke all on function public.student_set_name(text, text) from public;

grant execute on function public.student_set_name(text, text) to anon, authenticated;

-- NULL = unlimited, so no default value is set on purpose.
comment on column public.plans.max_classes is
  'Max number of classes a teacher may create on this plan. NULL = unlimited.';

grant execute on function public.teacher_my_plan() to authenticated;

-- =====================================================================
-- migration_v18_leaderboard_events.sql
-- One file, run once in the Supabase SQL Editor.
--   1) class_leaderboard(p_token)  - top 10 in the student's own class
--   2) class_events table          - real class events only
--   3) class_event_log(...)        - internal writer
--   4) push_attempts(...)          - same as before + logs real events
--   5) class_events_feed(p_token)  - last 3 events in the student's class
--
-- Scoring (same source as student_me, server side only):
--   mastered = count(mastery rows where stamped)
--   correct  = count(attempts where ok)
--   points   = mastered*100 + correct*5
--   level    = 1 + floor(mastered/3)
-- Safe to re-run.
-- =====================================================================

begin;

grant execute on function public.class_leaderboard(text) to anon, authenticated;

grant execute on function public.class_events_feed(text) to anon, authenticated;

commit;

-- verification (read only)
select
  (select count(*) from information_schema.routines
     where routine_schema='public' and routine_name='class_leaderboard') as has_leaderboard,
  (select count(*) from information_schema.routines
     where routine_schema='public' and routine_name='class_events_feed') as has_feed,
  (select count(*) from information_schema.tables
     where table_schema='public' and table_name='class_events') as has_events_table;

-- migration_v19_book_levels.sql
-- Book = container (pdf_url + docs). Every doc has a level.
-- Admin sets the global doc level (docs.level); a teacher sets an override for his own class only.
-- Effective level = coalesce(class_doc_levels.level, docs.level).
-- Safe to run once. Everything is inside one transaction.
begin;

update public.docs set level = 1 where level is null;

-- locked on purpose: no policies, no table grants. all writes go through the rpcs below.
revoke all on public.class_doc_levels from public;

revoke all on public.class_doc_levels from anon;

revoke all on public.class_doc_levels from authenticated;

revoke all on function public.teacher_guard() from public, anon, authenticated;

revoke all on function public.admin_doc_level_set(text, integer) from public, anon;

grant execute on function public.admin_doc_level_set(text, integer) to authenticated;

revoke all on function public.class_doc_level_set(text, integer, uuid) from public, anon;

grant execute on function public.class_doc_level_set(text, integer, uuid) to authenticated;

revoke all on function public.admin_doc_save(uuid, text, text, text, integer, integer, jsonb, text, integer) from public, anon;

grant execute on function public.admin_doc_save(uuid, text, text, text, integer, integer, jsonb, text, integer) to authenticated;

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

-- migration_v19b_teacher_guard_fix.sql
-- Fixes: "column reference uid is ambiguous" inside teacher_guard().
-- public.teachers has a column named uid, so the plpgsql variable must not be called uid.
-- Safe to run once, after migration_v19_book_levels.sql.
begin;

revoke all on function public.teacher_guard() from public, anon, authenticated;

revoke all on function public.class_doc_level_set(text, integer, uuid) from public, anon;

grant execute on function public.class_doc_level_set(text, integer, uuid) to authenticated;

-- verify: no function body should mention the bare word uid as a variable any more
select proname,
       (prosrc ~ '\muid uuid') as still_uses_uid_var
  from pg_proc
 where proname in ('teacher_guard', 'class_doc_level_set', 'teacher_curriculum')
 order by proname;

commit;

-- migration_v20_device_lock.sql
-- One student code = one device, permanently.
--   1) student_login refuses a second device instead of allowing it.
--   2) student_transfer_device lets the student move the code to a new phone
--      by confirming the guardian phone number already saved on the student.
--      Limit: 3 attempts per student code per day.
--   3) teacher_release_device lets the teacher free the code by hand.
--   4) teacher_set_guardian_phone saves / corrects the guardian phone.
-- Uses the existing public.students.phone column as the guardian phone.
-- Requires migration_v19b_teacher_guard_fix.sql (teacher_guard) and is_admin().
begin;

revoke all on public.device_transfer_attempts from anon, authenticated;

grant execute on function public.student_login(text, text) to anon, authenticated;

grant execute on function public.student_transfer_device(text, text, text) to anon, authenticated;

revoke all on function public.teacher_release_device(uuid) from public, anon;

grant execute on function public.teacher_release_device(uuid) to authenticated;

revoke all on function public.teacher_set_guardian_phone(uuid, text) from public, anon;

grant execute on function public.teacher_set_guardian_phone(uuid, text) to authenticated;

-- ---------------------------------------------------------------- 5) verify
select 'fn student_login' as check, count(*) as n from pg_proc where proname = 'student_login'
union all
select 'fn student_transfer_device', count(*) from pg_proc where proname = 'student_transfer_device'
union all
select 'fn teacher_release_device', count(*) from pg_proc where proname = 'teacher_release_device'
union all
select 'fn teacher_set_guardian_phone', count(*) from pg_proc where proname = 'teacher_set_guardian_phone'
union all
select 'fn norm_phone', count(*) from pg_proc where proname = 'norm_phone'
union all
select 'table device_transfer_attempts', count(*) from information_schema.tables
 where table_schema = 'public' and table_name = 'device_transfer_attempts'
union all
select 'students.phone column', count(*) from information_schema.columns
 where table_schema = 'public' and table_name = 'students' and column_name = 'phone'
union all
select 'norm_phone tests ok', case when public.norm_phone('0100 123-4567') = public.norm_phone('+201001234567')
        and public.norm_phone('00201001234567') = public.norm_phone('01001234567') then 1 else 0 end;

commit;

-- migration_v21_codes_phone.sql
-- teacher_class_codes now returns the guardian phone and whether a device is bound,
-- so the dashboard can prefill the phone field and show when a code needs releasing.
-- Run AFTER migration_v20_device_lock.sql (uses public.norm_phone).
begin;

revoke all on function public.teacher_class_codes(uuid) from public;

grant execute on function public.teacher_class_codes(uuid) to authenticated;

select 'fn teacher_class_codes' as check, count(*) as n
  from pg_proc where proname = 'teacher_class_codes'
union all
select 'returns phone', count(*) from pg_proc
 where proname = 'teacher_class_codes'
   and pg_get_function_result(oid) like '%phone%';

commit;

-- migration_v22_student_phone.sql
-- The student types their own mobile number on first login; it is saved on the student
-- and shows in the teacher dashboard and the admin students list.
--  1) student_set_phone(p_token, p_phone, p_device_id) - the signed-in device saves the number.
--  2) admin_students_list now returns phone and device_bound.
-- Run after migration_v20_device_lock.sql and migration_v21_codes_phone.sql.
begin;

grant execute on function public.student_set_phone(text, text, text) to anon, authenticated;

revoke all on function public.admin_students_list(integer) from public, anon;

grant execute on function public.admin_students_list(integer) to authenticated;

-- ------------------------------------------------ 3) verify
select 'fn student_set_phone' as check, count(*) as n from pg_proc where proname = 'student_set_phone'
union all
select 'admin_students_list has phone', count(*) from pg_proc
 where proname = 'admin_students_list' and pg_get_function_result(oid) like '%phone%';

commit;

-- migration_v23_subscription_requests.sql
-- 1) A plan request carries a contact phone (required).
-- 2) One pending request per teacher: a repeat of the same or a lower plan is refused,
--    a higher plan upgrades the pending request in place.
-- 3) Admin can delete a subscription request, and delete a plan that nobody uses.
-- Plan ranking = price_egp, then sort, then created_at (highest wins).
-- Run after migration_v22_student_phone.sql.
begin;

-- ------------------------------------------------------- 2) keep one pending
-- Remove duplicate pending requests per teacher, keeping the newest one.
-- Print how many rows will be removed BEFORE removing them.
select 'pending duplicates to remove' as check, count(*)::text as n
  from (
    select id, row_number() over (partition by teacher_id order by created_at desc, id desc) as rn
      from public.teacher_subscriptions where status = 'pending'
  ) t where t.rn > 1;

select 'pending kept (one per teacher)' as check, count(*)::text as n
  from public.teacher_subscriptions where status = 'pending';

with ranked as (
  select id,
         row_number() over (partition by teacher_id order by created_at desc, id desc) as rn
    from public.teacher_subscriptions
   where status = 'pending'
)
delete from public.teacher_subscriptions ts
 using ranked r
 where ts.id = r.id and r.rn > 1;

revoke all on function public.teacher_request_plan(uuid, text) from public, anon;

grant execute on function public.teacher_request_plan(uuid, text) to authenticated;

revoke all on function public.admin_subscription_delete(uuid) from public, anon;

grant execute on function public.admin_subscription_delete(uuid) to authenticated;

revoke all on function public.admin_plan_delete(uuid) from public, anon;

grant execute on function public.admin_plan_delete(uuid) to authenticated;

revoke all on function public.admin_plans_list() from public, anon;

grant execute on function public.admin_plans_list() to authenticated;

revoke all on function public.admin_subscriptions_list() from public, anon;

grant execute on function public.admin_subscriptions_list() to authenticated;

-- ------------------------------------------------------- 8) verify
select 'pending rows after cleanup' as check, count(*)::text as n
  from public.teacher_subscriptions where status = 'pending'
union all
select 'teachers with >1 pending', count(*)::text from (
  select teacher_id from public.teacher_subscriptions where status = 'pending' group by 1 having count(*) > 1
) x
union all
select 'unique pending index', count(*)::text from pg_indexes
 where indexname = 'subs_one_pending_per_teacher'
union all
select 'contact_phone column', count(*)::text from information_schema.columns
 where table_schema = 'public' and table_name = 'teacher_subscriptions' and column_name = 'contact_phone'
union all
select 'fn admin_plan_delete', count(*)::text from pg_proc where proname = 'admin_plan_delete'
union all
select 'fn admin_subscription_delete', count(*)::text from pg_proc where proname = 'admin_subscription_delete';

commit;

-- migration_v24_move_student.sql
-- Moving a student to another teacher's class keeps every bit of progress:
-- attempts, mastery and student_state are all keyed by student_id only.
--   1) app_settings: general limits the admin can change.
--   2) admin_move_student: admin-only move, capacity checked, logged.
-- Run after migration_v23_subscription_requests.sql.
begin;

revoke all on public.app_settings from anon, authenticated;

insert into public.app_settings (key, value) values
  ('max_classes_per_teacher', 0),
  ('max_students_per_class', 30),
  ('codes_per_class', 30)
on conflict (key) do nothing;

revoke all on function public.setting_int(text, integer) from public, anon;

grant execute on function public.setting_int(text, integer) to authenticated;

revoke all on function public.admin_settings_get() from public, anon;

grant execute on function public.admin_settings_get() to authenticated;

revoke all on function public.admin_settings_set(text, integer) from public, anon;

grant execute on function public.admin_settings_set(text, integer) to authenticated;

revoke all on public.student_moves from anon, authenticated;

revoke all on function public.admin_move_student(uuid, uuid) from public, anon;

grant execute on function public.admin_move_student(uuid, uuid) to authenticated;

-- ------------------------------------------------------- 4) verify
select 'fn admin_move_student' as check, count(*)::text as n from pg_proc where proname = 'admin_move_student'
union all
select 'table student_moves', count(*)::text from information_schema.tables
 where table_schema = 'public' and table_name = 'student_moves'
union all
select 'settings rows', count(*)::text from public.app_settings
union all
select 'students', count(*)::text from public.students where deleted_at is null
union all
select 'attempts rows', count(*)::text from public.attempts
union all
select 'mastery rows', count(*)::text from public.mastery;

commit;

-- migration_v25_limits.sql
-- General limits enforced in the database, plus 30 codes per class.
--   1) create_class: respects app_settings.max_classes_per_teacher (0 = no limit)
--   2) teacher_create_student: respects app_settings.max_students_per_class
--   3) teacher_generate_codes: default 30 codes instead of 25
-- Run after migration_v24_move_student.sql (app_settings + setting_int).
begin;

-- ------------------------------------------------------- 4) verify
select 'setting max_students_per_class' as check, public.setting_int('max_students_per_class', 30)::text as n
union all
select 'setting max_classes_per_teacher', public.setting_int('max_classes_per_teacher', 0)::text
union all
select 'setting codes_per_class', public.setting_int('codes_per_class', 30)::text
union all
select 'create_class has limit', case when position('classes_limit' in pg_get_functiondef('public.create_class(text)'::regprocedure)) > 0 then '1' else '0' end
union all
select 'create_student has cap', case when position('class_full' in pg_get_functiondef('public.teacher_create_student(uuid,text,text)'::regprocedure)) > 0 then '1' else '0' end
union all
select 'generate_codes default 30', case when pg_get_function_arguments('public.teacher_generate_codes(uuid,integer)'::regprocedure) like '%30%' then '1' else '0' end;

commit;

-- migration_v26_grants_fix.sql
-- Fixes the admin dashboard after v22-v25:
--   1) admin_students_list was broken: plpgsql could not tell a column from an
--      OUT parameter (42702). Rebuilt with #variable_conflict use_column.
--   2) Re-grants execute on every function that was dropped and recreated,
--      so the dashboard can call all of them again.
--   3) Reloads the PostgREST schema cache.
begin;

-- ------------------------------------------------------- 2) grants, all at once
do $$
declare
  sig text;
  sigs text[] := array[
    'public.admin_students_list(integer)',
    'public.admin_subscriptions_list()',
    'public.admin_plans_list()',
    'public.admin_plan_save(uuid,text,integer,integer,integer,boolean,integer)',
    'public.admin_plan_delete(uuid)',
    'public.admin_subscription_delete(uuid)',
    'public.admin_activate_subscription(uuid,integer)',
    'public.admin_classes_list()',
    'public.admin_teachers_list()',
    'public.admin_schools_list()',
    'public.admin_stats()',
    'public.admin_settings_get()',
    'public.admin_settings_set(text,integer)',
    'public.admin_move_student(uuid,uuid)',
    'public.teacher_class_codes(uuid)',
    'public.teacher_curriculum(uuid)',
    'public.teacher_release_device(uuid)',
    'public.teacher_set_guardian_phone(uuid,text)',
    'public.teacher_request_plan(uuid,text)',
    'public.teacher_generate_codes(uuid,integer)',
    'public.teacher_create_student(uuid,text,text)',
    'public.create_class(text)',
    'public.setting_int(text,integer)'
  ];
begin
  foreach sig in array sigs loop
    begin
      execute format('grant execute on function %s to authenticated', sig);
    exception when undefined_function then
      raise notice 'skip missing %', sig;
    end;
  end loop;

  -- anon-callable student entry points
  begin execute 'grant execute on function public.student_login(text,text) to anon'; exception when undefined_function then null; end;
  begin execute 'grant execute on function public.student_set_phone(text,text,text) to anon'; exception when undefined_function then null; end;
  begin execute 'grant execute on function public.student_transfer_device(text,text,text) to anon'; exception when undefined_function then null; end;
  begin execute 'grant execute on function public.plans_list() to anon'; exception when undefined_function then null; end;
end $$;

-- ------------------------------------------------------- 3) reload the API cache
notify pgrst, 'reload schema';

-- ------------------------------------------------------- 4) verify
select 'admin_students_list exec (authenticated)' as check,
       has_function_privilege('authenticated', 'public.admin_students_list(integer)', 'execute')::text as n
union all
select 'admin_subscriptions_list exec',
       has_function_privilege('authenticated', 'public.admin_subscriptions_list()', 'execute')::text
union all
select 'admin_plans_list exec',
       has_function_privilege('authenticated', 'public.admin_plans_list()', 'execute')::text
union all
select 'admin_move_student exec',
       has_function_privilege('authenticated', 'public.admin_move_student(uuid,uuid)', 'execute')::text
union all
select 'admin_plan_delete exec',
       has_function_privilege('authenticated', 'public.admin_plan_delete(uuid)', 'execute')::text
union all
select 'admin_subscription_delete exec',
       has_function_privilege('authenticated', 'public.admin_subscription_delete(uuid)', 'execute')::text
union all
select 'admin_settings_get exec',
       has_function_privilege('authenticated', 'public.admin_settings_get()', 'execute')::text
union all
select 'teacher_class_codes exec',
       has_function_privilege('authenticated', 'public.teacher_class_codes(uuid)', 'execute')::text
union all
select 'create_class exec',
       has_function_privilege('authenticated', 'public.create_class(text)', 'execute')::text
union all
select 'teacher_create_student exec',
       has_function_privilege('authenticated', 'public.teacher_create_student(uuid,text,text)', 'execute')::text
union all
select 'teacher_generate_codes exec',
       has_function_privilege('authenticated', 'public.teacher_generate_codes(uuid,integer)', 'execute')::text
union all
select 'student_set_phone exec (anon)',
       has_function_privilege('anon', 'public.student_set_phone(text,text,text)', 'execute')::text;

commit;

-- migration_v27_space_report.sql
-- Estimated space per teacher (admin only).
-- Storage today holds nothing (book PDFs live on Google Drive, covers are not built yet),
-- so the only real usage is Postgres rows. This sums the row bytes of each teacher's
-- students and their progress rows. It is an ESTIMATE: it does not include indexes,
-- WAL, or the shared curriculum tables (docs/questions belong to nobody).
-- Run after migration_v26_grants_fix.sql.
begin;

revoke all on function public.admin_space_report() from public, anon;

grant execute on function public.admin_space_report() to authenticated;

revoke all on function public.admin_space_total() from public, anon;

grant execute on function public.admin_space_total() to authenticated;

select 'fn admin_space_report' as check, count(*)::text as n
  from pg_proc where proname = 'admin_space_report'
union all
select 'fn admin_space_total', count(*)::text from pg_proc where proname = 'admin_space_total'
union all
select 'report exec (authenticated)',
       has_function_privilege('authenticated', 'public.admin_space_report()', 'execute')::text
union all
select 'total exec (authenticated)',
       has_function_privilege('authenticated', 'public.admin_space_total()', 'execute')::text
union all
select 'students rows', count(*)::text from public.students where deleted_at is null
union all
select 'attempts rows', count(*)::text from public.attempts;

commit;

-- migration_v28_admin_delete.sql
-- The admin had no way to delete a student or a class (admin_soft_delete only knows
-- doc / question / monster / school / teacher). This adds both, with guards.
-- Run after migration_v27_space_report.sql.
begin;

revoke all on function public.admin_delete_student(uuid) from public, anon;

grant execute on function public.admin_delete_student(uuid) to authenticated;

revoke all on function public.admin_delete_class(uuid, boolean) from public, anon;

grant execute on function public.admin_delete_class(uuid, boolean) to authenticated;

-- ------------------------------------------------------- 3) verify
select 'fn admin_delete_student' as check, count(*)::text as n from pg_proc where proname = 'admin_delete_student'
union all
select 'fn admin_delete_class', count(*)::text from pg_proc where proname = 'admin_delete_class'
union all
select 'delete_student exec',
       has_function_privilege('authenticated', 'public.admin_delete_student(uuid)', 'execute')::text
union all
select 'delete_class exec',
       has_function_privilege('authenticated', 'public.admin_delete_class(uuid,boolean)', 'execute')::text
union all
select 'students now', count(*)::text from public.students where deleted_at is null
union all
select 'classes now', count(*)::text from public.classes where archived = false;

commit;

-- migration_v29_active_students.sql
-- The class capacity now counts ACTIVE students only: a student who has a name or
-- has logged in at least once. Empty code rows (placeholders created by
-- teacher_generate_codes) no longer fill the class.
-- Affects: teacher_create_student (add), admin_move_student (target class).
-- Run after migration_v28_admin_delete.sql.
begin;

-- ------------------------------------------------------- 3) verify
select 'create_student counts active only' as check,
       case when position('btrim(s.display_name)' in pg_get_functiondef('public.teacher_create_student(uuid,text,text)'::regprocedure)) > 0 then '1' else '0' end as n
union all
select 'move_student counts active only',
       case when position('btrim(s.display_name)' in pg_get_functiondef('public.admin_move_student(uuid,uuid)'::regprocedure)) > 0 then '1' else '0' end
union all
select 'setting max_students_per_class', public.setting_int('max_students_per_class', 30)::text
union all
select 'active students now', count(*)::text from public.students
 where deleted_at is null and (coalesce(btrim(display_name), '') <> '' or last_seen is not null)
union all
select 'all students now', count(*)::text from public.students where deleted_at is null;

commit;

-- migration_v30_book_covers.sql
-- Book cover images: a public Storage bucket + a cover_url column on the book,
-- exposed to the game (curriculum_public) and to the admin curriculum editor.
-- Upload path in Storage: covers/<book_id>/<timestamp>.webp (written by the dashboard).
-- Run after migration_v29_active_students.sql.
begin;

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

revoke all on function public.admin_book_cover_set(text, text) from public, anon;

grant execute on function public.admin_book_cover_set(text, text) to authenticated;

grant execute on function public.curriculum_public() to anon, authenticated;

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

-- migration_v31_space_storage.sql
-- Include Storage usage in the admin space counter.
-- Until now admin_space_total() measured only Postgres rows; book covers live in the
-- Storage bucket "covers", which has its own 1 GB quota on the free plan.
-- This adds storage_bytes / storage_objects / storage_limit_bytes / storage_buckets
-- and total_used_bytes (database + storage). Still an ESTIMATE for the database part:
-- no indexes, no WAL, no shared curriculum tables.
-- Run after migration_v30_book_covers.sql.
begin;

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

-- migration_v32_solo_phase1.sql
-- Solo-levelling, phase 1: gate + daily mission + compensation mission + instant dungeon.
--
-- Governing rule: nothing here can block studying. Reading, review and teacher
-- homework stay open with no lock. Missions only move XP and the mission wallet
-- (gold). A missed daily never hides content; it opens a compensation mission.
--
-- Gold is NOT awarded in phase 1 (product decision): the game already has a
-- client-side city economy (res.gold) and two wallets in one game confuse the
-- student. missions.gold_reward and xp_events.gold stay in place, always 0,
-- until the city economy moves server-side. Nothing spends gold here.
--
-- XP is server-side only. It is never read from student_state (that jsonb is
-- client-controlled). Every XP/gold change is a row in xp_events, so it can be
-- audited and deleted.
--
-- All new tables carry deleted_at from the start, and every admin action that
-- creates data has a matching delete function.
-- Run after migration_v31_space_storage.sql.

begin;

-- ------------------------------------------------------------- 7) grants
revoke all on function public.solo_level_for_xp(bigint) from public, anon;

revoke all on function public.solo_xp_for_level(integer) from public, anon;

revoke all on function public.solo_rank_for_level(integer) from public, anon;

grant execute on function public.solo_level_for_xp(bigint) to anon, authenticated;

grant execute on function public.solo_xp_for_level(integer) to anon, authenticated;

grant execute on function public.solo_rank_for_level(integer) to anon, authenticated;

revoke all on function public.solo_ensure_profile(uuid) from public, anon, authenticated;

revoke all on function public.solo_recalc(uuid) from public, anon, authenticated;

revoke all on function public.solo_daily_row(uuid, date) from public, anon, authenticated;

revoke all on function public.solo_status(text) from public;

revoke all on function public.solo_start(text, uuid, date) from public;

revoke all on function public.solo_answer(text, uuid, uuid, integer, integer) from public;

revoke all on function public.solo_finish(text, uuid) from public;

revoke all on function public.solo_questions(text, uuid, integer) from public;

grant execute on function public.solo_status(text) to anon, authenticated;

grant execute on function public.solo_start(text, uuid, date) to anon, authenticated;

grant execute on function public.solo_answer(text, uuid, uuid, integer, integer) to anon, authenticated;

grant execute on function public.solo_finish(text, uuid) to anon, authenticated;

grant execute on function public.solo_questions(text, uuid, integer) to anon, authenticated;

revoke all on function public.admin_missions_list() from public, anon;

revoke all on function public.admin_mission_save(uuid, text, text, text, text, text[], integer, integer, integer, integer, integer, integer, boolean, integer, jsonb) from public, anon;

revoke all on function public.admin_mission_delete(uuid) from public, anon;

revoke all on function public.admin_run_delete(uuid) from public, anon;

revoke all on function public.admin_solo_adjust(uuid, integer, integer, text) from public, anon;

revoke all on function public.admin_solo_profile_delete(uuid) from public, anon;

grant execute on function public.admin_missions_list() to authenticated;

grant execute on function public.admin_mission_save(uuid, text, text, text, text, text[], integer, integer, integer, integer, integer, integer, boolean, integer, jsonb) to authenticated;

grant execute on function public.admin_mission_delete(uuid) to authenticated;

grant execute on function public.admin_run_delete(uuid) to authenticated;

grant execute on function public.admin_solo_adjust(uuid, integer, integer, text) to authenticated;

grant execute on function public.admin_solo_profile_delete(uuid) to authenticated;

-- ------------------------------------------------- 9) starter missions
-- Empty doc_ids means "any published question", so these work before the
-- admin picks documents. Editing them from the panel overwrites these values.
insert into public.missions (slug, title, sub, kind, doc_ids, target_correct,
                             time_limit_sec, xp_reward, gold_reward, level_min,
                             daily_cap, enabled, sort, settings)
select v.slug, v.title, v.sub, v.kind, '{}'::text[], v.target_correct,
       v.time_limit_sec, v.xp_reward, v.gold_reward, v.level_min,
       v.daily_cap, true, v.sort, v.settings::jsonb
  from (values
    ('daily-review', 'مهمة اليوم', 'مراجعة سريعة', 'daily', 5, null::integer, 30, 0, 1, 1, 10, '{}'),
    ('daily-deep',   'مهمة اليوم', 'مراجعة موسّعة', 'daily', 10, null::integer, 60, 0, 1, 1, 20, '{}'),
    ('dungeon-quick','الزنزانة الفورية', '٣ دقايق ضد الوقت', 'dungeon', 8, 180, 40, 0, 1, 2, 30, '{}'),
    ('gate-e1',      'البوابة الأولى', 'تفتح من المستوى ٣', 'gate', 12, 300, 120, 0, 3, 1, 40, '{}')
  ) as v(slug, title, sub, kind, target_correct, time_limit_sec, xp_reward, gold_reward, level_min, daily_cap, sort, settings)
 where not exists (select 1 from public.missions m where m.slug = v.slug and m.deleted_at is null);

-- ------------------------------------------------------- 8) self checks
select 'table player_profiles' as check, count(*)::text as n
  from information_schema.tables where table_schema = 'public' and table_name = 'player_profiles'
union all
select 'table missions', count(*)::text from information_schema.tables
 where table_schema = 'public' and table_name = 'missions'
union all
select 'table mission_runs', count(*)::text from information_schema.tables
 where table_schema = 'public' and table_name = 'mission_runs'
union all
select 'table daily_assignments', count(*)::text from information_schema.tables
 where table_schema = 'public' and table_name = 'daily_assignments'
union all
select 'table xp_events', count(*)::text from information_schema.tables
 where table_schema = 'public' and table_name = 'xp_events'
union all
select 'fn solo_status', count(*)::text from pg_proc where proname = 'solo_status'
union all
select 'fn admin_mission_save', count(*)::text from pg_proc where proname = 'admin_mission_save'
union all
select 'level at 0 xp', public.solo_level_for_xp(0)::text
union all
select 'level at 450 xp', public.solo_level_for_xp(450)::text
union all
select 'rank at level 12', public.solo_rank_for_level(12)
union all
select 'missions now', count(*)::text from public.missions where deleted_at is null
union all
select 'seed daily', count(*)::text from public.missions where kind = 'daily' and deleted_at is null
union all
select 'seed dungeon', count(*)::text from public.missions where kind = 'dungeon' and deleted_at is null
union all
select 'seed gate', count(*)::text from public.missions where kind = 'gate' and deleted_at is null
union all
select 'gold rewards zero', count(*)::text from public.missions where coalesce(gold_reward, 0) <> 0
union all
select 'fn solo_questions', count(*)::text from pg_proc where proname = 'solo_questions'
union all
select 'published questions', count(*)::text from public.questions where deleted_at is null and status = 'published';

commit;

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

revoke all on function public.student_state_push(text, jsonb, bigint) from public;

grant execute on function public.student_state_push(text, jsonb, bigint) to anon, authenticated;

-- ٥) نبلّغ PostgREST يقرأ الـschema من جديد
notify pgrst, 'reload schema';

commit;

-- ============================================================================
-- migration_v36_internal_fn_grants.sql
-- تثبيت سحب الصلاحيات من دوال داخلية كانت مفتوحة في schema.sql.
--
-- الخلفية: `schema.sql` في الريبو (نسخة قديمة) لسه بيكتب
--   grant execute ... to anon, authenticated
-- لـ student_change_phone و teacher_active_plan و teacher_over_limit
-- و teacher_student_count و student_public — بينما القاعدة الحية **ساحبة**
-- الصلاحيات دي بالفعل (اتأكدت: كلها بترجع 401 permission denied لـanon).
--
-- يعني ده مش إصلاح ثغرة حية، ده تثبيت للوضع الصح عشان أي حد يبني القاعدة
-- من `schema.sql` ما يفتحش الباب تاني.
--
-- idempotent: يتنفذ أكتر من مرة بأمان.
-- ============================================================================
begin;

-- ١) دوال مساعدة داخلية: بتتنادى من دوال security definer تانية، مش من العميل
revoke all on function public.teacher_active_plan(uuid) from public, anon, authenticated;

revoke all on function public.teacher_over_limit(uuid) from public, anon, authenticated;

revoke all on function public.teacher_student_count(uuid) from public, anon, authenticated;

-- ٢) كود ميت: مفيش أي نداء ليه من اللعبة ولا من اللوحة، وكان بياخد كود الفصل
--    + اسم الطالب وبيغيّر رقم ولي الأمر. بيتسيب مرفوض لحد ما يبقى له استخدام
--    حقيقي بتحقق من كود الطالب أو الجهاز.
revoke all on function public.student_change_phone(text, text, text) from public, anon, authenticated;

-- ٣) باني JSON للطالب: بيتنادى من دوال definer بس
revoke all on function public.student_public(public.students, public.classes) from public, anon, authenticated;

-- ٤) الواجهة المحصّنة بـauth.uid() تفضل متاحة للمعلم المسجل
grant execute on function public.teacher_my_plan() to authenticated;

-- ٥) نبلّغ PostgREST
notify pgrst, 'reload schema';

commit;
