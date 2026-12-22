import { CFG } from './config.js';

const CFG_KEY = 'madina_admin_cfg';
// إعدادات الاتصال مدموجة في الملف — مفيش أي شاشة إعداد ولا مفاتيح للمستخدم
const DEFAULT_CFG = CFG;
const S = { sb: null, cfg: null, session: null, docs: [], doc: null, q: null, tab: 'overview' };

const $ = (id) => document.getElementById(id);
function showErr(el, msg) { if (!el) return; el.textContent = msg || ''; el.hidden = !msg; }
function el(tag, cls, text) { const e = document.createElement(tag); if (cls) e.className = cls; if (text != null) e.textContent = text; return e; }
function loadCfg() { try { return JSON.parse(localStorage.getItem(CFG_KEY) || 'null'); } catch (e) { return null; } }
function saveCfg(c) { try { localStorage.setItem(CFG_KEY, JSON.stringify(c)); } catch (e) {} }
function show(id) { ['view-setup','view-login','view-app'].forEach(v => { $(v).hidden = v !== id; }); }
function appErr(e) { showErr($('err-app'), (e && e.message) || String(e)); }
function fmtDate(v) {
  if (!v) return '—';
  try { return new Date(v).toLocaleString('ar-EG', { day: 'numeric', month: 'short', hour: '2-digit', minute: '2-digit' }); }
  catch (e) { return String(v); }
}

async function rpc(name, args) {
  const { data, error } = await S.sb.rpc(name, args || {});
  if (error) throw new Error(error.message || String(error));
  return data;
}

function apiUrl(path) { return String(S.cfg.projectUrl || '').replace(/\/+$/, '') + '/functions/v1/teacher-api' + path; }
async function apiCall(path, body) {
  const tok = (S.session && S.session.access_token) || '';
  const r = await fetch(apiUrl(path), {
    method: 'POST',
    headers: { 'content-type': 'application/json', apikey: S.cfg.anonKey, Authorization: 'Bearer ' + tok },
    body: JSON.stringify(body || {})
  });
  const txt = await r.text();
  let d = {}; try { d = txt ? JSON.parse(txt) : {}; } catch (e) { d = { error: txt }; }
  if (!r.ok) throw new Error(d.error || ('http ' + r.status));
  return d;
}
function apiErr(code) {
  const m = {
    bad_uid: 'الكود مش موجود.', bad_password: 'كلمة السر غلط.', teacher_disabled: 'المعلم معطّل.',
    not_admin: 'الحساب ده مش أدمن.', not_signed_in: 'لازم تدخل تاني.', missing_fields: 'ناقص بيانات.',
    auth_error: 'مشكلة في إنشاء الحساب.', uid_exhausted: 'مش قادر أولّد كود فاضي، جرّب تاني.',
    teacher_not_found: 'المعلم مش موجود.'
  };
  return m[code] || ('خطأ: ' + code);
}

/** جدول بيتحول كروت على الموبايل. */
function renderTable(box, cols, rows, emptyText) {
  box.innerHTML = '';
  if (!rows || !rows.length) { box.appendChild(el('div', 'muted', emptyText || 'مفيش بيانات لسه.')); return; }
  const t = el('table', 'tbl');
  const thead = el('thead'); const hr = el('tr');
  cols.forEach(c => hr.appendChild(el('th', null, c.label)));
  thead.appendChild(hr); t.appendChild(thead);
  const tb = el('tbody');
  rows.forEach(r => {
    const tr = el('tr');
    cols.forEach(c => {
      const td = el('td');
      td.dataset.label = c.label;
      if (c.cls) td.className = c.cls;
      const v = c.render ? c.render(r) : r[c.key];
      if (v instanceof Node) td.appendChild(v);
      else td.textContent = (v == null || v === '') ? '—' : String(v);
      tr.appendChild(td);
    });
    tb.appendChild(tr);
  });
  t.appendChild(tb); box.appendChild(t);
}
function pill(text, cls) { return el('span', 'pill' + (cls ? ' ' + cls : ''), text); }
function actionCell(buttons) {
  const td = el('td', 'acts');
  buttons.forEach(b => { if (b) td.appendChild(b); });
  return td;
}
function btn(label, cls, onclick) { const b = el('button', 'btn ' + (cls || 'sec') + ' sm', label); b.onclick = onclick; return b; }

/* ---------------- الإعداد ---------------- */
$('cfg-reload').addEventListener('click', () => location.reload());
/* ---------------- الدخول ---------------- */
async function initSupabase() {
  try {
    const mod = await import('https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2/+esm');
    S.sb = mod.createClient(S.cfg.projectUrl, S.cfg.anonKey, { auth: { persistSession: true } });
  } catch (e) {
    show('view-setup');
    return;
  }
  S.sb.auth.onAuthStateChange((_e, session) => {
    S.session = session;
    if (session) enterApp(); else show('view-login');
  });
  const { data } = await S.sb.auth.getSession();
  S.session = data && data.session;
  if (S.session) await enterApp(); else show('view-login');
}

