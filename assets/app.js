import { CFG } from './config.js';

/* =====================================================================
   مدينة العلم — لوحة موحّدة (أدمن + معلم) في صفحة واحدة
   الصلاحيات كلها على السيرفر (admin_guard / auth.uid)؛ الواجهة بتعرض بس.
   ===================================================================== */

const S = {
  sb: null,
  session: null,
  who: null,          // نتيجة whoami
  role: null,         // 'admin' | 'teacher'
  screen: null,
  cache: {}
};

const $ = (id) => document.getElementById(id);
const el = (tag, cls, text) => { const n = document.createElement(tag); if (cls) n.className = cls; if (text != null) n.textContent = text; return n; };

function showErr(node, msg) { if (!node) return; node.textContent = msg || ''; node.hidden = !msg; }
function errText(e) { return (e && (e.message || e.error_description)) || String(e); }

function toast(msg, bad) {
  const t = $('toast');
  t.textContent = msg;
  t.className = 'toast on' + (bad ? ' bad' : '');
  clearTimeout(toast._t);
  toast._t = setTimeout(() => { t.className = 'toast'; }, 2800);
}

function fmtDate(v) {
  if (!v) return '—';
  try { return new Date(v).toLocaleString('ar-EG', { day: 'numeric', month: 'short', hour: '2-digit', minute: '2-digit' }); }
  catch (e) { return String(v); }
}
function fmtDay(v) {
  if (!v) return '—';
  try { return new Date(v).toLocaleDateString('ar-EG', { day: 'numeric', month: 'short', year: 'numeric' }); }
  catch (e) { return String(v); }
}
function num(v) { return v == null ? 0 : Number(v); }

async function rpc(name, args) {
  const { data, error } = await S.sb.rpc(name, args || {});
  if (error) throw new Error(error.message || String(error));
  return data;
}

