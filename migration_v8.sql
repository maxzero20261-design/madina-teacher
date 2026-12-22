-- =====================================================================
-- مدينة العلم — ترقية ٨: جداول الكتب والمنهج
--   tabs (9) → books (33) → links to docs (91)
--   كل حاجة قابلة للتعديل من لوحة الإدارة، واللعبة بتقرأ نسخة للعامة.
-- =====================================================================

create table if not exists public.curriculum_tabs (
  id         text primary key,
  name       text not null,
  sub        text,
  icon       text,
  sort       integer not null default 0,
  active     boolean not null default true,
  updated_at timestamptz not null default now()
);
alter table public.curriculum_tabs enable row level security;
revoke all on public.curriculum_tabs from anon, authenticated;

create table if not exists public.curriculum_books (
  id         text primary key,
  tab_id     text not null references public.curriculum_tabs(id) on delete cascade,
  name       text not null,
  sub        text,
  icon       text,
  note       text,
  is_ref     boolean not null default false,
  sort       integer not null default 0,
  active     boolean not null default true,
  updated_at timestamptz not null default now()
);
alter table public.curriculum_books enable row level security;
revoke all on public.curriculum_books from anon, authenticated;
create index if not exists curriculum_books_tab_idx on public.curriculum_books (tab_id, sort);

create table if not exists public.curriculum_book_docs (
  book_id  text not null references public.curriculum_books(id) on delete cascade,
  doc_id   text not null,
  position integer not null default 0,
  primary key (book_id, doc_id)
);
alter table public.curriculum_book_docs enable row level security;
revoke all on public.curriculum_book_docs from anon, authenticated;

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
revoke all on function public.admin_curriculum_tab_save(text, text, text, text, integer, boolean) from public, anon;
grant execute on function public.admin_curriculum_tab_save(text, text, text, text, integer, boolean) to authenticated;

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
revoke all on function public.admin_curriculum_book_save(text, text, text, text, text, text, boolean, integer, boolean, text[]) from public, anon;
grant execute on function public.admin_curriculum_book_save(text, text, text, text, text, text, boolean, integer, boolean, text[]) to authenticated;

create or replace function public.admin_curriculum_tab_delete(p_id text)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  perform public.admin_guard();
  delete from public.curriculum_tabs where id = p_id;
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.admin_curriculum_tab_delete(text) from public, anon;
grant execute on function public.admin_curriculum_tab_delete(text) to authenticated;

create or replace function public.admin_curriculum_book_delete(p_id text)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  perform public.admin_guard();
  delete from public.curriculum_books where id = p_id;
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.admin_curriculum_book_delete(text) from public, anon;
grant execute on function public.admin_curriculum_book_delete(text) to authenticated;

-- ---------------------------- قراءة الإدارة ----------------------------
create or replace function public.admin_curriculum()
returns jsonb language plpgsql stable security definer set search_path = public, pg_temp as $$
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
                         'sort', b.sort, 'active', b.active,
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
end $$;
revoke all on function public.admin_curriculum() from public, anon;
grant execute on function public.admin_curriculum() to authenticated;

-- ---------------------------- قراءة اللعبة (عامة) ----------------------------
create or replace function public.curriculum_public()
returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', t.id, 'name', t.name, 'sub', t.sub, 'icon', t.icon, 'sort', t.sort,
           'books', coalesce((
              select jsonb_agg(jsonb_build_object(
                       'id', b.id, 'name', b.name, 'sub', b.sub, 'icon', b.icon,
                       'note', b.note, 'is_ref', b.is_ref, 'sort', b.sort,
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
$$;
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