$('login-form').addEventListener('submit', async (e) => {
  e.preventDefault();
  showErr($('login-err'), '');
  const email = $('login-email').value.trim();
  const pass = $('login-pass').value;
  if (!email || !pass) { showErr($('login-err'), 'اكتب الإيميل وكلمة السر.'); return; }
  const b = $('btn-login'); b.disabled = true; b.textContent = 'بندخل...';
  try {
    const { error } = await S.sb.auth.signInWithPassword({ email, password: pass });
    if (error) throw error;
  } catch (err) {
    const m = (err && (err.message || err.error_description)) || String(err);
    showErr($('login-err'), /invalid/i.test(m) ? 'الإيميل أو كلمة السر غلط.' : m);
  } finally { b.disabled = false; b.textContent = 'دخول'; }
});



/* ---------------- التطبيق ---------------- */
async function enterApp() {
  show('view-app');
  const who = $('who'); who.innerHTML = '';
  const email = (S.session && S.session.user && S.session.user.email) || '';
  if (email) who.appendChild(el('span', null, email));
  const out = el('button', 'btn sec sm', 'خروج');
  out.onclick = async () => { await S.sb.auth.signOut(); S.session = null; show('view-login'); };
  who.appendChild(out);
  await loadOverview();
  if (S.tab !== 'overview') await loadTab(S.tab);
}

const TABS = ['overview','curriculum','schools','students','classes','plans','stats','monsters'];
async function loadTab(name) {
  S.tab = name;
  if (name === 'overview') return loadOverview();
  if (name === 'curriculum') return loadDocs();
  if (name === 'schools') return Promise.all([loadSchools(), loadTeachers()]);
  if (name === 'students') return loadStudents();
  if (name === 'classes') return loadClasses();
  if (name === 'plans') return loadPlans();
  if (name === 'stats') return loadStats();
  if (name === 'monsters') return loadMonsters();
}
$('tabs').addEventListener('click', async (e) => {
  const b = e.target.closest('.tab'); if (!b) return;
  document.querySelectorAll('.tab').forEach(t => t.classList.toggle('on', t === b));
  TABS.forEach(n => { const p = $('tab-' + n); if (p) p.hidden = (n !== b.dataset.tab); });
  showErr($('err-app'), '');
  await loadTab(b.dataset.tab);
});

/* ---------------- نظرة عامة ---------------- */
async function loadOverview() {
  try {
    const o = await rpc('admin_overview');
    const box = $('ov-cards'); box.innerHTML = '';
    const cards = [
      ['وثائق منشورة', o.docs_published],
      ['مستنية مراجعة (وثائق)', o.docs_pending],
      ['مستنية مراجعة (أسئلة)', o.questions_pending],
      ['معلمين', o.teachers],
      ['فصول', o.classes],
      ['طلبة', o.students],
      ['محاولات', o.attempts],
      ['مدارس', o.schools]
    ];
    cards.forEach(([k, v]) => {
      const c = el('div', 'stat');
      c.appendChild(el('div', 'k', k));
      c.appendChild(el('div', 'v', String(v == null ? 0 : v)));
      box.appendChild(c);
    });
    const weak = o.weakest || [];
    const wbox = $('ov-weak');
    if (!weak.length) { wbox.textContent = 'مفيش بيانات كفاية لسه.'; return; }
    const list = el('div', 'list');
    weak.forEach(w => {
      const it = el('div', 'item');
      it.appendChild(el('div', 't', (w.doc_id || '') + ' · سؤال ' + (w.question_id || '')));
      const right = el('div', 'row');
      right.appendChild(el('span', 'badge', w.tries + ' محاولة'));
      right.appendChild(el('span', 'pill ' + (w.pct < 50 ? 'bad' : ''), w.pct + '% صح'));
      it.appendChild(right);
      list.appendChild(it);
    });
    wbox.innerHTML = ''; wbox.appendChild(list);
  } catch (e) { appErr(e); }
}

/* ---------------- المنهج: الوثائق ---------------- */
function statusPill(d) {
  if (d.status === 'published') return pill('منشور', 'ok');
  if (d.status === 'archived') return pill('مؤرشف', 'gray');
  return pill('مسودة', 'gray');
}
function reviewPill(d) {
  if (d.review_state === 'approved') return pill('موافق عليه', 'ok');
  if (d.review_state === 'rejected') return pill('مرفوض', 'bad');
  return pill('مستني', 'gray');
}

