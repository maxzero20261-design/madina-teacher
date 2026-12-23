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
