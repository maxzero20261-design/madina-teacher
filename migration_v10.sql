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