async function loadDocs() {
  try {
    const docs = await rpc('admin_docs_list');
    S.docs = docs || [];
    renderTable($('doc-list'), [
      { label: 'العنوان', render: d => d.title },
      { label: 'slug', cls: 'mono', render: d => d.slug },
      { label: 'الترتيب', render: d => String(d.order_index) },
      { label: 'الحالة', render: d => statusPill(d) },
      { label: 'المراجعة', render: d => reviewPill(d) },
      { label: 'أوامر', cls: 'acts', render: d => {
          const wrap = el('div', 'acts');
          wrap.appendChild(btn('تعديل', 'sec', () => openDocForm(d)));
          wrap.appendChild(btn('الأسئلة', 'sec', () => openQuestions(d)));
          wrap.appendChild(btn(d.review_state === 'approved' ? 'إلغاء الموافقة' : 'موافقة', 'sec',
            () => review('doc', d.id, d.review_state === 'approved' ? 'pending' : 'approved')));
          wrap.appendChild(btn(d.status === 'published' ? 'إلغاء النشر' : 'نشر', '', () => publish('doc', d.id, d.status !== 'published')));
          wrap.appendChild(btn('حذف', 'danger', () => deleteDoc(d)));
          return wrap;
        } }
    ], S.docs, 'مفيش وثائق لسه. ابدأ بـ«وثيقة جديدة».');
  } catch (e) { appErr(e); }
}

async function review(kind, id, state) {
  try {
    await rpc('admin_review', { p_kind: kind, p_id: id, p_state: state });
    await loadDocs(); if (S.doc) await openQuestions(S.doc);
  } catch (e) { appErr(e); }
}
async function publish(kind, id, on) {
  try {
    await rpc('admin_publish', { p_kind: kind, p_id: id, p_on: on });
    await loadDocs(); if (S.doc) await openQuestions(S.doc);
  } catch (e) {
    appErr(new Error(/needs_approval/.test(e.message) ? 'مش هينفع ينشر قبل الموافقة. وافق الأول وبعدين انشر.' : e.message));
  }
}

async function deleteDoc(d) {
  let n = 0;
  try { const qs = await rpc('admin_questions_list', { p_doc_id: d.id }); n = (qs || []).length; } catch (e) {}
  const msg = n
    ? 'الوثيقة فيها ' + n + ' سؤال. لو حذفتها هتتشال معاها من اللوحة واللعبة (بس هتفضل في القاعدة). متأكد؟'
    : 'متأكد؟ الوثيقة هتتشال من اللوحة واللعبة (بس هتفضل في القاعدة).';
  if (!confirm(msg)) return;
  try {
    const removed = await rpc('admin_soft_delete', { p_kind: 'doc', p_id: d.id });
    if (S.doc && S.doc.id === d.id) { S.doc = null; $('q-card').hidden = true; }
    await loadDocs();
    if (removed) appErr(new Error('اتشالت الوثيقة و' + removed + ' سؤال معاها.'));
  } catch (e) { appErr(e); }
}

function openDocForm(d) {
  S.doc = null;
  $('q-card').hidden = true;
  $('doc-form-card').hidden = false;
  $('doc-form-card').dataset.id = d ? d.id : '';
  $('doc-form-title').textContent = d ? 'تعديل وثيقة' : 'وثيقة جديدة';
  $('doc-slug').value = d ? d.slug : '';
  $('doc-title').value = d ? d.title : '';
  $('doc-subject').value = d ? (d.subject || '') : '';
  $('doc-grade').value = d && d.grade != null ? d.grade : '';
  $('doc-order').value = d ? d.order_index : 0;
  $('doc-status').value = d ? d.status : 'draft';
  const lines = d && Array.isArray(d.body) ? d.body : (d && d.body && Array.isArray(d.body.lines) ? d.body.lines : []);
  $('doc-body').value = lines.join('\n');
  showErr($('doc-err'), '');
  $('doc-form-card').scrollIntoView({ behavior: 'smooth', block: 'start' });
}
$('doc-new').onclick = () => openDocForm(null);
$('doc-cancel').onclick = () => { $('doc-form-card').hidden = true; };
$('doc-refresh').onclick = () => loadDocs();
$('doc-save').onclick = async () => {
  showErr($('doc-err'), '');
  const body = $('doc-body').value.split('\n').map(s => s.trim()).filter(Boolean);
  const id = $('doc-form-card').dataset.id || null;
  try {
    await rpc('admin_doc_save', {
      p_id: id,
      p_slug: $('doc-slug').value.trim(),
      p_title: $('doc-title').value.trim(),
      p_subject: $('doc-subject').value.trim() || null,
      p_grade: $('doc-grade').value ? Number($('doc-grade').value) : null,
      p_order: Number($('doc-order').value || 0),
      p_body: body,
      p_status: $('doc-status').value
    });
    $('doc-form-card').hidden = true;
    await loadDocs();
  } catch (e) {
    showErr($('doc-err'), /needs_approval/.test(e.message)
      ? 'مش هينفع ينشر قبل الموافقة. احفظه مسودة، وافق عليه، وبعدين انشر.'
      : e.message);
  }
};

