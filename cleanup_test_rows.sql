-- =====================================================================
-- cleanup_test_rows.sql - one-off permanent removal of the archived
-- test records created during the security / click-through tests.
-- Run in Supabase SQL Editor. Nothing else is touched.
-- =====================================================================
begin;

-- test document (slug test-del-2026)
delete from public.questions where doc_id = '10b1fc3d-bffa-4abb-b5bc-1a86b4cc791f';
delete from public.docs      where id      = '10b1fc3d-bffa-4abb-b5bc-1a86b4cc791f';

-- test monster (slug test-del-monster)
delete from public.monsters  where id      = '2300406a-8cfd-41d6-a968-c7ad5749c6d4';

-- test school
delete from public.schools   where id      = 'a232c9c3-b654-4981-bc1e-0d945f39961e';

-- test teacher (TCH-A8D7A) and its auth account (tch-a8d7a@teachers.madina-ilm.app)
-- teachers.user_id has ON DELETE CASCADE from auth.users, but we delete
-- the teacher row explicitly first so the result is obvious.
delete from public.teachers where uid = 'TCH-A8D7A';
delete from auth.identities where user_id in (select id from auth.users where email = 'tch-a8d7a@teachers.madina-ilm.app');
delete from auth.users where email = 'tch-a8d7a@teachers.madina-ilm.app';

commit;

-- verification: all of these must return 0
select
  (select count(*) from public.docs     where slug = 'test-del-2026')      as test_docs,
  (select count(*) from public.monsters where slug = 'test-del-monster')   as test_monsters,
  (select count(*) from public.schools  where id   = 'a232c9c3-b654-4981-bc1e-0d945f39961e') as test_schools,
  (select count(*) from public.teachers where uid  = 'TCH-A8D7A')          as test_teachers,
  (select count(*) from auth.users      where email = 'tch-a8d7a@teachers.madina-ilm.app')   as test_auth;