/* ------------------------------ جداول ------------------------------ */
function table(box, cols, rows, emptyText) {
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

function pill(text, kind) { return el('span', 'pill' + (kind ? ' ' + kind : ''), text); }
function btn(label, cls, onclick) { const b = el('button', 'btn ' + (cls || 'sec') + ' sm', label); b.onclick = onclick; return b; }
function card(title, extra) {
  const c = el('div', 'card');
  if (title) {
    const row = el('div', 'row'); row.style.justifyContent = 'space-between';
    row.appendChild(el('h2', 'h2', title));
    if (extra) row.appendChild(extra);
    c.appendChild(row);
  }
  return c;
}
function statBox(k, v, s) {
  const c = el('div', 'stat');
  c.appendChild(el('div', 'k', k));
  c.appendChild(el('div', 'v', String(v == null ? 0 : v)));
  if (s) c.appendChild(el('div', 's', s));
  return c;
}

/* ------------------------------ نوافذ ------------------------------ */
function closeModal() { $('modal-root').innerHTML = ''; }
function modal(title, buildBody) {
  const root = $('modal-root'); root.innerHTML = '';
  const back = el('div', 'modal-back');
  const box = el('div', 'modal');
  const head = el('div', 'mhead');
  head.appendChild(el('h3', null, title));
  const x = el('button', 'xbtn', '×');
  x.setAttribute('aria-label', 'إغلاق');
  x.addEventListener('click', closeModal);
  head.appendChild(x);
  box.appendChild(head);
  const body = el('div');
  box.appendChild(body);
  buildBody(body);
  back.appendChild(box);
  back.addEventListener('click', (e) => { if (e.target === back) closeModal(); });
  root.appendChild(back);
  return { body, close: closeModal };
}

/* ------------------------------ التنقل ------------------------------ */
const ADMIN_NAV = [
  ['overview', 'نظرة عامة'],
  ['students', 'الطلاب'],
  ['classes', 'الفصول'],
  ['docs', 'المنهج'],
  ['books', 'الكتب'],
  ['teachers', 'المعلمون والمدارس'],
  ['plans', 'الباقات'],
  ['stats', 'الإحصائيات'],
  ['monsters', 'الوحوش']
];
const TEACHER_NAV = [
  ['t-home', 'نظرة عامة'],
  ['t-classes', 'فصولي'],
  ['t-students', 'طلابي'],
  ['t-plan', 'الباقة']
];

function navItems() { return S.role === 'admin' ? ADMIN_NAV : TEACHER_NAV; }

function buildNav() {
  const nav = $('nav'); nav.innerHTML = '';
  navItems().forEach(([id, label]) => {
    const b = el('button', id === S.screen ? 'on' : '');
    b.dataset.screen = id;
    b.appendChild(el('span', 'dot'));
    b.appendChild(el('span', null, label));
    b.onclick = () => { $('sidebar').classList.remove('open'); go(id); };
    nav.appendChild(b);
  });
}

const TITLES = {
  overview: 'نظرة عامة', students: 'الطلاب', classes: 'الفصول', docs: 'المنهج',
  books: 'الكتب', teachers: 'المعلمون والمدارس', plans: 'الباقات', stats: 'الإحصائيات',
  monsters: 'الوحوش', 't-home': 'نظرة عامة', 't-classes': 'فصولي', 't-students': 'طلابي', 't-plan': 'الباقة'
};

async function go(screen) {
  S.screen = screen;
  showErr($('err-app'), '');
  $('screen-title').textContent = TITLES[screen] || '';
  document.querySelectorAll('#nav button').forEach(b => b.classList.toggle('on', b.dataset.screen === screen));
  const host = $('screen'); host.innerHTML = '<div class="loading"><span class="spin"></span> بحمّل...</div>';
  try {
    const fn = SCREENS[screen];
    if (!fn) throw new Error('screen_not_found');
    await fn(host);
  } catch (e) {
    host.innerHTML = '';
    showErr($('err-app'), errText(e));
  }
}

/* ============================== شاشات الأدمن ============================== */
const SCREENS = {};

SCREENS.overview = async (host) => {
  const o = await rpc('admin_overview');
  host.innerHTML = '';
  const grid = el('div', 'stat-grid');
  [['وثائق منشورة', o.docs_published], ['مستنية مراجعة (وثائق)', o.docs_pending],
   ['مستنية مراجعة (أسئلة)', o.questions_pending], ['معلمين', o.teachers],
   ['فصول', o.classes], ['طلبة', o.students], ['محاولات', o.attempts], ['مدارس', o.schools]]
    .forEach(([k, v]) => grid.appendChild(statBox(k, v)));
  host.appendChild(grid);
  const c = card('أصعب الأسئلة');
  const box = el('div'); c.appendChild(box);
  const weak = o.weakest || [];
  table(box, [
    { label: 'الوثيقة', cls: 'mono', render: w => w.doc_id || '—' },
    { label: 'السؤال', cls: 'mono', render: w => w.question_id || '—' },
    { label: 'محاولات', render: w => String(num(w.attempts)) },
    { label: 'خطأ %', render: w => (w.wrong_pct == null ? '—' : w.wrong_pct + '%') }
  ], weak, 'مفيش بيانات كفاية لسه.');
  host.appendChild(c);
};

SCREENS.students = async (host) => {
  const rows = await rpc('admin_students_list');
  host.innerHTML = '';
  const c = card('الطلاب', btn('تحديث', 'sec', () => go('students')));
  const box = el('div'); box.style.marginTop = '6px'; c.appendChild(box);
  table(box, [
    { label: 'الطالب', render: r => r.display_name },
    { label: 'الفصل', render: r => r.class_name || '—' },
    { label: 'كود الفصل', cls: 'mono', render: r => r.class_code || '—' },
    { label: 'المعلم', render: r => r.teacher_name || '—' },
    { label: 'محاولات', render: r => String(num(r.attempts)) },
    { label: 'دقة', render: r => (r.attempts ? Math.round(100 * num(r.correct) / num(r.attempts)) + '%' : '—') },
    { label: 'آخر ظهور', render: r => fmtDate(r.last_seen) }
  ], rows, 'مفيش طلبة لسه.');
  host.appendChild(c);
};

SCREENS.classes = async (host) => {
  const rows = await rpc('admin_classes_list');
  host.innerHTML = '';
  const c = card('الفصول', btn('تحديث', 'sec', () => go('classes')));
  const box = el('div'); box.style.marginTop = '6px'; c.appendChild(box);
  table(box, [
    { label: 'الكود', cls: 'mono', render: r => r.code },
    { label: 'الفصل', render: r => r.name },
    { label: 'المعلم', render: r => r.teacher_name || '—' },
    { label: 'المدرسة', render: r => r.school_name || '—' },
    { label: 'طلبة', render: r => String(num(r.students)) },
    { label: 'محاولات', render: r => String(num(r.attempts)) },
    { label: 'اتعمل', render: r => fmtDate(r.created_at) }
  ], rows, 'مفيش فصول لسه.');
  host.appendChild(c);
};

SCREENS.docs = async (host) => {
  const docs = await rpc('admin_docs_list');
  host.innerHTML = '';
  const c = card('وثائق المنهج', btn('تحديث', 'sec', () => go('docs')));
  const box = el('div'); box.style.marginTop = '6px'; c.appendChild(box);
  const statusPill = (d) => d.status === 'published' ? pill('منشور', 'ok') : pill('مسودة', 'warn');
  const reviewPill = (d) => d.review_state === 'approved' ? pill('موافق عليه', 'ok')
    : (d.review_state === 'rejected' ? pill('مرفوض', 'bad') : pill('مستني', 'warn'));
  table(box, [
    { label: 'العنوان', render: d => d.title },
    { label: 'slug', cls: 'mono', render: d => d.slug },
    { label: 'الحالة', render: statusPill },
    { label: 'المراجعة', render: reviewPill },
    { label: 'أوامر', cls: 'acts', render: d => {
        const w = el('div', 'acts');
        w.appendChild(btn(d.status === 'published' ? 'إلغاء النشر' : 'نشر', 'sec', async () => {
          try { await rpc('admin_publish', { p_kind: 'doc', p_id: d.id, p_on: d.status !== 'published' }); await go('docs'); }
          catch (e) { showErr($('err-app'), errText(e)); }
        }));
        w.appendChild(btn(d.review_state === 'approved' ? 'إلغاء الموافقة' : 'موافقة', 'sec', async () => {
          try {
            await rpc('admin_review', { p_kind: 'doc', p_id: d.id, p_state: d.review_state === 'approved' ? 'pending' : 'approved' });
            await go('docs');
          } catch (e) { showErr($('err-app'), errText(e)); }
        }));
        return w;
      } }
  ], docs, 'مفيش وثائق.');
  host.appendChild(c);
};

SCREENS.books = async (host) => {
  const tabs = await rpc('admin_curriculum');
  host.innerHTML = '';
  const totalBooks = (tabs || []).reduce((n, t) => n + (t.books || []).length, 0);
  const totalLinks = (tabs || []).reduce((n, t) => n + (t.books || []).reduce((m, b) => m + (b.docs || []).length, 0), 0);
  const top = el('div', 'stat-grid');
  top.appendChild(statBox('تبويبات', (tabs || []).length));
  top.appendChild(statBox('كتب', totalBooks));
  top.appendChild(statBox('روابط', totalLinks));
  host.appendChild(top);
  (tabs || []).forEach(t => {
    const c = card(t.name + (t.sub ? ' — ' + t.sub : ''), pill(String((t.books || []).length) + ' كتاب', t.active ? 'ok' : 'bad'));
    const box = el('div'); box.style.marginTop = '6px'; c.appendChild(box);
    table(box, [
      { label: 'الكتاب', render: b => b.name },
      { label: 'الوصف', render: b => b.sub || '—' },
      { label: 'الوثائق', render: b => {
          const docs = b.docs || [];
          if (!docs.length) return '—';
          const wrap = el('div', 'row');
          docs.forEach(d => wrap.appendChild(pill(d.title || d.slug, d.exists ? 'ok' : 'bad')));
          return wrap;
        } }
    ], t.books || [], 'مفيش كتب في التبويب ده.');
    host.appendChild(c);
  });
};

SCREENS.teachers = async (host) => {
  const rows = await rpc('admin_teachers_list');
  host.innerHTML = '';
  const c = card('المعلمون', btn('تحديث', 'sec', () => go('teachers')));
  const box = el('div'); box.style.marginTop = '6px'; c.appendChild(box);
  table(box, [
    { label: 'الكود', cls: 'mono', render: r => r.uid || '—' },
    { label: 'الاسم', render: r => r.full_name || '—' },
    { label: 'المدرسة', render: r => r.school_name || '—' },
    { label: 'الحالة', render: r => r.disabled ? pill('معطّل', 'bad') : pill('مفعّل', 'ok') }
  ], rows, 'مفيش معلمين.');
  host.appendChild(c);
};

SCREENS.plans = async (host) => {
  const subs = await rpc('admin_subscriptions_list');
  const plans = await rpc('plans_list');
  host.innerHTML = '';
  const STATUS = { pending: 'مستني موافقة', active: 'مفعّل', expired: 'منتهي', canceled: 'ملغي' };
  const c1 = card('طلبات الاشتراك', btn('تحديث', 'sec', () => go('plans')));
  const b1 = el('div'); b1.style.marginTop = '6px'; c1.appendChild(b1);
  table(b1, [
    { label: 'المعلم', render: r => r.teacher_name || '—' },
    { label: 'الباقة', render: r => r.plan_name || '—' },
    { label: 'المبلغ', render: r => (r.amount_egp == null ? '—' : r.amount_egp + ' ج') },
    { label: 'الحالة', render: r => STATUS[r.status] || r.status },
    { label: 'ينتهي', render: r => (r.expires_at ? fmtDay(r.expires_at) : '—') },
    { label: '', render: r => r.status === 'pending' ? btn('تفعيل', '', async () => {
        try { await rpc('admin_activate_subscription', { p_sub_id: r.subscription_id }); toast('اتفعّلت'); await go('plans'); }
        catch (e) { showErr($('err-app'), errText(e)); }
      }) : null }
  ], subs, 'مفيش طلبات لسه.');
  host.appendChild(c1);

  const c2 = card('الباقات');
  const b2 = el('div'); b2.style.marginTop = '6px'; c2.appendChild(b2);
  (plans || []).forEach(p => {
    const row = el('div', 'planedit');
    row.appendChild(el('div', 'planname', p.name));
    const grid = el('div', 'plangrid');
    const mk = (label, key, type, value) => {
      const w = el('div', 'field'); w.appendChild(el('label', null, label));
      const i = el('input'); i.type = type; if (type === 'number') { i.dir = 'ltr'; i.inputMode = 'numeric'; }
      if (value != null) i.value = value; i.dataset.key = key; w.appendChild(i); return w;
    };
    grid.appendChild(mk('الاسم', 'name', 'text', p.name));
    grid.appendChild(mk('أقصى عدد طلبة (فاضي = بلا حد)', 'max', 'number', p.max_students == null ? '' : p.max_students));
    grid.appendChild(mk('السعر (ج)', 'price', 'number', p.price_egp));
    grid.appendChild(mk('المدة (يوم)', 'days', 'number', p.duration_days));
    row.appendChild(grid);
    row.appendChild(btn('حفظ', '', async (ev) => {
      const g = (k) => row.querySelector('[data-key="' + k + '"]');
      const b = ev.target; b.disabled = true; b.textContent = 'بنحفظ...';
      try {
        await rpc('admin_plan_save', {
          p_id: p.id, p_name: (g('name').value || '').trim(),
          p_max: g('max').value === '' ? null : Number(g('max').value),
          p_price: Number(g('price').value || 0), p_days: Number(g('days').value || 30),
          p_active: true, p_sort: p.sort || 0
        });
        toast('اتحفظت'); b.textContent = 'اتحفظ ✓';
      } catch (e) { showErr($('err-app'), errText(e)); b.textContent = 'حفظ'; }
      b.disabled = false;
    }));
    b2.appendChild(row);
  });
  host.appendChild(c2);
};

SCREENS.stats = async (host) => {
  const s = await rpc('admin_stats');
  host.innerHTML = '';
  const grid = el('div', 'stat-grid');
  [['محاولات', s.attempts], ['متوسط الدقة', s.accuracy == null ? '—' : s.accuracy + '%'],
   ['طلبة نشطين (٧ أيام)', s.active_7d], ['فصول', s.classes], ['وثائق', s.docs], ['أسئلة', s.questions]]
    .forEach(([k, v]) => grid.appendChild(statBox(k, v)));
  host.appendChild(grid);
};

SCREENS.monsters = async (host) => {
  const rows = await rpc('admin_monsters_list');
  host.innerHTML = '';
  const c = card('الوحوش', btn('تحديث', 'sec', () => go('monsters')));
  const box = el('div'); box.style.marginTop = '6px'; c.appendChild(box);
  table(box, [
    { label: 'الاسم', render: m => m.name },
    { label: 'المستوى', render: m => String(num(m.level)) },
    { label: 'الصفة (داخلية)', render: m => pill(m.attribute || '—') },
    { label: 'القوة', render: m => String(num(m.power)) },
    { label: 'الحالة', render: m => m.enabled ? pill('مفعّل', 'ok') : pill('مقفول', 'bad') }
  ], rows, 'مفيش وحوش.');
  host.appendChild(c);
};

/* ============================== شاشات المعلم ============================== */
function planLimitText(p) {
  if (!p || p.max_students == null) return 'من غير حد';
  return 'لحد ' + p.max_students + ' طالب';
}

async function myPlanCard(host) {
  const my = await rpc('teacher_my_plan');
  const c = card('الباقة');
  const box = el('div', 'planbox');
  const plan = my && my.plan;
  const max = plan && plan.max_students != null ? plan.max_students : null;
  const used = num(my && my.students);
  box.appendChild(el('div', 'planname', plan ? plan.name : 'مفيش باقة مفعّلة'));
  if (plan) {
    box.appendChild(el('div', 'plansub', planLimitText(plan) + ' · باقي ' + num(my.days_left) + ' يوم'));
    if (my.expires_at) box.appendChild(el('div', 'plansub', 'بتنتهي: ' + fmtDay(my.expires_at)));
  }
  box.appendChild(el('div', 'plansub', 'عندك ' + used + ' طالب' + (max != null ? ' من ' + max : '')));
  if (max != null) {
    const m = el('div', 'meter' + (used > max ? ' over' : ''));
    const i = el('i'); i.style.width = Math.min(100, Math.round(100 * used / Math.max(1, max))) + '%';
    m.appendChild(i); box.appendChild(m);
    if (used > max) box.appendChild(el('div', 'warnbox', 'عدد الطلبة عدّى حد الباقة. اطلب ترقية عشان تسجّل طلبة جداد.'));
  }
  if (my && my.pending) box.appendChild(el('div', 'plansub', 'فيه طلب مستني موافقة الإدارة.'));
  c.appendChild(box);
  host.appendChild(c);
  return my;
}

SCREENS['t-home'] = async (host) => {
  host.innerHTML = '';
  const my = await myPlanCard(host);
  const cls = await rpc('list_classes');
  const grid = el('div', 'stat-grid');
  grid.appendChild(statBox('فصولي', (cls || []).length));
  grid.appendChild(statBox('طلابي', num(my && my.students)));
  grid.appendChild(statBox('مستويات متقنة', '—'));
  host.appendChild(grid);
};

SCREENS['t-classes'] = async (host) => {
  const rows = await rpc('list_classes');
  host.innerHTML = '';
  const add = btn('فصل جديد', '', async () => {
    modal('فصل جديد', (body) => {
      const f = el('div', 'field');
      f.appendChild(el('label', null, 'اسم الفصل'));
      const i = el('input'); i.type = 'text'; i.placeholder = 'مثال: ٢/٣ علوم'; f.appendChild(i);
      body.appendChild(f);
      const go2 = btn('إنشاء', '', async () => {
        try {
          const res = await rpc('create_class', { p_name: (i.value || '').trim() });
          closeModal();
          toast('اتعمل الفصل · الكود ' + (res && res.code ? res.code : ''));
          await go('t-classes');
        } catch (e) { showErr($('err-app'), errText(e)); }
      });
      body.appendChild(go2);
    });
  });
  const c = card('فصولي', add);
  const box = el('div'); box.style.marginTop = '6px'; c.appendChild(box);
  table(box, [
    { label: 'الكود', cls: 'mono', render: r => r.code },
    { label: 'الفصل', render: r => r.name },
    { label: 'طلبة', render: r => String(num(r.students)) },
    { label: 'آخر نشاط', render: r => fmtDate(r.last_seen) },
    { label: '', render: r => btn('الطلاب', 'sec', () => { S.cache.class = r.class_id; go('t-students'); }) }
  ], rows, 'مفيش فصول لسه — اعمل أول فصل.');
  host.appendChild(c);
};

SCREENS['t-students'] = async (host) => {
  const classes = await rpc('list_classes');
  host.innerHTML = '';
  const bar = el('div', 'row');
  bar.style.marginBottom = '12px';
  const sel = el('select');
  sel.className = 'mono';
  sel.style.padding = '10px';
  (classes || []).forEach(c => {
    const o = el('option', null, c.name + ' · ' + c.code);
    o.value = c.class_id; sel.appendChild(o);
  });
  if (S.cache.class) sel.value = S.cache.class;
  bar.appendChild(sel);
  const addBtn = btn('إضافة طالب', '', async () => {
    const classId = sel.value;
    if (!classId) return;
    modal('إضافة طالب', (body) => {
      const f1 = el('div', 'field'); f1.appendChild(el('label', null, 'اسم الطالب')); const n = el('input'); n.type = 'text'; f1.appendChild(n); body.appendChild(f1);
      const f2 = el('div', 'field'); f2.appendChild(el('label', null, 'رقم الموبايل (اختياري — للاسترجاع)')); const p = el('input'); p.type = 'tel'; p.dir = 'ltr'; f2.appendChild(p); body.appendChild(f2);
      const b = btn('إضافة', '', async () => {
        try {
          const res = await rpc('teacher_create_student', { p_class_id: classId, p_name: (n.value || '').trim(), p_phone: (p.value || '').trim() || null });
          closeModal();
          modal('كود الطالب', (bb) => {
            bb.appendChild(el('p', 'sub', 'اقرأ الكود للطالب دلوقتي — مش هيتعرض تاني.'));
            bb.appendChild(el('div', 'bigcode', res.code));
          });
          await go('t-students');
        } catch (e) { showErr($('err-app'), errText(e)); }
      });
      body.appendChild(b);
    });
  });
  bar.appendChild(addBtn);
  host.appendChild(bar);

  const classId = sel.value;
  sel.onchange = () => { S.cache.class = sel.value; go('t-students'); };
  if (!classId) { host.appendChild(el('div', 'muted', 'اعمل فصل الأول.')); return; }

  const rep = await rpc('class_report', { p_class_id: classId });
  const c = card('مستويات الطلاب');
  const box = el('div'); box.style.marginTop = '6px'; c.appendChild(box);
  table(box, [
    { label: 'الطالب', render: r => r.display_name },
    { label: 'محاولات', render: r => String(num(r.attempts)) },
    { label: 'دقة', render: r => (r.accuracy == null ? '—' : r.accuracy + '%') },
    { label: 'وثائق بدأها', render: r => String(num(r.docs_started)) },
    { label: 'أتقن', render: r => String(num(r.docs_stamped)) },
    { label: 'إتقان %', render: r => (r.mastery_pct == null ? '—' : r.mastery_pct + '%') },
    { label: 'آخر ظهور', render: r => fmtDate(r.last_seen) }
  ], rep, 'مفيش طلبة في الفصل ده.');
  host.appendChild(c);
};

SCREENS['t-plan'] = async (host) => {
  host.innerHTML = '';
  await myPlanCard(host);
  const plans = await rpc('plans_list');
  const my = await rpc('teacher_my_plan');
  const currentId = (my && my.plan && my.plan.id) || null;
  const c = card('الباقات المتاحة');
  const box = el('div', 'planlist'); box.style.marginTop = '6px';
  (plans || []).forEach(p => {
    const row = el('div', 'planrow');
    row.appendChild(el('div', 'planname', p.name));
    row.appendChild(el('div', 'plansub', planLimitText(p) + ' · ' + (p.price_egp ? p.price_egp + ' ج في الشهر' : 'مجانًا')));
    const b = btn(currentId === p.id ? 'باقتك الحالية' : 'اطلب الباقة', '', async () => {
      b.disabled = true;
      try { await rpc('teacher_request_plan', { p_plan_id: p.id }); toast('وصل طلبك للإدارة'); await go('t-plan'); }
      catch (e) { showErr($('err-app'), errText(e)); b.disabled = false; }
    });
    b.disabled = currentId === p.id;
    row.appendChild(b);
    box.appendChild(row);
  });
  c.appendChild(box);
  host.appendChild(c);
};

/* ============================== الإقلاع ============================== */
function show(view) {
  ['view-login', 'view-app'].forEach(v => { $(v).hidden = v !== view; });
}

async function initSupabase() {
  const mod = await import('https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2/+esm');
  S.sb = mod.createClient(CFG.projectUrl, CFG.anonKey, { auth: { persistSession: true } });
  S.sb.auth.onAuthStateChange((_e, session) => { S.session = session; if (session) enterApp(); else show('view-login'); });
  const { data } = await S.sb.auth.getSession();
  S.session = data && data.session;
  if (S.session) await enterApp(); else show('view-login');
}

async function enterApp() {
  show('view-app');
  try {
    S.who = await rpc('whoami');
  } catch (e) {
    showErr($('err-app'), errText(e));
    return;
  }
  S.role = S.who.admin ? 'admin' : 'teacher';
  $('role-badge').textContent = S.role === 'admin' ? 'إدارة' : ('معلم · ' + (S.who.teacher_uid || '—'));
  $('who').textContent = S.who.email || '';
  buildNav();
  const first = S.role === 'admin' ? 'overview' : 't-home';
  await go(S.screen && navItems().some(([id]) => id === S.screen) ? S.screen : first);
}

$('login-form').addEventListener('submit', async (e) => {
  e.preventDefault();
  showErr($('login-err'), '');
  const b = $('btn-login'); b.disabled = true; b.textContent = 'بندخل...';
  try {
    const { error } = await S.sb.auth.signInWithPassword({ email: $('login-email').value.trim(), password: $('login-pass').value });
    if (error) throw error;
  } catch (e) {
    showErr($('login-err'), 'الإيميل أو كلمة السر غلط.');
  }
  b.disabled = false; b.textContent = 'دخول';
});

$('btn-out').onclick = async () => { await S.sb.auth.signOut(); S.session = null; S.screen = null; show('view-login'); };
$('btn-menu').onclick = () => $('sidebar').classList.toggle('open');

initSupabase().catch((e) => { show('view-login'); showErr($('login-err'), 'مش قادر أتصل بالسيرفر: ' + errText(e)); });