/* ---------------- المنهج: الأسئلة ---------------- */
async function openQuestions(d) {
  S.doc = d;
  $('q-card').hidden = false;
  $('q-doc-name').textContent = d.title;
  $('q-form').hidden = true;
  $('q-list').textContent = 'بحمّل...';
  try {
    const qs = await rpc('admin_questions_list', { p_doc_id: d.id });
    renderTable($('q-list'), [
      { label: 'السؤال', render: q => q.prompt },
      { label: 'الصعوبة', render: q => {
          const sel = el('select');
          [['', '— بدون —'], ['سهل', 'سهل'], ['متوسط', 'متوسط'], ['صعب', 'صعب']].forEach(([v, lbl]) => {
            const o = el('option', null, lbl); o.value = v; if ((q.level || '') === v) o.selected = true; sel.appendChild(o);
          });
          sel.onchange = async () => {
            try { await rpc('admin_question_set_level', { p_id: q.id, p_level: sel.value || null }); q.level = sel.value; }
            catch (e) { appErr(e); }
          };
          return sel;
        } },
      { label: 'الترتيب', render: q => String(q.order_index) },
      { label: 'الحالة', render: q => q.status === 'published' ? pill('منشور', 'ok') : pill('مسودة', 'gray') },
      { label: 'المراجعة', render: q => q.review_state === 'approved' ? pill('موافق عليه', 'ok') : q.review_state === 'rejected' ? pill('مرفوض', 'bad') : pill('مستني', 'gray') },
      { label: 'أوامر', cls: 'acts', render: q => {
          const wrap = el('div', 'acts');
          wrap.appendChild(btn('تعديل', 'sec', () => openQForm(q)));
          wrap.appendChild(btn(q.review_state === 'approved' ? 'إلغاء الموافقة' : 'موافقة', 'sec',
            () => review('question', q.id, q.review_state === 'approved' ? 'pending' : 'approved')));
          wrap.appendChild(btn(q.status === 'published' ? 'إلغاء النشر' : 'نشر', '', () => publish('question', q.id, q.status !== 'published')));
          wrap.appendChild(btn('حذف', 'danger', async () => {
            if (!confirm('متأكد؟ السؤال هيتشال من اللوحة واللعبة (بس هيفضل في القاعدة).')) return;
            try { await rpc('admin_soft_delete', { p_kind: 'question', p_id: q.id }); await openQuestions(S.doc); } catch (e) { appErr(e); }
          }));
          return wrap;
        } }
    ], qs, 'مفيش أسئلة لسه.');
    $('q-card').scrollIntoView({ behavior: 'smooth', block: 'start' });
  } catch (e) { $('q-list').textContent = ''; appErr(e); }
}

function openQForm(q) {
  S.q = q || null;
  $('q-form').hidden = false;
  $('q-form-title').textContent = q ? 'تعديل سؤال' : 'سؤال جديد';
  $('q-prompt').value = q ? q.prompt : '';
  $('q-choices').value = q && Array.isArray(q.choices) ? q.choices.join('\n') : '';
  $('q-answer').value = q && q.answer_index != null ? Number(q.answer_index) + 1 : 1;
  $('q-order').value = q ? q.order_index : 0;
  $('q-level').value = q && q.level ? q.level : '';
  $('q-exp').value = q ? (q.explanation || '') : '';
  showErr($('q-err'), '');
  $('q-form').scrollIntoView({ behavior: 'smooth', block: 'start' });
}
$('q-new').onclick = () => openQForm(null);
$('q-cancel').onclick = () => { $('q-form').hidden = true; };
$('q-save').onclick = async () => {
  showErr($('q-err'), '');
  const choices = $('q-choices').value.split('\n').map(s => s.trim()).filter(Boolean);
  if (!choices.length) { showErr($('q-err'), 'اكتب اختيار واحد على الأقل.'); return; }
  try {
    await rpc('admin_question_save', {
      p_id: S.q ? S.q.id : null,
      p_doc_id: S.doc.id,
      p_order: Number($('q-order').value || 0),
      p_prompt: $('q-prompt').value.trim(),
      p_choices: choices,
      p_answer: Math.max(0, Number($('q-answer').value || 1) - 1),
      p_explanation: $('q-exp').value.trim() || null,
      p_level: $('q-level').value || null,
      p_status: 'draft'
    });
    $('q-form').hidden = true;
    await openQuestions(S.doc);
  } catch (e) { showErr($('q-err'), e.message); }
};

/* ---------------- المدارس والمعلمين ---------------- */
async function loadSchools() {
  try {
    const rows = await rpc('admin_schools_list');
    const sel = $('t-school');
    sel.innerHTML = '<option value="">— بدون —</option>';
    (rows || []).forEach(s => { const o = el('option', null, s.name); o.value = s.id; sel.appendChild(o); });
    renderTable($('school-list'), [
      { label: 'المدرسة', render: s => s.name },
      { label: 'الحالة', render: s => s.archived ? pill('مؤرشفة', 'gray') : pill('شغالة', 'ok') },
      { label: 'أوامر', cls: 'acts', render: s => {
          const wrap = el('div', 'acts');
          wrap.appendChild(btn(s.archived ? 'تفعيل' : 'أرشفة', 'sec', async () => {
            try { await rpc('admin_school_save', { p_id: s.id, p_name: null, p_archived: !s.archived }); await loadSchools(); } catch (e) { appErr(e); }
          }));
          wrap.appendChild(btn('حذف', 'danger', async () => {
            if (!confirm('متأكد؟ المدرسة هتتشال من اللوحة (وهتفضل في القاعدة).')) return;
            try { await rpc('admin_soft_delete', { p_kind: 'school', p_id: s.id }); await loadSchools(); } catch (e) { appErr(e); }
          }));
          return wrap;
        } }
    ], rows, 'مفيش مدارس لسه.');
  } catch (e) { appErr(e); }
}
$('school-add').onclick = async () => {
  const name = $('school-name').value.trim();
  if (!name) return;
  try { await rpc('admin_school_save', { p_id: null, p_name: name, p_archived: false }); $('school-name').value = ''; await loadSchools(); }
  catch (e) { appErr(e); }
};
$('school-refresh').onclick = () => loadSchools();

const UID_ALPHA = '23456789ABCDEFGHJKMNPQRSTUVWXYZ';
function randCode(n) {
  const b = new Uint8Array(n);
  window.crypto.getRandomValues(b);
  let s = '';
  for (let i = 0; i < n; i++) s += UID_ALPHA[b[i] % UID_ALPHA.length];
  return s;
}
function genUid() { return 'TCH-' + randCode(5); }
function genPass() { return randCode(8); }
function showTeacherResult(title, lines) {
  const out = $('t-out');
  out.hidden = false; out.innerHTML = '';
  out.appendChild(el('div', 'h2', title));
  lines.forEach(l => out.appendChild(el('div', 'mono', l)));
  const cp = el('button', 'btn sec sm', 'انسخ');
  cp.onclick = () => { try { navigator.clipboard.writeText(lines.join('\n')); cp.textContent = 'اتنسخ'; } catch (e) {} };
  out.appendChild(cp);
  out.appendChild(el('div', 'hint', 'سلّمهم للمعلم — كلمة السر مش هتتعرض تاني بعد ما تقفل الصفحة.'));
}

async function loadTeachers() {
  try {
    const rows = await rpc('admin_teachers_list');
    renderTable($('t-list'), [
      { label: 'الكود', cls: 'mono', render: r => r.uid || '—' },
      { label: 'الاسم', render: r => r.full_name || '—' },
      { label: 'المدرسة', render: r => r.school_name || '—' },
      { label: 'الحالة', render: r => r.disabled ? pill('معطّل', 'bad') : pill('مفعّل', 'ok') },
      { label: 'أوامر', cls: 'acts', render: r => {
          const wrap = el('div', 'acts');
          wrap.appendChild(btn('جدّد الـUID', 'sec', async () => {
            if (!confirm('تجديد كود ' + (r.uid || '') + '؟ الكود القديم هيبقى مش شغال.')) return;
            showErr($('t-err'), '');
            try {
              const res = await apiCall('/admin/teacher-rotate', { user_id: r.user_id });
              showTeacherResult('اتجدّد كود المعلم', ['الكود الجديد: ' + res.uid]);
              await loadTeachers();
            } catch (e) { showErr($('t-err'), apiErr(e.message)); }
          }));
          wrap.appendChild(btn('كلمة سر جديدة', 'sec', async () => {
            if (!confirm('تولّد كلمة سر جديدة لـ' + (r.full_name || r.uid || 'المعلم') + '؟')) return;
            showErr($('t-err'), '');
            try {
              const res = await apiCall('/admin/teacher-password', { user_id: r.user_id });
              showTeacherResult('كلمة سر جديدة', ['الكود: ' + (r.uid || '—'), 'كلمة السر: ' + res.password]);
            } catch (e) { showErr($('t-err'), apiErr(e.message)); }
          }));
          wrap.appendChild(btn(r.disabled ? 'تفعيل' : 'تعطيل', 'sec', async () => {
            try {
              await rpc('admin_teacher_save', { p_user_id: r.user_id, p_school_id: r.school_id || null, p_full_name: r.full_name || null, p_disabled: !r.disabled });
              await loadTeachers();
            } catch (e) { appErr(e); }
          }));
          wrap.appendChild(btn('حذف', 'danger', async () => {
            if (!confirm('متأكد؟ المعلم هيتشال من اللوحة ومش هيعرف يدخل (وهيفضل في القاعدة).')) return;
            try { await rpc('admin_soft_delete', { p_kind: 'teacher', p_id: r.user_id }); await loadTeachers(); } catch (e) { appErr(e); }
          }));
          return wrap;
        } }
    ], rows, 'مفيش معلمين مسجلين لسه.');
  } catch (e) { appErr(e); }
}
$('t-gen').onclick = () => { $('t-uid').value = genUid(); };
$('t-genpass').onclick = () => { $('t-pass').value = genPass(); };
$('t-save').onclick = async () => {
  showErr($('t-err'), '');
  const name = $('t-name').value.trim();
  if (!name) { showErr($('t-err'), 'اكتب اسم المعلم.'); return; }
  const b = $('t-save'); b.disabled = true; b.textContent = 'بنضيف...';
  try {
    const res = await apiCall('/admin/teacher-create', {
      full_name: name,
      school_id: $('t-school').value || null,
      uid: $('t-uid').value.trim().toUpperCase() || null,
      password: $('t-pass').value.trim() || null
    });
    $('t-uid').value = res.uid;
    $('t-pass').value = res.password;
    showTeacherResult('تمت إضافة المعلم', ['الكود: ' + res.uid, 'كلمة السر: ' + res.password]);
    $('t-name').value = '';
    await loadTeachers();
  } catch (e) { showErr($('t-err'), apiErr(e.message)); }
  finally { b.disabled = false; b.textContent = 'إضافة المعلم'; }
};

/* ---------------- الطلبة ---------------- */
async function loadStudents() {
  try {
    const rows = await rpc('admin_students_list', { p_limit: 300 });
    renderTable($('st-list'), [
      { label: 'الطالب', render: s => s.display_name },
      { label: 'الفصل', render: s => (s.class_name || '—') + (s.class_code ? ' · ' + s.class_code : '') },
      { label: 'المعلم', render: s => s.teacher_name || '—' },
      { label: 'محاولات', render: s => String(s.attempts || 0) },
      { label: 'دقة', render: s => {
          const t = Number(s.attempts || 0), c = Number(s.correct || 0);
          const pct = t ? Math.round(100 * c / t) : 0;
          const wrap = el('div', 'row');
          wrap.appendChild(el('span', 'pill ' + (pct >= 70 ? 'ok' : pct < 40 ? 'bad' : ''), pct + '%'));
          const bar = el('div', 'bar'); const i = el('i'); i.style.width = pct + '%'; bar.appendChild(i);
          wrap.appendChild(bar);
          return wrap;
        } },
      { label: 'إتقان', render: s => String(s.mastered || 0) },
      { label: 'آخر نشاط', render: s => fmtDate(s.last_seen) }
    ], rows, 'مفيش طلبة لسه.');
  } catch (e) { appErr(e); }
}
$('st-refresh').onclick = () => loadStudents();

/* ---------------- الفصول ---------------- */
async function loadClasses() {
  try {
    const rows = await rpc('admin_classes_list');
    renderTable($('cl-list'), [
      { label: 'الكود', cls: 'mono', render: c => c.code },
      { label: 'الفصل', render: c => c.name },
      { label: 'المعلم', render: c => c.teacher_name || '—' },
      { label: 'المدرسة', render: c => c.school_name || '—' },
      { label: 'طلبة', render: c => String(c.students || 0) },
      { label: 'محاولات', render: c => String(c.attempts || 0) },
      { label: 'اتعمل', render: c => fmtDate(c.created_at) }
    ], rows, 'مفيش فصول لسه.');
  } catch (e) { appErr(e); }
}
$('cl-refresh').onclick = () => loadClasses();

/* ---------------- الباقات ---------------- */
const SUB_STATUS = { pending: 'مستني موافقة', active: 'مفعّل', expired: 'منتهي', canceled: 'ملغي' };

async function loadPlans() {
  try {
    const subs = await rpc('admin_subscriptions_list');
    const plans = await rpc('plans_list');
    renderTable($('pl-subs'), [
      { label: 'المعلم', render: r => r.teacher_name || '—' },
      { label: 'الكود', cls: 'mono', render: r => r.teacher_uid || '—' },
      { label: 'الباقة', render: r => r.plan_name || '—' },
      { label: 'المبلغ', render: r => (r.amount_egp == null ? '—' : r.amount_egp + ' ج') },
      { label: 'الحالة', render: r => SUB_STATUS[r.status] || r.status },
      { label: 'الطلبة', render: r => String(r.students == null ? 0 : r.students) + (r.max_students == null ? '' : ' / ' + r.max_students) },
      { label: 'ينتهي', render: r => (r.expires_at ? fmtDate(r.expires_at) : '—') },
      { label: 'اتطلب', render: r => fmtDate(r.created_at) },
      { label: '', render: r => (r.status === 'pending' ? btn('تفعيل', '', () => activateSub(r.subscription_id)) : null) }
    ], subs, 'مفيش طلبات اشتراك لسه.');
    renderPlans(plans);
  } catch (e) { appErr(e); }
}

async function activateSub(id) {
  try {
    await rpc('admin_activate_subscription', { p_sub_id: id });
    await loadPlans();
  } catch (e) { appErr(e); }
}

function renderPlans(plans) {
  const box = $('pl-plans');
  box.innerHTML = '';
  if (!plans || !plans.length) { box.textContent = 'مفيش باقات.'; return; }
  plans.forEach((p) => {
    const row = el('div', 'planedit');
    row.appendChild(el('div', 'planname', p.name));
    const grid = el('div', 'plangrid');
    const mkField = (label, key, type, value) => {
      const w = el('div', 'field');
      w.appendChild(el('label', null, label));
      const i = el('input');
      i.type = type;
      if (type === 'number') { i.dir = 'ltr'; i.inputMode = 'numeric'; }
      if (value != null) i.value = value;
      i.dataset.key = key;
      w.appendChild(i);
      return w;
    };
    grid.appendChild(mkField('الاسم', 'name', 'text', p.name));
    grid.appendChild(mkField('أقصى عدد طلبة (فاضي = بلا حد)', 'max', 'number', p.max_students == null ? '' : p.max_students));
    grid.appendChild(mkField('السعر (ج)', 'price', 'number', p.price_egp));
    grid.appendChild(mkField('المدة (يوم)', 'days', 'number', p.duration_days));
    grid.appendChild(mkField('الترتيب', 'sort', 'number', p.sort));
    const chk = el('label', 'check');
    const cb = el('input');
    cb.type = 'checkbox';
    cb.checked = !!p.active;
    cb.dataset.key = 'active';
    chk.appendChild(cb);
    chk.appendChild(el('span', null, 'متاحة للمعلمين'));
    grid.appendChild(chk);
    row.appendChild(grid);
    const save = btn('حفظ', '', async () => {
      const get = (k) => row.querySelector('[data-key="' + k + '"]');
      const old = save.textContent;
      save.disabled = true;
      save.textContent = 'بنحفظ...';
      try {
        await rpc('admin_plan_save', {
          p_id: p.id,
          p_name: (get('name').value || '').trim(),
          p_max: get('max').value === '' ? null : Number(get('max').value),
          p_price: Number(get('price').value || 0),
          p_days: Number(get('days').value || 30),
          p_active: get('active').checked,
          p_sort: Number(get('sort').value || 0)
        });
        save.textContent = 'اتحفظ ✓';
        setTimeout(() => { save.textContent = old; save.disabled = false; }, 1600);
      } catch (e) {
        appErr(e);
        save.textContent = old;
        save.disabled = false;
      }
    });
    row.appendChild(save);
    box.appendChild(row);
  });
}
$('pl-refresh').onclick = () => loadPlans();

/* ---------------- الإحصاءات ---------------- */
async function loadStats() {
  try {
    const s = await rpc('admin_stats');
    const box = $('st-cards'); box.innerHTML = '';
    [
      ['محاولات', s.attempts],
      ['متوسط الدقة', s.accuracy == null ? '—' : s.accuracy + '%'],
      ['طلبة نشطين (٧ أيام)', s.active_7d],
      ['فصول', s.classes],
      ['وثائق', s.docs],
      ['أسئلة', s.questions]
    ].forEach(([k, v]) => {
      const c = el('div', 'stat');
      c.appendChild(el('div', 'k', k));
      c.appendChild(el('div', 'v', String(v == null ? '—' : v)));
      box.appendChild(c);
    });

    const days = s.by_day || [];
    const max = Math.max(1, ...days.map(d => Number(d.n) || 0));
    const chart = $('st-days'); chart.innerHTML = '';
    const legend = $('st-legend'); legend.innerHTML = '';
    days.forEach(d => {
      const bar = el('div', 'd');
      bar.style.height = Math.max(3, Math.round(100 * (Number(d.n) || 0) / max)) + '%';
      bar.title = d.d + ': ' + d.n;
      const lbl = el('span', null, d.d.slice(5));
      bar.appendChild(lbl);
      chart.appendChild(bar);
    });
    legend.appendChild(el('span', null, 'أقصى يوم: ' + max + ' محاولة'));

    renderTable($('st-hard'), [
      { label: 'الوثيقة', render: w => (w.title || w.slug || '—') },
      { label: 'السؤال', render: w => w.q_text || w.question_id || '—' },
      { label: 'محاولات', render: w => String(w.tries) },
      { label: 'صح', render: w => pill(w.pct + '%', w.pct < 50 ? 'bad' : w.pct >= 80 ? 'ok' : '') }
    ], s.hardest || [], 'مفيش بيانات كفاية لسه (محتاج ٣ محاولات على الأقل لكل سؤال).');

    renderTable($('st-classes'), [
      { label: 'الفصل', render: c => c.name },
      { label: 'الكود', cls: 'mono', render: c => c.code },
      { label: 'طلبة', render: c => String(c.students) },
      { label: 'محاولات', render: c => String(c.attempts) }
    ], s.top_classes || [], 'مفيش فصول فيها نشاط لسه.');
  } catch (e) { appErr(e); }
}

/* ---------------- الوحوش ---------------- */
const MODE_TEXT = {
  lie: 'كذبة قبل السؤال', doubt: 'اختيارات متقاربة', rush: 'زرار استعجال',
  noise: 'تشويش على الشاشة', envy: 'مقارنة بغيره', pride: 'غرور بعد الصح'
};

function fillMonsterForm(m) {
  $('m-list').dataset.id = m ? m.id : '';
  $('m-level').value = m ? m.level : 1;
  $('m-attr').value = m ? (m.attribute || '') : '';
  $('m-mode').value = m && m.mode ? m.mode : 'lie';
  $('m-power').value = m ? m.power : 10;
  $('m-gold').value = m && m.settings && m.settings.gold != null ? m.settings.gold : 0;
  $('m-enabled').value = m ? String(m.enabled) : 'false';
  $('m-slug').value = m ? m.slug : '';
  $('m-notes').value = m ? (m.notes || '') : '';
  showErr($('m-err'), '');
}

async function loadMonsters() {
  try {
    const rows = await rpc('admin_monsters_list');
    renderTable($('m-list'), [
      { label: 'الاسم', render: m => m.name },
      { label: 'الصفة (داخلية)', render: m => {
          const w = el('span', 'pill gray', m.attribute || '—');
          return w;
        } },
      { label: 'التأثير', render: m => MODE_TEXT[m.mode] || (m.mode || '—') },
      { label: 'القوة', render: m => String(m.power) },
      { label: 'الذهب', render: m => String((m.settings && m.settings.gold) != null ? m.settings.gold : 0) },
      { label: 'الحالة', render: m => m.enabled ? pill('شغال', 'ok') : pill('مقفول', 'gray') },
      { label: 'أوامر', cls: 'acts', render: m => {
          const wrap = el('div', 'acts');
          wrap.appendChild(btn('تعديل', 'sec', () => fillMonsterForm(m)));
          wrap.appendChild(btn(m.enabled ? 'إيقاف' : 'تشغيل', 'sec', async () => {
            try {
              await rpc('admin_monster_save', { p_id: m.id, p_enabled: !m.enabled, p_level: m.level });
              await loadMonsters();
            } catch (e) { appErr(e); }
          }));
          wrap.appendChild(btn('حذف', 'danger', async () => {
            if (!confirm('متأكد؟ الوحش هيتشال من اللوحة واللعبة (وهيفضل في القاعدة).')) return;
            try { await rpc('admin_soft_delete', { p_kind: 'monster', p_id: m.id }); await loadMonsters(); } catch (e) { appErr(e); }
          }));
          return wrap;
        } }
    ], rows, 'مفيش وحوش لسه.');
  } catch (e) { appErr(e); }
}
$('m-refresh').onclick = () => loadMonsters();
$('m-new').onclick = () => fillMonsterForm(null);
$('m-save').onclick = async () => {
  showErr($('m-err'), '');
  const slug = $('m-slug').value.trim();
  if (!slug) { showErr($('m-err'), 'اكتب الـslug (إنجليزي).'); return; }
  try {
    await rpc('admin_monster_save', {
      p_id: $('m-list').dataset.id || null,
      p_slug: slug,
      p_level: Number($('m-level').value || 1),
      p_enabled: $('m-enabled').value === 'true',
      p_power: Number($('m-power').value || 1),
      p_attribute: $('m-attr').value.trim() || null,
      p_mode: $('m-mode').value || null,
      p_gold: $('m-gold').value === '' ? null : Number($('m-gold').value),
      p_notes: $('m-notes').value.trim() || null
    });
    fillMonsterForm(null);
    await loadMonsters();
    showErr($('m-err'), '');
  } catch (e) { showErr($('m-err'), e.message); }
};

/* ---------------- الإقلاع ---------------- */
(async function boot() {
  const saved = loadCfg();
  S.cfg = (saved && saved.projectUrl && saved.anonKey) ? saved : DEFAULT_CFG;
  saveCfg(S.cfg);
  await initSupabase();
})();
