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
  goSeq: 0,
  cache: {}
};

const $ = (id) => document.getElementById(id);
const el = (tag, cls, text) => { const n = document.createElement(tag); if (cls) n.className = cls; if (text != null) n.textContent = text; return n; };

/* قياسات الإقلاع — بنقيس قبل/بعد من غير ما نلمس الشكل */
const PERF = { start: Math.round(performance.now()) };
function mark(name) {
  try { PERF[name] = Math.round(performance.now()); performance.mark('panel:' + name); } catch (e) {}
  window.__PERF = PERF;
}
mark('module');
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

/* جوجل درايف: نقبل أي شكل لينك أو الـID لوحده، ونحوّله لصيغة العرض */
function driveFileId(v) {
  const s = String(v || '').trim();
  if (!s) return '';
  let m = s.match(/\/file\/d\/([-\w]{10,})/);
  if (m) return m[1];
  m = s.match(/[?&]id=([-\w]{10,})/);
  if (m) return m[1];
  if (/^[-\w]{20,}$/.test(s)) return s;
  return '';
}
function drivePreview(id) { return id ? 'https://drive.google.com/file/d/' + id + '/preview' : ''; }

/* ------------------------------ QR ------------------------------ */
function qrSvgTag(text, cellSize, margin) {
  if (typeof qrcode !== 'function') return '';
  const q = qrcode(0, 'M');
  q.addData(String(text));
  q.make();
  const m = margin == null ? 4 : margin;
  let tag = q.createSvgTag({ cellSize: cellSize || 3, margin: m, scalable: true });
  tag = tag.replace('>', '><rect width="100%" height="100%" fill="#ffffff"/>');
  return tag;
}
function qrNode(text, px) {
  try {
    const tag = qrSvgTag(text, 3, 4);
    if (!tag) return null;
    const w = el('span', 'qrbox');
    w.innerHTML = tag;
    const svg = w.querySelector('svg');
    if (svg) { svg.setAttribute('width', (px || 72) + 'px'); svg.setAttribute('height', (px || 72) + 'px'); }
    w.title = 'اضغط لتحميل الـQR';
    w.style.cursor = 'pointer';
    w.onclick = () => downloadQr(text);
    return w;
  } catch (e) { return null; }
}
function downloadQr(code) {
  try {
    const tag = qrSvgTag(code, 10, 4);
    if (!tag) { toast('مكتبة الـQR مش محمّلة', true); return; }
    const blob = new Blob([tag], { type: 'image/svg+xml;charset=utf-8' });
    const url = URL.createObjectURL(blob);
    const a = el('a');
    a.href = url; a.download = 'qr-' + String(code) + '.svg';
    document.body.appendChild(a); a.click(); document.body.removeChild(a);
    setTimeout(() => URL.revokeObjectURL(url), 3000);
    toast('اتحمّل QR · ' + code);
  } catch (e) { toast('مش قادر أحمّل الـQR', true); }
}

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

function input(type, value, placeholder) {
  const i = el('input');
  i.type = type || 'text';
  if (value != null && value !== '') i.value = value;
  if (placeholder) i.placeholder = placeholder;
  if (type === 'number') { i.dir = 'ltr'; i.inputMode = 'numeric'; }
  return i;
}
function textarea(value, rows) {
  const t = el('textarea');
  t.rows = rows || 6;
  t.style.width = '100%';
  t.style.fontFamily = 'inherit';
  t.style.padding = '10px';
  t.style.border = '1px solid var(--line)';
  t.style.borderRadius = '11px';
  if (value) t.value = value;
  return t;
}
function select(options, value, labels) {
  const s = el('select');
  s.style.padding = '10px';
  s.style.border = '1px solid var(--line)';
  s.style.borderRadius = '11px';
  options.forEach((o) => {
    const op = el('option', null, (labels && labels[o]) || o);
    op.value = o;
    if (o === value) op.selected = true;
    s.appendChild(op);
  });
  return s;
}
function field(body, label, node) {
  const w = el('div', 'field');
  w.appendChild(el('label', null, label));
  w.appendChild(node);
  body.appendChild(w);
  return node;
}

function apiUrl(path) {
  const base = String(CFG.apiUrl || (String(CFG.projectUrl).replace(/\/+$/, '') + '/functions/v1/teacher-api')).replace(/\/+$/, '');
  return base + path;
}
async function apiCall(path, payload) {
  const tok = (S.session && S.session.access_token) || '';
  const r = await fetch(apiUrl(path), {
    method: 'POST',
    headers: { 'content-type': 'application/json', apikey: CFG.anonKey, Authorization: 'Bearer ' + tok },
    body: JSON.stringify(payload || {})
  });
  const txt = await r.text();
  let d = {};
  try { d = txt ? JSON.parse(txt) : {}; } catch (e) { d = { error: txt }; }
  if (!r.ok) throw new Error(d.error || ('http ' + r.status));
  return d;
}

/* ------------------------------ نوافذ ------------------------------ */
let __prevFocus = null;
function closeModal() {
  const root = $('modal-root');
  if (!root || !root.innerHTML) return;
  root.innerHTML = '';
  try { if (__prevFocus && document.contains(__prevFocus) && __prevFocus.focus) __prevFocus.focus({ preventScroll: true }); } catch (e) {}
  __prevFocus = null;
}
/* a11y: Escape يقفل النافذة، وTab محبوس جواها */
document.addEventListener('keydown', (e) => {
  const root = $('modal-root');
  const box = root && root.querySelector('.modal');
  if (!box) return;
  if (e.key === 'Escape') { e.preventDefault(); closeModal(); return; }
  if (e.key !== 'Tab') return;
  const sel = 'a[href],button:not([disabled]),input:not([disabled]),select:not([disabled]),textarea:not([disabled]),[tabindex]:not([tabindex="-1"])';
  const f = Array.prototype.filter.call(box.querySelectorAll(sel), (el) => {
    const r = el.getBoundingClientRect();
    return r.width > 0 && r.height > 0;
  });
  if (!f.length) { e.preventDefault(); return; }
  const first = f[0], last = f[f.length - 1], act = document.activeElement;
  if (e.shiftKey) { if (act === first || !box.contains(act)) { e.preventDefault(); try { last.focus(); } catch (x) {} } }
  else { if (act === last || !box.contains(act)) { e.preventDefault(); try { first.focus(); } catch (x) {} } }
}, true);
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
  box.setAttribute('role', 'dialog');
  box.setAttribute('aria-modal', 'true');
  box.setAttribute('aria-label', title || 'نافذة');
  if (!box.hasAttribute('tabindex')) box.setAttribute('tabindex', '-1');
  root.appendChild(back);
  __prevFocus = document.activeElement;
  setTimeout(() => {
    try {
      const sel = 'button:not([disabled]),input:not([disabled]),select:not([disabled]),textarea:not([disabled]),a[href]';
      const f = Array.prototype.filter.call(box.querySelectorAll(sel), (el) => {
        const r = el.getBoundingClientRect();
        return r.width > 0 && r.height > 0;
      });
      (f.length ? f[0] : box).focus({ preventScroll: true });
    } catch (e) {}
  }, 0);
  return { body, close: closeModal };
}

/* ------------------------------ التنقل ------------------------------ */
const ADMIN_NAV = [
  ['overview', 'نظرة عامة'],
  ['students', 'الطلاب'],
  ['classes', 'الفصول'],
  ['plans', 'الباقات'],
  ['settings', 'الإعدادات'],
  ['brand', 'التخصيص'],
  ['week', 'المسابقة'],
  ['t-class', 'وضع الفصل'],
  ['space', 'المساحة'],
  ['docs', 'المنهج'],
  ['codes', 'أكواد المنح'],
  ['books', 'الكتب'],
  ['teachers', 'المعلمون'],
  ['schools', 'المدارس'],
  ['stats', 'الإحصائيات'],
  ['monsters', 'الوحوش'],
  ['farm', 'الأرض والمهام'],
  ['notifs', 'الإشعارات']
];
const TEACHER_NAV = [
  ['t-home', 'نظرة عامة'],
  ['t-classes', 'فصولي'],
  ['t-week', 'المسابقة'],
  ['t-class', 'وضع الفصل'],
  ['t-codes', 'أكواد المنح'],
  ['t-curriculum', 'المنهج'],
  ['t-notifs', 'الإشعارات']
];

function navItems() { return S.role === 'admin' ? ADMIN_NAV : TEACHER_NAV; }

function buildNav() {
  const nav = $('nav'); nav.innerHTML = '';
  navItems().forEach(([id, label]) => {
    const b = el('button', id === S.screen ? 'on' : '');
    b.dataset.screen = id;
    if (id === S.screen) b.setAttribute('aria-current', 'page');
    b.setAttribute('aria-label', label);
    b.appendChild(el('span', 'dot'));
    b.appendChild(el('span', null, label));
    b.onclick = () => { $('sidebar').classList.remove('open'); go(id); };
    nav.appendChild(b);
  });
}

const TITLES = {
  overview: 'نظرة عامة', students: 'الطلاب', classes: 'الفصول', docs: 'المنهج',
  books: 'الكتب', teachers: 'المعلمون', schools: 'المدارس', stats: 'الإحصائيات',
  monsters: 'الوحوش', 't-home': 'نظرة عامة', 't-classes': 'فصولي', 'plans': 'الباقات', 'settings': 'الإعدادات', 'space': 'المساحة', 'brand': 'التخصيص', 'week': 'المسابقة', 't-week': 'المسابقة', 't-class': 'وضع الفصل',
  codes: 'أكواد المنح', 't-codes': 'أكواد المنح',
  't-curriculum': 'المنهج',
  notifs: 'الإشعارات', 't-notifs': 'الإشعارات'
};

/* هيكل عظمي بدل الفراغ: بياخد شكل الشاشة (بطاقات إحصاء + بانل) بنفس التصميم */
function skeleton(host) {
  if (!host) return;
  host.innerHTML = '';
  const g = el('div', 'sk-grid');
  for (let i = 0; i < 4; i++) g.appendChild(el('div', 'sk sk-stat'));
  host.appendChild(g);
  host.appendChild(el('div', 'sk sk-panel'));
  host.appendChild(el('div', 'sk sk-panel short'));
}

async function go(screen) {
  S.screen = screen;
  const seq = ++S.goSeq;
  showErr($('err-app'), '');
  document.body.classList.remove('has-pickbar');
  $('screen-title').textContent = TITLES[screen] || '';
  document.querySelectorAll('#nav button').forEach(b => b.classList.toggle('on', b.dataset.screen === screen));
  const host = $('screen');
  host.innerHTML = '';
  const box = el('div');
  host.appendChild(box);
  skeleton(box);
  try {
    const fn = SCREENS[screen];
    if (!fn) throw new Error('screen_not_found');
    await fn(box);
  } catch (e) {
    if (seq !== S.goSeq) return;
    box.innerHTML = '';
    showErr($('err-app'), errAr(e));
    return;
  }
  if (seq !== S.goSeq) return;
  mark('data:' + screen);
  bellRefresh();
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

SCREENS.plans = async (host) => {
  const [plans, subs] = await Promise.all([rpc('admin_plans_list'), rpc('admin_subscriptions_list')]);
  host.innerHTML = '';

  const head = el('div', 'row');
  head.appendChild(btn('باقة جديدة', '', () => planForm(null)));
  head.appendChild(btn('تحديث', 'sec', () => go('plans')));
  const c = card('الباقات', head);
  const box = el('div'); box.style.marginTop = '6px'; c.appendChild(box);
  table(box, [
    { label: 'الباقة', render: r => {
        const i = input('text', r.name); i.style.minWidth = '120px'; r._name = i; return i;
      } },
    { label: 'السعر (ج)', render: r => {
        const i = input('number', r.price_egp); i.style.width = '80px'; r._price = i; return i;
      } },
    { label: 'أيام', render: r => {
        const i = input('number', r.duration_days); i.style.width = '70px'; r._days = i; return i;
      } },
    { label: 'أقصى طلاب', render: r => {
        const i = input('number', r.max_students == null ? '' : r.max_students); i.style.width = '80px'; r._max = i; return i;
      } },
    { label: 'الترتيب', render: r => {
        const i = input('number', r.sort); i.style.width = '70px'; r._sort = i; return i;
      } },
    { label: 'الحالة', render: r => r.active ? pill('مفعّلة', 'ok') : pill('موقوفة', 'warn') },
    { label: 'مشتركين', render: r => String(num(r.subscribers)) },
    { label: 'أوامر', cls: 'acts', render: r => {
        const w = el('div', 'acts');
        w.appendChild(btn('حفظ', '', async (ev) => {
          const b = ev.target; b.disabled = true;
          try {
            await rpc('admin_plan_save', {
              p_id: r.plan_id,
              p_name: (r._name.value || '').trim(),
              p_max: r._max.value === '' ? null : Number(r._max.value),
              p_price: Number(r._price.value || 0),
              p_days: Number(r._days.value || 30),
              p_active: !!r.active,
              p_sort: Number(r._sort.value || 0)
            });
            toast('اتحفظت «' + (r._name.value || '').trim() + '»');
            await go('plans');
          } catch (e) { toast(errAr(e), true); b.disabled = false; }
        }));
        w.appendChild(btn(r.active ? 'إيقاف' : 'تفعيل', 'sec', async () => {
          try {
            await rpc('admin_plan_save', {
              p_id: r.plan_id, p_name: r.name,
              p_max: r.max_students, p_price: r.price_egp, p_days: r.duration_days,
              p_active: !r.active, p_sort: r.sort
            });
            toast(r.active ? 'اتوقفت' : 'اتفعّلت'); await go('plans');
          } catch (e) { toast(errAr(e), true); }
        }));
        w.appendChild(btn('حذف', 'danger', async () => {
          if (!confirm('حذف باقة «' + r.name + '» نهائي؟')) return;
          try {
            await rpc('admin_plan_delete', { p_plan_id: r.plan_id });
            toast('اتمسحت «' + r.name + '»'); await go('plans');
          } catch (e) {
            const t = errText(e);
            const m = t.match(/plan_in_use:?(\d*)/);
            toast(m ? ('مش ممكن تحذف باقة «' + r.name + '» — عليها ' + (m[1] || '') + ' معلمين. انقلهم لباقة تانية الأول.') : t, true);
          }
        }));
        return w;
      } }
  ], plans, 'مفيش باقات لسه — اعمل باقة جديدة.');

  const head2 = el('div', 'row');
  head2.appendChild(btn('تحديث', 'sec', () => go('plans')));
  const c2 = card('طلبات الاشتراك', head2);
  const box2 = el('div'); box2.style.marginTop = '6px'; c2.appendChild(box2);
  table(box2, [
    { label: 'المعلم', render: r => (r.teacher_name || '—') + (r.teacher_uid ? ' · ' + r.teacher_uid : '') },
    { label: 'الباقة', render: r => r.plan_name || '—' },
    { label: 'المبلغ', render: r => String(num(r.amount_egp)) + ' ج' },
    { label: 'الطلاب', render: r => {
        const m = r.max_students == null ? null : num(r.max_students);
        const u = num(r.students);
        const t = m == null ? (u + ' - بلا حد') : (u + ' من ' + m);
        return (m != null && u > m) ? pill(t, 'warn') : t;
      } },
    { label: 'رقم التواصل', cls: 'mono', render: r => fmtPhone(r.contact_phone) || '—' },
    { label: 'الحالة', render: r => r.status === 'pending' ? pill('مستني موافقة', 'warn') : (r.status === 'active' ? pill('مفعّل', 'ok') : pill(r.status || '—')) },
    { label: 'اتعمل', render: r => fmtDate(r.created_at) },
    { label: 'أوامر', cls: 'acts', render: r => {
        const w = el('div', 'acts');
        if (r.status === 'pending') w.appendChild(btn('تفعيل', '', async () => {
          try { await rpc('admin_activate_subscription', { p_sub_id: r.subscription_id }); toast('اتفعّل'); await go('plans'); }
          catch (e) { toast(errAr(e), true); }
        }));
        w.appendChild(btn('حذف', 'danger', async () => {
          if (!confirm('حذف طلب «' + (r.teacher_name || '') + '» على باقة «' + (r.plan_name || '') + '»؟')) return;
          try { await rpc('admin_subscription_delete', { p_sub_id: r.subscription_id }); toast('اتمسح الطلب'); await go('plans'); }
          catch (e) { toast(errAr(e), true); }
        }));
        return w;
      } }
  ], subs, 'مفيش طلبات اشتراك.');
  host.appendChild(c);
  host.appendChild(c2);
};

function planForm(p) {
  modal(p ? 'تعديل باقة' : 'باقة جديدة', (body) => {
    const name = field(body, 'اسم الباقة', input('text', p ? p.name : ''));
    const price = field(body, 'السعر بالجنيه', input('number', p ? p.price_egp : 0));
    const days = field(body, 'المدة بالأيام', input('number', p ? p.duration_days : 30));
    const maxS = field(body, 'أقصى عدد طلاب (فاضي = مفتوح)', input('number', p && p.max_students != null ? p.max_students : ''));
    const maxC = field(body, 'أقصى عدد فصول (فاضي = مفتوح)', input('number', p && p.max_classes != null ? p.max_classes : ''));
    const sortIn = field(body, 'الترتيب', input('number', p ? p.sort : 0));
    const err = el('div', 'err'); err.hidden = true; body.appendChild(err);
    body.appendChild(btn('حفظ', '', async (ev) => {
      const b = ev.target; showErr(err, '');
      if ((name.value || '').trim().length < 2) { showErr(err, 'اكتب اسم الباقة.'); return; }
      b.disabled = true;
      try {
        await rpc('admin_plan_save', {
          p_id: p ? p.plan_id : null,
          p_name: (name.value || '').trim(),
          p_max: maxS.value === '' ? null : Number(maxS.value),
          p_price: Number(price.value || 0),
          p_days: Number(days.value || 30),
          p_active: true,
          p_sort: Number(sortIn.value || 0)
        });
        closeModal(); toast('اتحفظت'); await go('plans');
      } catch (e) { showErr(err, errAr(e)); b.disabled = false; }
    }));
  });
}

function fmtPhone(v) {
  const d = String(v || '').replace(/[^0-9]/g, '');
  if (!d) return '';
  if (d.length === 10 && d.charAt(0) === '1') return '0' + d;
  return d;
}

function notDeployed(e) {
  const t = String(errText(e) || '');
  return t.indexOf('PGRST202') >= 0 || t.indexOf('schema cache') >= 0 || t.indexOf('does not exist') >= 0;
}

function deleteStudent(r) {
  if (!confirm('حذف الطالب «' + (r.display_name || '') + '»؟ تقدّمه هيتشال من القوائم والكود بتاعه يبطّل شغال.')) return;
  rpc('admin_delete_student', { p_student_id: r.student_id })
    .then(() => { toast('اتمسح الطالب'); return go('students'); })
    .catch((e) => toast(notDeployed(e) ? 'الحذف محتاج تنفيذ migration_v28 الأول (الدالة لسه مش موجودة في القاعدة).' : errText(e), true));
}

function deleteClass(r) {
  if (!confirm('حذف فصل «' + r.name + '» (كود ' + r.code + ')؟')) return;
  rpc('admin_delete_class', { p_class_id: r.class_id, p_force: false })
    .then(() => { toast('اتأرشف الفصل واتشال من القايمة'); return go('classes'); })
    .catch((e) => {
      const t = errText(e);
      const m = t.match(/class_not_empty:?(\d*)/);
      if (m) {
        const n = m[1] || '';
        if (confirm('الفصل فيه ' + n + ' طالب/كود. الحذف هيمسحهم كلهم، وأي كروت أوزّعتها من الفصل ده هتبطّل شغالة. متأكد؟')) {
          rpc('admin_delete_class', { p_class_id: r.class_id, p_force: true })
            .then(() => { toast('اتأرشف الفصل واتشال طلابه'); return go('classes'); })
            .catch((e2) => toast(errAr(e2), true));
        }
        return;
      }
      toast(notDeployed(e) ? 'الحذف محتاج تنفيذ migration_v28 الأول (الدالة لسه مش موجودة في القاعدة).' : t, true);
    });
}

function moveStudent(r) {
  modal('نقل الطالب · ' + (r.display_name || ''), (body) => {
    body.appendChild(el('p', 'sub', 'الفصل الحالي: ' + (r.class_name || '—') + ' · ' + (r.class_code || '')));
    body.appendChild(el('p', 'sub', 'بيانات الطالب كلها هتنتقل معاه. مفيش حاجة هتتمسح.'));
    const sel = el('select'); sel.style.padding = '10px';
    const err = el('div', 'err'); err.hidden = true;
    field(body, 'الفصل الجديد', sel);
    rpc('admin_classes_list').then((rows) => {
      (rows || []).filter(c => c.class_id !== r.class_id).forEach(c => {
        const o = el('option', null, c.name + ' · ' + c.code + (c.teacher_name ? ' · ' + c.teacher_name : ''));
        o.value = c.class_id; sel.appendChild(o);
      });
    }).catch((e) => showErr(err, errAr(e)));
    body.appendChild(err);
    body.appendChild(btn('انقل الطالب', '', async (ev) => {
      const b = ev.target; showErr(err, '');
      if (!sel.value) { showErr(err, 'اختار الفصل الجديد.'); return; }
      b.disabled = true;
      try {
        const res = await rpc('admin_move_student', { p_student_id: r.student_id, p_to_class_id: sel.value });
        closeModal(); toast('اتنقل لـ' + (res.to_class_name || 'الفصل الجديد')); await go('students');
      } catch (e) {
        const t = errText(e);
        const m = t.match(/class_full:?(\d*)/);
        showErr(err, m ? ('الفصل الجديد مليان (' + (m[1] || '') + ' طالب).') : (t === 'same_teacher' ? 'الفصل ده لنفس المعلم — اختار فصل معلم تاني.' : t));
        b.disabled = false;
      }
    }));
  });
}

SCREENS.space = async (host) => {
  host.innerHTML = '';
  let rows, tot;
  try {
    const res = await Promise.all([rpc('admin_space_report'), rpc('admin_space_total')]);
    rows = res[0]; tot = res[1];
  } catch (e) {
    const c0 = card('المساحة — تقديري');
    c0.appendChild(el('div', 'muted', notDeployed(e) ? 'شاشة المساحة محتاجة تنفيذ migration_v27 الأول (الدوال لسه مش موجودة في القاعدة).' : errText(e)));
    host.appendChild(c0);
    return;
  }
  const kb = (b) => {
    const n = Number(b || 0);
    if (n >= 1048576) return (Math.round(n / 104857.6) / 10) + ' ميجا';
    if (n >= 1024) return Math.round(n / 1024) + ' كيلو';
    return n + ' بايت';
  };
  const head = el('div', 'row');
  head.appendChild(btn('تحديث', 'sec', () => go('space')));
  const c = card('المساحة — تقديري', head);
  const db = Number((tot && tot.db_bytes) || 0);
  const lim = Number((tot && tot.free_plan_db_limit_bytes) || 524288000);
  const pct = lim ? Math.min(100, Math.round(100 * db / lim)) : 0;
  const box = el('div', 'planbox');
  box.appendChild(el('div', 'planname', kb(db) + ' من ' + kb(lim)));
  const bar = el('div');
  bar.style.cssText = 'height:10px;border-radius:6px;background:rgba(255,255,255,.12);overflow:hidden;margin-top:8px';
  const fill = el('div');
  fill.style.cssText = 'height:100%;width:' + pct + '%;background:' + (pct > 80 ? '#d9534f' : '#d4af37');
  bar.appendChild(fill); box.appendChild(bar);
  box.appendChild(el('div', 'sub', pct + '% من حد الخطة المجانية (500 ميجا) — الأرقام تقديرية: بدون الفهارس ولا المحتوى المشترك'));
  c.appendChild(box);
  const t = el('div'); t.style.marginTop = '10px'; c.appendChild(t);
  table(t, [
    { label: 'المعلم', render: r => (r.teacher_name || '—') + (r.teacher_uid ? ' · ' + r.teacher_uid : '') },
    { label: 'طلاب', render: r => String(num(r.students)) },
    { label: 'بيانات الطلاب', render: r => kb(r.student_bytes) },
    { label: 'المحاولات', render: r => kb(r.attempt_bytes) },
    { label: 'حالة اللعبة', render: r => kb(r.state_bytes) },
    { label: 'الإتقان', render: r => kb(r.mastery_bytes) },
    { label: 'الإجمالي التقديري', render: r => kb(r.total_bytes) }
  ], rows, 'مفيش معلمين لسه.');
  host.appendChild(c);
  const sb = Number((tot && tot.storage_bytes) || 0);
  const slim = Number((tot && tot.storage_limit_bytes) || 1073741824);
  const spct = slim ? Math.min(100, Math.round(100 * sb / slim)) : 0;
  const c2 = card('ملفات الغلاف (Storage)');
  const b2 = el('div', 'planbox');
  b2.appendChild(el('div', 'planname', kb(sb) + ' من ' + kb(slim)));
  const bar2 = el('div');
  bar2.style.cssText = 'height:10px;border-radius:6px;background:rgba(255,255,255,.12);overflow:hidden;margin-top:8px';
  const fill2 = el('div');
  fill2.style.cssText = 'height:100%;width:' + spct + '%;background:' + (spct > 80 ? '#d9534f' : '#d4af37');
  bar2.appendChild(fill2); b2.appendChild(bar2);
  b2.appendChild(el('div', 'sub', num(tot && tot.storage_objects) + ' ملف · ' + spct + '% من ١ جيجا · الغلاف الواحد بيتصغّر لحد ٣٠٠ كيلو'));
  c2.appendChild(b2);
  const bk = (tot && tot.storage_buckets) || [];
  if (bk.length) {
    const t2 = el('div'); t2.style.marginTop = '10px'; c2.appendChild(t2);
    table(t2, [
      { label: 'المسار', render: r => String(r.bucket || '—') },
      { label: 'ملفات', render: r => String(num(r.objects)) },
      { label: 'الحجم', render: r => kb(r.bytes) }
    ], bk, 'مفيش ملفات.');
  }
  host.appendChild(c2);
  const sum = el('div', 'sub');
  sum.style.marginTop = '10px';
  sum.textContent = 'الإجمالي المستخدم: ' + kb(tot && tot.total_used_bytes) + ' (قاعدة البيانات + الملفات).';
  host.appendChild(sum);
};

SCREENS.settings = async (host) => {
  const s = await rpc('admin_settings_get');
  host.innerHTML = '';
  const c = card('حدود عامة');
  const rows = [
    ['max_classes_per_teacher', 'أقصى عدد فصول للمعلم', '٠ = بلا حد'],
    ['max_students_per_class', 'أقصى عدد طلاب في الفصل', ''],
    ['codes_per_class', 'عدد الأكواد المتولّدة لكل فصل جديد', '']
  ];
  rows.forEach(([key, label, hint]) => {
    const f = el('div', 'field');
    f.appendChild(el('label', null, label));
    const i = input('number', s[key]);
    i.style.width = '120px';
    f.appendChild(i);
    if (hint) f.appendChild(el('p', 'sub', hint));
    f.appendChild(btn('حفظ', 'sec', async (ev) => {
      const b = ev.target; b.disabled = true;
      try { await rpc('admin_settings_set', { p_key: key, p_value: Number(i.value || 0) }); toast('اتحفظ'); }
      catch (e) { toast(errAr(e), true); }
      b.disabled = false;
    }));
    c.appendChild(f);
  });
  host.appendChild(c);
};

/* ===== التخصيص: اسم المدرسة والشعار والألوان ونص الترحيب وأقسام اللعبة ===== */
/* التخزين: game_config بمفتاح brand — قراءة عامة للطالب، كتابة للأدمن بس. */
const BRAND_KEY = 'brand';
const BRAND_DEFAULTS = {
  school_name: 'مدينة العلم',
  logo_url: '',
  color_primary: '#c9a227',
  color_gold: '#f2c53d',
  welcome_text: '',
  show_market: true,
  show_auction: true,
  show_daily: true
};

SCREENS.brand = async (host) => {
  let saved = {};
  let loadErr = '';
  try {
    const r = await rpc('game_config_public');
    saved = (r && r.sections && r.sections[BRAND_KEY]) || {};
  } catch (e) {
    loadErr = errText(e);
  }
  const v = Object.assign({}, BRAND_DEFAULTS, saved);
  host.innerHTML = '';

  const c = card('تخصيص اللعبة', btn('تحديث', 'sec', () => go('brand')));
  c.appendChild(el('div', 'hint', 'اللي بيتحفظ هنا اللعبة بتقراه وقت التحميل. لو مفيش إعدادات محفوظة، اللعبة بتشتغل بشكلها الحالي بالحرف.'));
  if (loadErr) c.appendChild(el('div', 'err', 'مش قادر أقرا الإعدادات: ' + loadErr));
  host.appendChild(c);

  const grid = el('div', 'grid2');
  c.appendChild(grid);
  const mk = (label, node, hint) => {
    const f = el('div', 'field');
    f.appendChild(el('label', null, label));
    f.appendChild(node);
    if (hint) f.appendChild(el('p', 'sub', hint));
    grid.appendChild(f);
    return node;
  };

  const nameIn = mk('اسم المدرسة', input('text', v.school_name), 'بيظهر في شاشة الدخول فوق خانة الكود.');

  const logoIn = input('text', v.logo_url, 'https://…');
  logoIn.dir = 'ltr';
  const logoPrev = el('img');
  logoPrev.alt = '';
  logoPrev.style.cssText = 'width:44px;height:44px;border-radius:11px;object-fit:cover;border:1px solid var(--line);background:var(--card2);display:none';
  const logoWrap = el('div', 'row');
  logoWrap.appendChild(logoPrev);
  logoWrap.appendChild(logoIn);
  logoIn.style.flex = '1';
  const syncLogo = () => {
    const u = (logoIn.value || '').trim();
    if (u) { logoPrev.src = u; logoPrev.style.display = 'block'; }
    else { logoPrev.removeAttribute('src'); logoPrev.style.display = 'none'; }
  };
  logoIn.oninput = syncLogo;
  mk('الشعار (رابط صورة)', logoWrap, '٢٤px في شريط اللعبة. سيبه فاضي = مفيش شعار.');
  syncLogo();

  const colorRow = (label, val, hint) => {
    const cp = el('input');
    cp.type = 'color';
    cp.value = /^#[0-9a-fA-F]{6}$/.test(val) ? val : '#c9a227';
    cp.style.cssText = 'width:52px;height:46px;padding:2px;border-radius:12px;cursor:pointer;flex:0 0 auto';
    const hex = input('text', cp.value);
    hex.dir = 'ltr';
    hex.className = 'mono';
    hex.style.flex = '1';
    cp.oninput = () => { hex.value = cp.value; };
    hex.oninput = () => { if (/^#[0-9a-fA-F]{6}$/.test(hex.value.trim())) cp.value = hex.value.trim(); };
    const w = el('div', 'row');
    w.appendChild(cp);
    w.appendChild(hex);
    mk(label, w, hint);
    return () => (/^#[0-9a-fA-F]{6}$/.test(hex.value.trim()) ? hex.value.trim() : cp.value);
  };
  const getPrimary = colorRow('اللون الأساسي', v.color_primary, 'أزرار اللعبة والذهب والحدود — بيتحكم في --gold.');
  const getGold = colorRow('اللون الذهبي', v.color_gold, 'لمعة الذهب والأرقام — --gold-bright.');

  const welcomeIn = el('textarea');
  welcomeIn.rows = 3;
  welcomeIn.value = v.welcome_text || '';
  welcomeIn.placeholder = 'مثال: أهلاً بيك في مدينة العلم — ابدأ بدرس النهاردة واكسب ذهب.';
  const welcomeField = mk('نص الترحيب', welcomeIn, 'بيظهر للطالب مرة واحدة فوق شاشة المدينة أول ما يدخل.');
  welcomeField.parentNode.style.gridColumn = '1 / -1';

  const toggle = (label, val, box) => {
    const wrap = el('label');
    wrap.style.cssText = 'display:flex;align-items:center;gap:10px;min-height:40px;cursor:pointer;font-weight:700';
    const cb = el('input');
    cb.type = 'checkbox';
    cb.checked = val !== false;
    cb.style.cssText = 'width:20px;height:20px;accent-color:#d4af37';
    wrap.appendChild(cb);
    wrap.appendChild(el('span', null, label));
    box.appendChild(wrap);
    return cb;
  };
  const secBox = el('div');
  const secField = el('div', 'field');
  secField.style.gridColumn = '1 / -1';
  secField.appendChild(el('label', null, 'أقسام اللعبة'));
  secField.appendChild(secBox);
  secField.appendChild(el('p', 'sub', 'أي قسم تقفله بيختفي من قايمة اللعبة على طول، ولو الشاشة مفتوحة بترجع للمدينة.'));
  grid.appendChild(secField);
  const cbMarket = toggle('السوق شغّال', v.show_market, secBox);
  const cbAuction = toggle('المزاد شغّال', v.show_auction, secBox);
  const cbDaily = toggle('التحدي اليومي شغّال', v.show_daily, secBox);

  const err = el('div', 'err');
  err.hidden = true;
  c.appendChild(err);
  const acts = el('div', 'row');
  acts.style.marginTop = '14px';

  const save = btn('حفظ التخصيص', '', async () => {
    showErr(err, '');
    save.disabled = true;
    save.textContent = 'بنحفظ...';
    try {
      await rpc('admin_game_config_save', {
        p_key: BRAND_KEY,
        p_value: {
          school_name: (nameIn.value || '').trim(),
          logo_url: (logoIn.value || '').trim(),
          color_primary: getPrimary(),
          color_gold: getGold(),
          welcome_text: (welcomeIn.value || '').trim(),
          show_market: !!cbMarket.checked,
          show_auction: !!cbAuction.checked,
          show_daily: !!cbDaily.checked
        }
      });
      toast('اتحفظ التخصيص');
      await go('brand');
    } catch (e) {
      showErr(err, notDeployed(e) ? 'التخصيص محتاج جدول game_config ودالة admin_game_config_save على القاعدة.' : errAr(e));
    }
    save.disabled = false;
    save.textContent = 'حفظ التخصيص';
  });
  acts.appendChild(save);

  const reset = btn('رجوع للافتراضي', 'sec', async () => {
    if (!confirm('تمسح كل إعدادات التخصيص وترجع اللعبة لشكلها الأصلي؟')) return;
    reset.disabled = true;
    try {
      await rpc('admin_game_config_delete', { p_key: BRAND_KEY });
      toast('رجعت للافتراضي');
      await go('brand');
    } catch (e) {
      showErr(err, errAr(e));
    }
    reset.disabled = false;
  });
  acts.appendChild(reset);
  c.appendChild(acts);

  const prev = el('div');
  prev.style.cssText = 'margin-top:16px;border:1px solid var(--line);border-radius:14px;padding:14px;background:var(--card2)';
  const prevTitle = el('div', 'h2', 'معاينة');
  prev.appendChild(prevTitle);
  const prevBody = el('div');
  prevBody.style.cssText = 'display:flex;align-items:center;gap:10px;margin-top:10px;flex-wrap:wrap';
  const pLogo = el('img');
  pLogo.alt = '';
  pLogo.style.cssText = 'width:24px;height:24px;border-radius:7px;object-fit:cover;border:1px solid var(--line);display:none';
  const pName = el('b', null, v.school_name || BRAND_DEFAULTS.school_name);
  const pPill = el('span', 'pill', 'السوق');
  const pPill2 = el('span', 'pill', 'المزاد');
  const pPill3 = el('span', 'pill', 'التحدي');
  prevBody.appendChild(pLogo);
  prevBody.appendChild(pName);
  prevBody.appendChild(pPill);
  prevBody.appendChild(pPill2);
  prevBody.appendChild(pPill3);
  prev.appendChild(prevBody);
  c.appendChild(prev);

  const paintPrev = () => {
    const u = (logoIn.value || '').trim();
    if (u) { pLogo.src = u; pLogo.style.display = 'inline-block'; } else { pLogo.style.display = 'none'; }
    pName.textContent = (nameIn.value || '').trim() || BRAND_DEFAULTS.school_name;
    pPill.style.opacity = cbMarket.checked ? '1' : '.35';
    pPill2.style.opacity = cbAuction.checked ? '1' : '.35';
    pPill3.style.opacity = cbDaily.checked ? '1' : '.35';
    prev.style.borderColor = getPrimary();
  };
  [nameIn, logoIn].forEach(n => n.addEventListener('input', paintPrev));
  [cbMarket, cbAuction, cbDaily].forEach(n => n.addEventListener('change', paintPrev));
  paintPrev();
};

/* ===== المسابقة الأسبوعية بين الفصول ===== */
/* النقاط من attempts على السيرفر: ٥ لكل إجابة صح. الأسبوع سبت → جمعة بتوقيت القاهرة.
   الجائزة بتتوزّع مرة واحدة للأسبوع المقفول بس (admin_week_award). */
const WEEK_KEY = 'contest';

function weekLabel(w) {
  if (!w || !w.start) return '—';
  try {
    const f = (v) => new Date(v + 'T00:00:00').toLocaleDateString('ar-EG', { day: 'numeric', month: 'short' });
    return f(w.start) + ' — ' + f(w.end);
  } catch (e) { return String(w.start); }
}
function dayBack(iso, days) {
  const d = new Date(iso + 'T00:00:00');
  d.setDate(d.getDate() - days);
  const p = (n) => String(n).padStart(2, '0');
  return d.getFullYear() + '-' + p(d.getMonth() + 1) + '-' + p(d.getDate());
}

SCREENS.week = async (host) => {
  const admin = S.role === 'admin';
  const pick = S.weekPick === 'last' ? 'last' : 'now';
  host.innerHTML = '';
  const head = card('مسابقة الفصول الأسبوعية', btn('تحديث', 'sec', () => go('week')));
  host.appendChild(head);

  let cur = null, err = '';
  try { cur = admin ? await rpc('admin_week_board', {}) : await rpc('teacher_week_board'); }
  catch (e) { err = errText(e); }
  if (err) {
    head.appendChild(el('div', 'hint', notDeployed(err)
      ? 'المسابقة محتاجة تنفيذ migration_v38_week_contest.sql على القاعدة — الدوال لسه مش موجودة.'
      : errAr(err)));
    return;
  }

  let d = cur;
  if (admin && pick === 'last' && cur && cur.week) {
    try { d = await rpc('admin_week_board', { p_week_start: dayBack(cur.week.current_start, 7) }); }
    catch (e) { head.appendChild(el('div', 'hint', errAr(e))); return; }
  }

  head.appendChild(el('div', 'hint',
    'الأسبوع من السبت ٠٠:٠٠ لخميس/جمعة ٢٣:٥٩ بتوقيت القاهرة. نقاط الفصل = ٥ لكل إجابة صح من محاولات طلبته (من السيرفر، مش عدّاد في المتصفح).'));

  const wkRow = el('div', 'row');
  wkRow.style.cssText = 'gap:10px;flex-wrap:wrap;margin-top:10px;align-items:center';
  wkRow.appendChild(el('b', null, 'أسبوع ' + weekLabel(d.week)));
  wkRow.appendChild(d.week.open ? pill('مفتوح', 'ok') : pill('مقفول'));
  wkRow.appendChild(el('span', 'sub', 'الجائزة: ' + num(d.prize_gold) + ' ذهب لكل طالب في الفصل الفايز'));
  if (admin) {
    const sel = el('div', 'row');
    sel.style.cssText = 'gap:6px;margin-inline-start:auto';
    const bNow = btn('الأسبوع الجاري', pick === 'now' ? '' : 'sec', () => { S.weekPick = 'now'; go('week'); });
    const bLast = btn('الأسبوع اللي فات', pick === 'last' ? '' : 'sec', () => { S.weekPick = 'last'; go('week'); });
    sel.appendChild(bNow); sel.appendChild(bLast);
    wkRow.appendChild(sel);
  }
  head.appendChild(wkRow);

  if (!d.enabled) {
    head.appendChild(el('div', 'hint', 'المسابقة متوقفة دلوقتي من الإعدادات — الطلبة مش شايفينها في اللعبة.'));
  }

  const board = d.board || [];
  const active = board.filter(r => num(r.points) > 0);
  if (!active.length) {
    head.appendChild(el('div', 'hint',
      'مفيش نقاط مسجّلة الأسبوع ده لسه — كل الفصول على صفر لحد أول إجابة صح. النقاط بتتجمع من محاولات الطلبة على السيرفر، فأول ما حد يجاوب الترتيب بيتحرك لوحده.'));
  }
  const sum = el('div', 'stat-grid');
  sum.appendChild(statBox('فصول مسجّلة', board.length));
  sum.appendChild(statBox('فصول بنقاط', active.length));
  sum.appendChild(statBox('أعلى نقاط', active.length ? num(active[0].points) : 0));
  sum.appendChild(statBox('طلبة نشطين', board.reduce((a, r) => a + num(r.students), 0)));
  sum.appendChild(statBox('الجائزة للطالب', num(d.prize_gold)));
  head.appendChild(sum);

  const tbox = el('div');
  tbox.style.marginTop = '8px';
  head.appendChild(tbox);
  table(tbox, [
    { label: 'المركز', render: r => String(r.rank) },
    { label: 'الفصل', render: r => r.class_name },
    { label: 'المعلم', render: r => (admin ? (r.teacher_name || '—') : '—') },
    { label: 'النقاط', render: r => String(num(r.points)) },
    { label: 'طلبة نشطين', render: r => String(num(r.students)) }
  ], admin ? board : (d.mine || []), admin ? 'مفيش فصول لسه.' : 'مفيش فصول مربوطة بحسابك.');

  if (admin) {
    /* ---- مبلغ الجائزة + تشغيل/إيقاف ---- */
    const pc = card('إعدادات المسابقة');
    const prow = el('div', 'grid2');
    pc.appendChild(prow);
    const goldIn = input('number', num(d.prize_gold), '50');
    goldIn.min = '0'; goldIn.max = '100000'; goldIn.step = '5';
    field(prow, 'الذهب لكل طالب في الفصل الفايز', goldIn);
    const onWrap = el('div', 'field');
    onWrap.appendChild(el('label', null, 'المسابقة'));
    const onCb = el('input');
    onCb.type = 'checkbox';
    onCb.checked = d.enabled !== false;
    onCb.style.cssText = 'width:20px;height:20px;accent-color:#d4af37;flex:0 0 auto';
    const onRow = el('div', 'row');
    onRow.style.cssText = 'align-items:center;gap:10px;min-height:46px;font-weight:700';
    onRow.appendChild(onCb);
    onRow.appendChild(el('span', null, 'شغالة — الكارت بيظهر للطلبة'));
    onWrap.appendChild(onRow);
    onWrap.appendChild(el('p', 'sub', 'لو قفلتها الكارت بيختفي من اللعبة، والترتيب بيفضل محفوظ.'));
    prow.appendChild(onWrap);
    const perr = el('div', 'err'); perr.hidden = true; pc.appendChild(perr);
    const saveP = btn('حفظ إعدادات المسابقة', '', async () => {
      showErr(perr, '');
      saveP.disabled = true;
      try {
        await rpc('admin_game_config_save', {
          p_key: WEEK_KEY,
          p_value: { enabled: !!onCb.checked, prize_gold: Math.max(0, Math.round(num(goldIn.value))) }
        });
        toast('اتحفظت إعدادات المسابقة');
        await go('week');
      } catch (e) { showErr(perr, errAr(e)); }
      saveP.disabled = false;
    });
    const pact = el('div', 'row'); pact.style.marginTop = '12px';
    pact.appendChild(saveP);
    pc.appendChild(pact);
    host.appendChild(pc);

    /* ---- الجائزة ---- */
    const ac = card('جائزة الأسبوع');
    if (d.awarded) {
      ac.appendChild(el('div', 'hint', 'الجائزة اتوزّعت خلاص على أسبوع ' + weekLabel(d.week) + '.'));
      const done = el('div', 'row');
      done.style.cssText = 'gap:16px;flex-wrap:wrap;margin-top:8px';
      done.appendChild(el('b', null, 'الفصل: ' + (d.awarded.class_name || '—')));
      done.appendChild(el('span', null, 'الطلبة: ' + num(d.awarded.students_paid)));
      done.appendChild(el('span', null, 'الذهب لكل طالب: ' + num(d.awarded.gold_per_student)));
      done.appendChild(el('span', null, 'الإجمالي: ' + (num(d.awarded.students_paid) * num(d.awarded.gold_per_student))));
      ac.appendChild(done);
      if (d.awarded.awarded_at) ac.appendChild(el('p', 'sub', 'اتوزّعت ' + fmtDate(d.awarded.awarded_at)));
    } else if (d.week.open) {
      ac.appendChild(el('div', 'hint', 'الأسبوع لسه مفتوح — مفيش توزيع على أسبوع جاري. الجائزة بتتفتح بعد ما الأسبوع يقفل (آخر يوم الجمعة ٢٣:٥٩).'));
      const b = btn('وزّع الجائزة', 'sec', () => {});
      b.disabled = true;
      ac.appendChild(b);
    } else if (!d.winner) {
      ac.appendChild(el('div', 'hint', 'مفيش نقاط في الأسبوع ده — مفيش فايز يتوزّع عليه.'));
    } else {
      const w = d.winner;
      const wrow = el('div', 'row');
      wrow.style.cssText = 'gap:16px;flex-wrap:wrap;margin-top:6px';
      wrow.appendChild(el('b', null, 'الفايز: ' + w.class_name));
      wrow.appendChild(el('span', null, 'النقاط: ' + num(w.points)));
      wrow.appendChild(el('span', null, 'الطلبة: ' + num(w.roster)));
      wrow.appendChild(el('span', null, 'الإجمالي: ' + num(w.total_gold) + ' ذهب'));
      ac.appendChild(wrow);
      ac.appendChild(el('p', 'sub', 'التوزيع بيدّي كل طالب في الفصل ' + num(d.prize_gold) + ' ذهب مرة واحدة، ومش بيتكرر لنفس الأسبوع.'));
      const b = btn('وزّع الجائزة على ' + w.class_name, '', () => confirmAward(d));
      b.style.marginTop = '8px';
      ac.appendChild(b);
    }
    host.appendChild(ac);
  } else {
    const tc = card('أعلى ٥ فصول في المدرسة');
    const topBox = el('div');
    tc.appendChild(topBox);
    table(topBox, [
      { label: 'المركز', render: r => String(r.rank) },
      { label: 'الفصل', render: r => r.class_name },
      { label: 'النقاط', render: r => String(num(r.points)) }
    ], d.top || [], 'مفيش بيانات.');
    host.appendChild(tc);
  }
};

SCREENS['t-week'] = async (host) => { await SCREENS.week(host); };

function confirmAward(d) {
  const w = d.winner;
  modal('تأكيد توزيع الجائزة', (body) => {
    body.appendChild(el('p', 'sub', 'راجع الأرقام قبل التوزيع. الذهب بيتحسب مرة واحدة للأسبوع ده ومش بيترجع.'));
    const rows = [
      ['الأسبوع', weekLabel(d.week)],
      ['الفصل الفايز', w.class_name],
      ['نقاط الفصل', num(w.points)],
      ['عدد الطلبة اللي هياخدوا', num(w.roster)],
      ['الذهب لكل طالب', num(d.prize_gold)],
      ['إجمالي الذهب', num(w.total_gold)]
    ];
    const box = el('div');
    box.style.cssText = 'margin:10px 0;border:1px solid var(--line);border-radius:12px;padding:10px 12px';
    rows.forEach(([k, v]) => {
      const r = el('div', 'row');
      r.style.cssText = 'justify-content:space-between;gap:12px;padding:4px 0';
      r.appendChild(el('span', 'sub', k));
      r.appendChild(el('b', null, String(v)));
      box.appendChild(r);
    });
    body.appendChild(box);
    const err = el('div', 'err'); err.hidden = true; body.appendChild(err);
    const goBtn = btn('أيوه، وزّع ' + num(w.total_gold) + ' ذهب', '', async () => {
      showErr(err, '');
      goBtn.disabled = true;
      goBtn.textContent = 'بنوزّع…';
      try {
        const r = await rpc('admin_week_award', { p_week_start: d.week.start });
        if (r && r.duplicate) toast('الأسبوع ده اتوزّع قبل كده — مفيش حاجة اتكررت');
        else toast('اتوزّع ' + num((r && r.award && r.award.total_gold) || w.total_gold) + ' ذهب على ' + num((r && r.award && r.award.students_paid) || w.roster) + ' طالب');
        await go('week');
      } catch (e) {
        showErr(err, errAr(e));
        goBtn.disabled = false;
        goBtn.textContent = 'أيوه، وزّع ' + num(w.total_gold) + ' ذهب';
      }
    });
    body.appendChild(goBtn);
  });
}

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
    { label: 'الموبايل', cls: 'mono', render: r => fmtPhone(r.phone) || '—' },
    { label: 'الجهاز', render: r => r.device_bound ? pill('مربوط', 'ok') : pill('مش مربوط') },
    { label: 'آخر ظهور', render: r => fmtDate(r.last_seen) },
    { label: 'أوامر', cls: 'acts', render: r => {
        const w = el('div', 'acts');
        w.appendChild(btn('نقل الطالب', 'sec', () => moveStudent(r)));
        w.appendChild(btn('حذف', 'danger', () => deleteStudent(r)));
        return w;
      } }
  ], rows, 'مفيش طلبة لسه.');
  host.appendChild(c);
};

SCREENS.classes = async (host) => {
  /* الحذف في القاعدة بيعمل أرشفة (archived=true) — من غير الفلتر ده الفصل بيفضل ظاهر بعد "اتمسح" */
  const allRows = await rpc('admin_classes_list');
  const rows = (allRows || []).filter(r => !r.archived);
  const codeMap = {};
  await Promise.all((rows || []).map(async (r) => {
    try { codeMap[r.class_id] = await rpc('teacher_class_codes', { p_class_id: r.class_id }); }
    catch (e) { codeMap[r.class_id] = []; }
  }));
  const stats = (id) => {
    const cs = codeMap[id] || [];
    const used = cs.filter(x => x.used).length;
    return { total: cs.length, used: used, free: cs.length - used };
  };
  host.innerHTML = '';
  const tot = (rows || []).reduce((a, r) => {
    const st = stats(r.class_id); a.total += st.total; a.used += st.used; a.free += st.free; return a;
  }, { total: 0, used: 0, free: 0 });
  const sumRow = el('div', 'stat-grid');
  [['إجمالي الأكواد', tot.total], ['مستخدم', tot.used], ['متاح', tot.free]]
    .forEach(([k, v]) => sumRow.appendChild(statBox(k, v)));
  const c = card('الفصول', btn('تحديث', 'sec', () => go('classes')));
  c.appendChild(sumRow);
  const box = el('div'); box.style.marginTop = '6px'; c.appendChild(box);
  table(box, [
    { label: 'الكود', cls: 'mono', render: r => r.code },
    { label: 'الفصل', render: r => r.name },
    { label: 'المعلم', render: r => r.teacher_name || '—' },
    { label: 'المدرسة', render: r => r.school_name || '—' },
    { label: 'مستخدم', render: r => String(stats(r.class_id).used) },
    { label: 'متاح', render: r => String(stats(r.class_id).free) },
    { label: 'محاولات', render: r => String(num(r.attempts)) },
    { label: 'اتعمل', render: r => fmtDate(r.created_at) },
    { label: '', cls: 'acts', render: r => {
        const w = el('div', 'acts');
        w.appendChild(btn('كروت', 'sec', () => printCards({
          className: r.name, classCode: r.code,
          teacherName: r.teacher_name || '', schoolName: r.school_name || '',
          codes: codeMap[r.class_id] || []
        })));
        w.appendChild(btn('حذف', 'danger', () => deleteClass(r)));
        return w;
      } }
  ], rows, 'مفيش فصول لسه.');
  host.appendChild(c);
};

function docForm(d) {
  modal(d ? 'تعديل وثيقة' : 'وثيقة جديدة', (body) => {
    const slug = field(body, 'slug (إنجليزي)', input('text', d ? d.slug : '', 'مثال: cur-ar-jumla'));
    slug.dir = 'ltr';
    const title = field(body, 'العنوان', input('text', d ? d.title : ''));
    const subject = field(body, 'المادة', input('text', d ? (d.subject || '') : ''));
    const grade = field(body, 'الصف', input('number', d && d.grade != null ? d.grade : ''));
    const order = field(body, 'الترتيب', input('number', d ? d.order_index : 0));
    const level = field(body, 'المستوى (من ١ لـ ١٠)', input('number', d && d.level != null ? d.level : 1));
    level.min = '1'; level.max = '10'; level.step = '1';
    level.parentNode.after(el('div', 'hint', 'المستوى ده للمنهج الأساسي — بيأثر على كل الفصول. المعلم يقدر يغيّره لفصله لوحده من لوحته.'));
    const status = field(body, 'الحالة', select(['draft', 'published'], d ? d.status : 'draft', { draft: 'مسودة', published: 'منشور' }));
    const lines = d && Array.isArray(d.body) ? d.body : [];
    const bodyTa = field(body, 'النص — فقرة في كل سطر', textarea(lines.join('\n'), 10));
    const err = el('div', 'err'); err.hidden = true; body.appendChild(err);
    const save = btn('حفظ', '', async () => {
      showErr(err, '');
      save.disabled = true;
      try {
        await rpc('admin_doc_save', {
          p_id: d ? d.id : null,
          p_slug: (slug.value || '').trim(),
          p_title: (title.value || '').trim(),
          p_subject: (subject.value || '').trim() || null,
          p_grade: grade.value === '' ? null : Number(grade.value),
          p_order: Number(order.value || 0),
          p_level: level.value === '' ? null : Number(level.value),
          p_body: bodyTa.value.split('\n').map(s => s.trim()).filter(Boolean),
          p_status: status.value
        });
        closeModal();
        toast('اتحفظت');
        await go('docs');
      } catch (e) {
        showErr(err, /needs_approval/.test(errText(e))
          ? 'مش هينفع ينشر قبل الموافقة. احفظه مسودة، وافق عليه، وبعدين انشر.'
          : errText(e));
        save.disabled = false;
      }
    });
    body.appendChild(save);
  });
}

async function questionsModal(d) {
  const m = modal('أسئلة: ' + d.title, () => {});
  const body = m.body;
  body.innerHTML = '';
  const listBox = el('div');
  listBox.appendChild(el('div', 'muted', 'بحمّل...'));
  body.appendChild(listBox);
  const addBtn = btn('سؤال جديد', '', () => questionForm(d, null, () => questionsModal(d)));
  addBtn.style.marginTop = '10px';

  async function refresh() {
    const rows = await rpc('admin_questions_list', { p_doc_id: d.id });
    table(listBox, [
      { label: '#', render: q => String(q.order_index) },
      { label: 'السؤال', render: q => q.prompt },
      { label: 'الاختيارات', render: q => String((q.choices || []).length) },
      { label: 'الصح', render: q => String(Number(q.answer_index) + 1) },
      { label: '', cls: 'acts', render: q => {
          const w = el('div', 'acts');
          w.appendChild(btn('تعديل', 'sec', () => questionForm(d, q, refresh)));
          w.appendChild(btn('حذف', 'danger', async () => {
            if (!confirm('متأكد من حذف السؤال؟')) return;
            try { await rpc('admin_question_delete', { p_id: q.id }); await refresh(); }
            catch (e) { showErr($('err-app'), errAr(e)); }
          }));
          return w;
        } }
    ], rows, 'مفيش أسئلة للوثيقة دي.');
  }
  body.appendChild(addBtn);
  try { await refresh(); } catch (e) { listBox.innerHTML = ''; listBox.appendChild(el('div', 'err', errAr(e))); }
}

function questionForm(d, q, onDone) {
  modal(q ? 'تعديل سؤال' : 'سؤال جديد', (body) => {
    const prompt = field(body, 'السؤال', textarea(q ? q.prompt : '', 3));
    const choices = field(body, 'الاختيارات — اختيار في كل سطر', textarea(q && Array.isArray(q.choices) ? q.choices.join('\n') : '', 4));
    const answer = field(body, 'رقم الإجابة الصح (١، ٢، ٣…)', input('number', q && q.answer_index != null ? Number(q.answer_index) + 1 : 1));
    const order = field(body, 'الترتيب', input('number', q ? q.order_index : 0));
    const level = field(body, 'المستوى (اختياري)', input('text', q && q.level ? q.level : ''));
    const exp = field(body, 'الشرح (اختياري)', textarea(q ? (q.explanation || '') : '', 2));
    const err = el('div', 'err'); err.hidden = true; body.appendChild(err);
    const save = btn('حفظ', '', async () => {
      showErr(err, '');
      const ch = choices.value.split('\n').map(s => s.trim()).filter(Boolean);
      if (!ch.length) { showErr(err, 'اكتب اختيار واحد على الأقل.'); return; }
      const ai = Number(answer.value || 1) - 1;
      if (ai < 0 || ai >= ch.length) { showErr(err, 'رقم الإجابة لازم يكون بين ١ و' + ch.length + '.'); return; }
      save.disabled = true;
      try {
        await rpc('admin_question_save', {
          p_id: q ? q.id : null,
          p_doc_id: d.id,
          p_order: Number(order.value || 0),
          p_prompt: (prompt.value || '').trim(),
          p_choices: ch,
          p_answer: ai,
          p_explanation: (exp.value || '').trim() || null,
          p_status: 'published',
          p_level: (level.value || '').trim() || null
        });
        closeModal();
        toast('اتحفظ السؤال');
        if (onDone) await onDone();
      } catch (e) {
        showErr(err, errAr(e));
        save.disabled = false;
      }
    });
    body.appendChild(save);
  });
}

SCREENS.docs = async (host) => {
  const docs = await rpc('admin_docs_list');
  host.innerHTML = '';
  const head = el('div', 'row');
  head.style.justifyContent = 'space-between';
  head.appendChild(btn('وثيقة جديدة', '', () => docForm(null)));
  head.appendChild(btn('تحديث', 'sec', () => go('docs')));
  const c = card('وثائق المنهج', head);
  const box = el('div'); box.style.marginTop = '6px'; c.appendChild(box);
  const statusPill = (d) => d.status === 'published' ? pill('منشور', 'ok') : pill('مسودة', 'warn');
  const reviewPill = (d) => d.review_state === 'approved' ? pill('موافق عليه', 'ok')
    : (d.review_state === 'rejected' ? pill('مرفوض', 'bad') : pill('مستني', 'warn'));
  table(box, [
    { label: 'العنوان', render: d => d.title },
    { label: 'slug', cls: 'mono', render: d => d.slug },
    { label: 'المستوى', render: d => d.level == null ? '—' : String(d.level) },
    { label: 'الحالة', render: statusPill },
    { label: 'المراجعة', render: reviewPill },
    { label: 'أوامر', cls: 'acts', render: d => {
        const w = el('div', 'acts');
        w.appendChild(btn('تعديل', 'sec', () => docForm(d)));
        w.appendChild(btn('الأسئلة', 'sec', () => questionsModal(d)));
        w.appendChild(btn(d.status === 'published' ? 'إلغاء النشر' : 'نشر', 'sec', async () => {
          try { await rpc('admin_publish', { p_kind: 'doc', p_id: d.id, p_on: d.status !== 'published' }); await go('docs'); }
          catch (e) { showErr($('err-app'), errAr(e)); }
        }));
        w.appendChild(btn('حذف', 'danger', async () => {
          if (!confirm('متأكد إنك عايز تحذف الوثيقة «' + d.title + '»؟ الحذف ده أرشفة، مش مسح نهائي.')) return;
          try { await rpc('admin_soft_delete', { p_kind: 'doc', p_id: d.id }); toast('اتحذفت'); await go('docs'); }
          catch (e) { showErr($('err-app'), errAr(e)); }
        }));
        w.appendChild(btn(d.review_state === 'approved' ? 'إلغاء الموافقة' : 'موافقة', 'sec', async () => {
          try {
            await rpc('admin_review', { p_kind: 'doc', p_id: d.id, p_state: d.review_state === 'approved' ? 'pending' : 'approved' });
            await go('docs');
          } catch (e) { showErr($('err-app'), errAr(e)); }
        }));
        return w;
      } }
  ], docs, 'مفيش وثائق.');
  host.appendChild(c);
};

/* ============ تحديد متعدد لقسم المنهج (تابات → كتب → وثائق) ============
   التحديد بيتحفظ في PICK، فبيفضل موجود وانت بتتنقل بين الشاشات أو بتفلتر.
   كل عملية جماعية بتتنفذ عنصر عنصر (runBatch): لو عنصر فشل الباقي بيكمّل،
   والتقرير في الآخر بيقول إيه اللي نجح وإيه اللي فشل وليه.
   ==================================================================== */
const PICK = {
  tabs: new Set(), books: new Set(), docs: new Set(),
  label: { tabs: new Map(), books: new Map(), docs: new Map() }
};
const CUR = { tabs: new Map(), books: new Map(), docs: new Map() };
let pickFilter = '';

function pickCount() { return PICK.tabs.size + PICK.books.size + PICK.docs.size; }
function pluralCount(n, one, few, many) { return n === 1 ? one : (n >= 2 && n <= 10 ? n + ' ' + few : n + ' ' + many); }
function pickClear() {
  PICK.tabs.clear(); PICK.books.clear(); PICK.docs.clear();
  PICK.label = { tabs: new Map(), books: new Map(), docs: new Map() };
}
function pickSet(kind, id, on, label) {
  if (!PICK[kind] || !id) return;
  if (on) { PICK[kind].add(id); if (label) PICK.label[kind].set(id, label); }
  else { PICK[kind].delete(id); PICK.label[kind].delete(id); }
}
function pickName(kind, id) { return PICK.label[kind].get(id) || id; }
function pickSummary() {
  const p = [];
  if (PICK.tabs.size) p.push(pluralCount(PICK.tabs.size, 'مادة واحدة', 'مواد', 'مادة'));
  if (PICK.books.size) p.push(pluralCount(PICK.books.size, 'كتاب واحد', 'كتب', 'كتابًا'));
  if (PICK.docs.size) p.push(pluralCount(PICK.docs.size, 'وثيقة واحدة', 'وثائق', 'وثيقة'));
  return p.join(' · ');
}

/* أخطاء السيرفر → كلام مفهوم */
const ERR_AR = {
  'student_code_here': 'ده كود دخول طالب، مش كود مكافأة. الدخول بكودك من شاشة الدخول، وكود المكافأة بيبدأ بـGOLD- أو XP-',
  'code_not_found': 'الكود مش موجود — راجع الحروف',
  'code_inactive': 'الكود مش شغّال',
  'code_expired': 'الكود انتهت مدته',
  'code_used_up': 'الكود خلص — وصل لآخر عدد استخدامات',
  'already_used': 'الطالب ده استخدم الكود قبل كده',
  'not_your_class': 'الكود مش لطالب من فصل المعلم صاحبه',
  'student_inactive': 'حساب الطالب مش مفعّل',
  'missing_code': 'اكتب الكود الأول',
  'missing_class': 'اختار الفصل',
  'missing_scope': 'اختار معلم أو فصل — الكود لازم يبقى مربوط بحاجة',
  'below_used': 'القيمة أو عدد المستخدمين أقل من اللي اتحقق فعلاً — كبّرها أو سيبها زي ما هي',
  'bad_amount': 'القيمة لازم رقم أكبر من صفر',
  'bad_max_uses': 'أقصى عدد استخدامات لازم من ١ لـ١٠٠٠٠٠',
  'bad_expiry': 'تاريخ الانتهاء لازم يكون في المستقبل',
  'class_not_found': 'الفصل مش موجود',
  'not_found': 'مش موجود — يمكن اتحذف قبل كده',
  'doc_not_found': 'الوثيقة مش موجودة في القاعدة',
  'tab_not_found': 'المادة مش موجودة',
  'missing_name': 'الاسم فاضي',
  'missing_id': 'المعرّف فاضي',
  'bad_kind': 'نوع العملية مش مدعوم',
  'bad_level': 'المستوى لازم من ١ لـ١٠',
  'not_admin': 'مش مسموح — لازم حساب إدارة',
  'not_signed_in': 'الجلسة خلصت — سجّل دخول تاني',
  'permission denied': 'مش مسموح بالصلاحية دي',
  'not_teacher': 'الصلاحية دي للمعلم صاحب الفصل بس',
  'not_your_class': 'الفصل ده مش بتاعك',
  'failed to fetch': 'الشبكة قطعت — جرّب تاني',
  'could not find the function': 'الدالة دي لسه مش موجودة على القاعدة — محتاجة migration يتنفذ الأول',
  'pgrst202': 'الدالة دي لسه مش موجودة على القاعدة — محتاجة migration يتنفذ الأول',
  'schema cache': 'القاعدة اتحدّثت — حدّث الصفحة وجرّب تاني'
};
function errAr(e) {
  const raw = String((e && (e.message || e.error_description)) || e || '').trim();
  if (!raw) return 'فشل';
  const low = raw.toLowerCase();
  const key = Object.keys(ERR_AR).find(k => low.indexOf(k) >= 0);
  if (key) return ERR_AR[key];
  return raw.length > 90 ? raw.slice(0, 90) + '…' : raw;
}

/* صندوق تحديد (checkbox) — kind: tabs|books|docs */
function pickBox(kind, id, on, label, asChip) {
  const w = el('label', 'pickbox' + (asChip ? ' chip' : ''));
  const i = el('input');
  i.type = 'checkbox';
  i.checked = !!on;
  i.dataset.pick = kind;
  i.dataset.id = id;
  i.dataset.label = label || id;
  w.appendChild(i);
  if (asChip) w.appendChild(el('span', 'chiptxt', label || id));
  return w;
}
function syncPickBoxes() {
  const host = $('screen');
  if (!host) return;
  host.querySelectorAll('input[data-pick]').forEach(i => {
    const set = PICK[i.dataset.pick];
    i.checked = !!(set && set.has(i.dataset.id));
    const chip = i.closest('.chip');
    if (chip) chip.classList.toggle('on', i.checked);
  });
}

/* شريط الإجراءات — بيظهر بس لما في حاجة محددة */
function drawPickBar() {
  const host = $('screen');
  let bar = $('pickbar');
  const n = pickCount();
  if (!n || !host) {
    if (bar && bar.parentNode) bar.parentNode.removeChild(bar);
    document.body.classList.remove('has-pickbar');
    return;
  }
  if (!bar) { bar = el('div', 'pickbar on'); bar.id = 'pickbar'; host.appendChild(bar); }
  bar.innerHTML = '';
  bar.className = 'pickbar on';
  document.body.classList.add('has-pickbar');
  const inner = el('div', 'pickbar-in');
  const cRow = el('div', 'pickcount');
  cRow.appendChild(el('span', null, 'محدد'));
  cRow.appendChild(el('b', null, String(n)));
  if (pickSummary()) cRow.appendChild(el('span', 'picksum', pickSummary()));
  inner.appendChild(cRow);
  const acts = el('div', 'pickacts');
  acts.appendChild(btn('نشر', 'sec', () => pickPublish(true)));
  acts.appendChild(btn('إلغاء النشر', 'sec', () => pickPublish(false)));
  acts.appendChild(btn('نقل لمادة تانية', 'sec', pickMove));
  acts.appendChild(btn('حذف', 'danger', pickDelete));
  inner.appendChild(acts);
  const links = el('div', 'picklinks');
  links.appendChild(btn('تحديد الكل', 'sec', pickSelectAll));
  links.appendChild(btn('إلغاء التحديد', 'sec', () => { pickClear(); syncPickBoxes(); drawPickBar(); }));
  inner.appendChild(links);
  if (pickFilter.trim()) inner.appendChild(el('div', 'hint', 'الفلتر شغّال — «تحديد الكل» بيحدد المعروض بس.'));
  bar.appendChild(inner);
}

function pickSelectAll() {
  const host = $('screen');
  if (!host) return;
  host.querySelectorAll('.tabcard').forEach(cardEl => {
    if (cardEl.hidden) return;
    const tIn = cardEl.querySelector('input[data-pick="tabs"]');
    if (tIn) pickSet('tabs', tIn.dataset.id, true, tIn.dataset.label);
    cardEl.querySelectorAll('.bookrow').forEach(row => {
      if (row.hidden) return;
      const bIn = row.querySelector('input[data-pick="books"]');
      if (bIn) pickSet('books', bIn.dataset.id, true, bIn.dataset.label);
      row.querySelectorAll('input[data-pick="docs"]').forEach(dIn => {
        const chip = dIn.closest('.chip');
        if (chip && chip.hidden) return;
        pickSet('docs', dIn.dataset.id, true, dIn.dataset.label);
      });
    });
  });
  syncPickBoxes();
  drawPickBar();
}

/* ---------- بيانات العناصر المحددة (من آخر تحميل للشاشة) ---------- */
function docRowOf(slug) { const x = CUR.docs.get(slug); return x ? x.row : null; }
function docRef(d) {
  if (typeof d === 'string') return { slug: d, title: d, exists: true };
  return { slug: d.slug || d.doc_id || d.id, title: d.title, exists: d.exists !== false };
}
function bookDocsSlugs(b) { return (b.docs || []).map(d => docRef(d).slug).filter(Boolean); }

function pickPublish(on) {
  const jobs = [];
  [...PICK.tabs].forEach(id => {
    const t = CUR.tabs.get(id);
    if (!t) return;
    jobs.push({
      kind: 'tabs', id: id, label: 'مادة · ' + pickName('tabs', id),
      run: () => rpc('admin_curriculum_tab_save', {
        p_id: t.id, p_name: t.name, p_sub: t.sub || null, p_icon: t.icon || null,
        p_sort: num(t.sort), p_active: !!on
      })
    });
  });
  [...PICK.books].forEach(id => {
    const rec = CUR.books.get(id);
    if (!rec) return;
    const b = rec.b;
    jobs.push({
      kind: 'books', id: id, label: 'كتاب · ' + pickName('books', id),
      run: () => rpc('admin_curriculum_book_save', {
        p_id: b.id, p_tab: b.tab || rec.tabId, p_name: b.name, p_sub: b.sub || null,
        p_icon: b.icon || null, p_note: b.note || null, p_is_ref: !!b.is_ref,
        p_sort: num(b.sort), p_active: !!on, p_docs: bookDocsSlugs(b),
        p_pdf_url: b.pdf_url || null
      })
    });
  });
  [...PICK.docs].forEach(slug => {
    jobs.push({
      kind: 'docs', id: slug, label: 'وثيقة · ' + pickName('docs', slug),
      run: async () => {
        const row = docRowOf(slug);
        if (!row || !row.id) throw new Error('doc_not_found');
        await rpc('admin_publish', { p_kind: 'doc', p_id: row.id, p_on: !!on });
      }
    });
  });
  if (!jobs.length) { toast('مفيش عناصر محددة', true); return; }
  runBatch(on ? 'نشر المحدد' : 'إلغاء نشر المحدد', jobs);
}

function pickMove() {
  const tabs = [...CUR.tabs.values()];
  const bookIds = [...PICK.books], docSlugs = [...PICK.docs];
  if (!bookIds.length && !docSlugs.length) {
    toast('المواد نفسها مش بتتنقل — التابات هي المواد. حدّد كتب أو وثائق.', true);
    return;
  }
  if (!tabs.length) { toast('مفيش مواد تتنقل ليها', true); return; }
  modal('نقل لمادة تانية', (body) => {
    const parts = [];
    if (bookIds.length) parts.push(pluralCount(bookIds.length, 'كتاب واحد', 'كتب', 'كتابًا'));
    if (docSlugs.length) parts.push(pluralCount(docSlugs.length, 'وثيقة واحدة', 'وثائق', 'وثيقة'));
    body.appendChild(el('div', 'hint',
      'هتنقل ' + parts.join(' و') + '. '
      + 'الكتاب بيغيّر تبويبه (مع الاحتفاظ بوثائقه)، والوثيقة بتغيّر مادتها (docs.subject) لاسم المادة المختارة.'));
    const sel = select(tabs.map(t => t.id), tabs[0].id, Object.fromEntries(tabs.map(t => [t.id, t.name + (t.sub ? ' — ' + t.sub : '')])));
    field(body, 'المادة الهدف', sel);
    const err = el('div', 'err'); err.hidden = true; body.appendChild(err);
    body.appendChild(btn('انقل', '', async () => {
      const target = tabs.find(t => t.id === sel.value);
      if (!target) { showErr(err, 'اختار مادة'); return; }
      closeModal();
      const jobs = [];
      bookIds.forEach(id => {
        const rec = CUR.books.get(id);
        if (!rec) return;
        const b = rec.b;
        jobs.push({
          kind: 'books', id: id, label: 'كتاب · ' + pickName('books', id),
          run: () => rpc('admin_curriculum_book_save', {
            p_id: b.id, p_tab: target.id, p_name: b.name, p_sub: b.sub || null,
            p_icon: b.icon || null, p_note: b.note || null, p_is_ref: !!b.is_ref,
            p_sort: num(b.sort), p_active: b.active !== false, p_docs: bookDocsSlugs(b),
            p_pdf_url: b.pdf_url || null
          })
        });
      });
      docSlugs.forEach(slug => {
        jobs.push({
          kind: 'docs', id: slug, label: 'وثيقة · ' + pickName('docs', slug),
          run: async () => {
            const row = docRowOf(slug);
            if (!row || !row.id) throw new Error('doc_not_found');
            await rpc('admin_doc_save', { p_id: row.id, p_subject: target.name });
          }
        });
      });
      runBatch('نقل لمادة «' + target.name + '»', jobs);
    }));
  });
}

function pickDelete() {
  const tabIds = [...PICK.tabs], bookIds = [...PICK.books], docSlugs = [...PICK.docs];
  const total = tabIds.length + bookIds.length + docSlugs.length;
  if (!total) return;
  const line = (head, names, tail) => {
    const li = el('li');
    li.appendChild(el('b', null, head));
    li.appendChild(el('span', null, names));
    li.appendChild(el('span', 'delexp', tail));
    return li;
  };
  const namesOf = (kind, ids) => {
    const shown = ids.slice(0, 6).map(id => pickName(kind, id));
    return shown.join('، ') + (ids.length > 6 ? ' وكمان ' + (ids.length - 6) + ' تاني' : '');
  };
  modal('تأكيد الحذف', (body) => {
    body.appendChild(el('div', 'hint', 'راجع الأرقام واللي هيتمسح بالظبط قبل التنفيذ.'));
    const ul = el('ul', 'delgroup');
    if (tabIds.length) ul.appendChild(line(pluralCount(tabIds.length, 'مادة واحدة', 'مواد', 'مادة') + ': ', namesOf('tabs', tabIds), 'حذف نهائي — وبيمسح معاها كل كتبها وربط وثائقها. الوثائق نفسها مش بتتمسح.'));
    if (bookIds.length) ul.appendChild(line(pluralCount(bookIds.length, 'كتاب واحد', 'كتب', 'كتابًا') + ': ', namesOf('books', bookIds), 'حذف نهائي — وربط وثائقه بيتشال. الوثائق نفسها مش بتتمسح.'));
    if (docSlugs.length) ul.appendChild(line(pluralCount(docSlugs.length, 'وثيقة واحدة', 'وثائق', 'وثيقة') + ': ', namesOf('docs', docSlugs), 'أرشفة مش مسح نهائي — وأسئلتها بتتأرشف معاها.'));
    body.appendChild(ul);
    body.appendChild(el('div', 'delwarn', 'الإجمالي: ' + pluralCount(total, 'عنصر واحد', 'عناصر', 'عنصرًا') + '. العملية دي مش هتتراجع من اللوحة.'));
    const okBox = el('label', 'pickbox');
    const okIn = el('input'); okIn.type = 'checkbox';
    okBox.appendChild(okIn);
    okBox.appendChild(el('span', null, 'راجعت العدد واللي هيتمسح'));
    body.appendChild(okBox);
    const del = btn('احذف ' + pluralCount(total, 'عنصر واحد', 'عناصر', 'عنصرًا'), 'danger', async () => {
      closeModal();
      const jobs = [];
      tabIds.forEach(id => jobs.push({
        kind: 'tabs', id: id, label: 'مادة · ' + pickName('tabs', id),
        run: () => rpc('admin_curriculum_tab_delete', { p_id: id })
      }));
      bookIds.forEach(id => jobs.push({
        kind: 'books', id: id, label: 'كتاب · ' + pickName('books', id),
        run: () => rpc('admin_curriculum_book_delete', { p_id: id })
      }));
      docSlugs.forEach(slug => jobs.push({
        kind: 'docs', id: slug, label: 'وثيقة · ' + pickName('docs', slug),
        run: async () => {
          const row = docRowOf(slug);
          if (!row || !row.id) throw new Error('doc_not_found');
          await rpc('admin_soft_delete', { p_kind: 'doc', p_id: row.id });
        }
      }));
      runBatch('حذف المحدد', jobs);
    });
    del.disabled = true;
    okIn.onchange = () => { del.disabled = !okIn.checked; };
    body.appendChild(del);
  });
}

/* ---------- منفّذ العمليات الجماعية + تقرير ---------- */
async function runBatch(title, jobs) {
  if (!jobs.length) return;
  let ui = null;
  modal(title, (body) => {
    body.appendChild(el('div', 'hint', 'بتنفّذ عنصر عنصر. لو عنصر فشل الباقي بيكمّل، والتقرير تحت.'));
    const list = el('div', 'batchlist');
    const rows = jobs.map(j => {
      const row = el('div', 'batchrow');
      const stat = el('span', 'bstat wait', '•');
      const name = el('span', 'bname', j.label);
      const msg = el('span', 'bmsg', '');
      row.appendChild(stat); row.appendChild(name); row.appendChild(msg);
      list.appendChild(row);
      return { stat: stat, msg: msg };
    });
    body.appendChild(list);
    ui = { rows: rows, done: el('div', 'batchdone'), fails: el('div', 'batchfails'), foot: el('div', 'batchfoot') };
    body.appendChild(ui.done);
    body.appendChild(ui.fails);
    body.appendChild(ui.foot);
  });
  let ok = 0;
  const fails = [];
  for (let i = 0; i < jobs.length; i++) {
    const j = jobs[i], r = ui.rows[i];
    r.stat.className = 'bstat run'; r.stat.textContent = '…';
    try {
      await j.run();
      r.stat.className = 'bstat ok'; r.stat.textContent = '✓';
      ok++;
      pickSet(j.kind, j.id, false);
    } catch (e) {
      const why = errAr(e);
      r.stat.className = 'bstat bad'; r.stat.textContent = '✕';
      r.msg.textContent = why;
      fails.push(j.label + ' — ' + why);
    }
  }
  ui.done.textContent = 'نجح ' + ok + ' من ' + jobs.length + (fails.length ? ' · فشل ' + fails.length : '');
  ui.done.style.color = fails.length ? 'var(--danger)' : 'var(--ok)';
  if (fails.length) {
    ui.fails.appendChild(el('div', 'hint', 'اللي فشل (فضل محدد عشان تعيده):'));
    const ul = el('ul', 'delgroup');
    fails.forEach(f => ul.appendChild(el('li', null, f)));
    ui.fails.appendChild(ul);
  }
  ui.foot.appendChild(btn('تمام', '', async () => { closeModal(); await go('books'); }));
  drawPickBar();
}

SCREENS.books = async (host) => {
  const [tabs, allDocs] = await Promise.all([
    rpc('admin_curriculum'),
    rpc('admin_docs_list').catch(() => [])
  ]);
  const docBySlug = new Map();
  (allDocs || []).forEach(d => { if (d && d.slug) docBySlug.set(d.slug, d); });

  CUR.tabs.clear(); CUR.books.clear(); CUR.docs.clear();
  (tabs || []).forEach(t => CUR.tabs.set(t.id, t));
  (tabs || []).forEach(t => (t.books || []).forEach(b => CUR.books.set(b.id, { b: b, tabId: t.id })));
  (tabs || []).forEach(t => (t.books || []).forEach(b => (b.docs || []).forEach(d => {
    const r = docRef(d);
    if (r.slug) CUR.docs.set(r.slug, { row: docBySlug.get(r.slug) || null, title: r.title || r.slug });
  })));

  host.innerHTML = '';
  const tabList = tabs || [];
  const totalBooks = tabList.reduce((n, t) => n + (t.books || []).length, 0);
  const totalLinks = tabList.reduce((n, t) => n + (t.books || []).reduce((m, b) => m + (b.docs || []).length, 0), 0);

  const top = el('div', 'stat-grid');
  top.appendChild(statBox('تبويبات', tabList.length));
  top.appendChild(statBox('كتب', totalBooks));
  top.appendChild(statBox('روابط', totalLinks));
  host.appendChild(top);

  const searchCard = card(null);
  const q = input('text', pickFilter, 'ابحث في المواد والكتب والوثائق…');
  q.id = 'pick-search';
  q.style.width = '100%';
  searchCard.appendChild(q);
  searchCard.appendChild(el('div', 'hint', 'التحديد بيتحفظ وانت بتتنقل بين الشاشات وبين الفلاتر.'));
  host.appendChild(searchCard);

  const emptyEl = el('div', 'muted', '');
  emptyEl.hidden = true;
  emptyEl.style.marginTop = '10px';

  tabList.forEach(t => {
    const cardEl = el('div', 'card tabcard');
    cardEl.dataset.search = [t.name, t.sub, t.id].filter(Boolean).join(' ').toLowerCase();
    const head = el('div', 'tabhead');
    head.appendChild(pickBox('tabs', t.id, PICK.tabs.has(t.id), t.name));
    const tt = el('div', 'tabtitle');
    tt.appendChild(el('div', 'bkname', t.name + (t.sub ? ' — ' + t.sub : '')));
    tt.appendChild(el('div', 'hint', 'مادة · ' + (t.books || []).length + ' كتاب'));
    head.appendChild(tt);
    const right = el('div', 'row');
    right.appendChild(t.active ? pill('منشورة', 'ok') : pill('مش منشورة', 'warn'));
    right.appendChild(btn('كتاب جديد', '', () => bookForm(null, t)));
    head.appendChild(right);
    cardEl.appendChild(head);

    (t.books || []).forEach(b => {
      const row = el('div', 'bookrow');
      const docs = b.docs || [];
      row.dataset.search = [b.name, b.sub, b.note, b.id].filter(Boolean).join(' ').toLowerCase();
      const bhead = el('div', 'bookhead');
      bhead.appendChild(pickBox('books', b.id, PICK.books.has(b.id), b.name));
      const bt = el('div', 'booktitle');
      bt.appendChild(el('div', 'bkname', b.name || b.id));
      if (b.sub) bt.appendChild(el('div', 'hint', b.sub));
      bhead.appendChild(bt);
      const meta = el('div', 'bookmeta');
      if (b.cover_url) {
        const im = el('img', 'bkcover');
        im.src = b.cover_url;
        im.alt = '';
        im.title = 'غلاف الكتاب';
        meta.appendChild(im);
      }
      meta.appendChild(pill(docs.length + ' وثيقة', docs.length ? '' : 'bad'));
      meta.appendChild(b.active ? pill('منشور', 'ok') : pill('مش منشور', 'warn'));
      if (b.pdf_url) meta.appendChild(pill('PDF', 'ok'));
      if (b.is_ref) meta.appendChild(pill('مرجعي', ''));
      meta.appendChild(btn('تعديل', 'sec', () => bookForm(b, t)));
      bhead.appendChild(meta);
      row.appendChild(bhead);

      const chips = el('div', 'docchips');
      if (!docs.length) chips.appendChild(el('div', 'muted', 'مفيش وثائق مربوطة.'));
      docs.forEach(d => {
        const ref = docRef(d);
        const slug = ref.slug;
        if (!slug) return;
        const rowDoc = docBySlug.get(slug);
        const label = ref.title || (rowDoc && rowDoc.title) || slug;
        const chip = pickBox('docs', slug, PICK.docs.has(slug), label, true);
        chip.dataset.search = (label + ' ' + slug).toLowerCase();
        if (PICK.docs.has(slug)) chip.classList.add('on');
        if (ref.exists === false || !rowDoc) { chip.classList.add('gone'); chip.title = 'الوثيقة مش موجودة في القاعدة'; }
        else if (rowDoc.status !== 'published') { chip.classList.add('draft'); chip.title = 'مسودة — مش منشورة'; }
        chips.appendChild(chip);
      });
      row.appendChild(chips);
      cardEl.appendChild(row);
    });
    if (!(t.books || []).length) cardEl.appendChild(el('div', 'muted', 'مفيش كتب في التبويب ده.'));
    host.appendChild(cardEl);
  });

  host.appendChild(emptyEl);

  function applyPickFilter() {
    const term = (pickFilter || '').trim().toLowerCase();
    let shownTabs = 0;
    host.querySelectorAll('.tabcard').forEach(cardEl => {
      const tabHit = !term || (cardEl.dataset.search || '').indexOf(term) >= 0;
      let anyBook = false;
      cardEl.querySelectorAll('.bookrow').forEach(row => {
        const bookHit = !term || (row.dataset.search || '').indexOf(term) >= 0;
        let anyDoc = false;
        row.querySelectorAll('.chip').forEach(chip => {
          const show = !term || bookHit || (chip.dataset.search || '').indexOf(term) >= 0;
          chip.hidden = !show;
          if (show) anyDoc = true;
        });
        const showRow = !term || tabHit || bookHit || anyDoc;
        row.hidden = !showRow;
        if (showRow) anyBook = true;
      });
      const showCard = !term || tabHit || anyBook;
      cardEl.hidden = !showCard;
      if (showCard) shownTabs++;
    });
    emptyEl.hidden = !(term && !shownTabs);
    emptyEl.textContent = 'مفيش نتايج لـ«' + pickFilter.trim() + '».';
  }

  q.oninput = () => { pickFilter = q.value; applyPickFilter(); drawPickBar(); };

  if (!host._pickBound) {
    host._pickBound = true;
    host.addEventListener('change', (e) => {
      const t = e.target;
      if (!t || t.type !== 'checkbox' || !t.dataset || !t.dataset.pick) return;
      pickSet(t.dataset.pick, t.dataset.id, t.checked, t.dataset.label);
      syncPickBoxes();
      drawPickBar();
    });
  }

  applyPickFilter();
  syncPickBoxes();
  drawPickBar();
};

function fmtSize(n){ return n >= 1048576 ? (n/1048576).toFixed(2)+' ميجا' : Math.round(n/1024)+' كيلو'; }
function coverPathFromUrl(u){
  if (!u) return null;
  const k = '/covers/';
  const i = String(u).indexOf(k);
  return i < 0 ? null : String(u).slice(i + k.length).split('?')[0];
}
function loadImageFile(file){
  return new Promise((res, rej) => {
    const url = URL.createObjectURL(file);
    const im = new Image();
    im.onload = () => res({ im: im, url: url });
    im.onerror = () => { URL.revokeObjectURL(url); rej(new Error('الصورة مش مقروءة')); };
    im.src = url;
  });
}
function cvToBlob(cv, type, q){
  return new Promise((res) => { try { cv.toBlob(b => res(b), type, q); } catch (e) { res(null); } });
}
async function compressCover(file){
  const MAXSIDE = 800, LIMIT = 300 * 1024;
  const ld = await loadImageFile(file);
  try {
    let w = ld.im.naturalWidth || ld.im.width, h = ld.im.naturalHeight || ld.im.height;
    const scale = Math.min(1, MAXSIDE / Math.max(w, h));
    w = Math.max(1, Math.round(w * scale)); h = Math.max(1, Math.round(h * scale));
    const cv = document.createElement('canvas');
    cv.width = w; cv.height = h;
    const cx = cv.getContext('2d');
    cx.fillStyle = '#ffffff'; cx.fillRect(0, 0, w, h);
    cx.drawImage(ld.im, 0, 0, w, h);
    let best = null;
    for (const q of [0.82, 0.72, 0.62, 0.52, 0.42]) {
      const bl = await cvToBlob(cv, 'image/webp', q);
      if (!bl) break;
      best = bl;
      if (bl.size <= LIMIT) break;
    }
    if (!best) {
      for (const q of [0.82, 0.72, 0.62, 0.52, 0.42]) {
        const bl = await cvToBlob(cv, 'image/jpeg', q);
        if (!bl) break;
        best = bl;
        if (bl.size <= LIMIT) break;
      }
    }
    if (!best) throw new Error('المتصفح مش قادر يضغط الصورة');
    const isJpeg = best.type && best.type.indexOf('jpeg') >= 0;
    if (file.size <= LIMIT && file.size <= best.size) {
      const ft = file.type || 'image/jpeg';
      return { blob: file, type: ft, ext: ft.indexOf('png') >= 0 ? 'png' : (ft.indexOf('webp') >= 0 ? 'webp' : 'jpg'), w: ld.im.naturalWidth, h: ld.im.naturalHeight, kept: true };
    }
    return { blob: best, type: best.type || (isJpeg ? 'image/jpeg' : 'image/webp'), ext: isJpeg ? 'jpg' : 'webp', w: w, h: h, kept: false };
  } finally { URL.revokeObjectURL(ld.url); }
}

async function bookForm(b, tab) {
  const isNew = !b;
  let allDocs = [];
  try { allDocs = await rpc('admin_docs_list'); } catch (e) { allDocs = []; }
  modal(isNew ? 'كتاب جديد' : 'تعديل كتاب', (body) => {
    const idIn = field(body, 'معرّف الكتاب (إنجليزي)', input('text', isNew ? '' : b.id, 'مثال: ar-g1'));
    idIn.dir = 'ltr';
    if (!isNew) idIn.disabled = true;
    const name = field(body, 'اسم الكتاب', input('text', isNew ? '' : b.name));
    const sub = field(body, 'الوصف', input('text', isNew ? '' : (b.sub || '')));
    const icon = field(body, 'الأيقونة', input('text', isNew ? '' : (b.icon || '')));
    const note = field(body, 'ملاحظة', input('text', isNew ? '' : (b.note || '')));
    const pdf = field(body, 'رابط PDF الشرح (جوجل درايف)', input('text', isNew ? '' : (b.pdf_url || ''), 'https://drive.google.com/file/d/<ID>/view'));
    pdf.dir = 'ltr';
    const pdfState = el('div', 'hint', 'الصق لينك درايف بأي شكل، أو الـID لوحده — هنحوّله لصيغة العرض التلقائي.');
    const pdfBox = el('div');
    pdf.parentNode.after(pdfState);
    pdfState.after(pdfBox);
    const renderPdf = () => {
      const id = driveFileId(pdf.value);
      pdfBox.innerHTML = '';
      if (!id) {
        pdfState.textContent = 'مفيش ملف. الصق لينك درايف أو الـID.';
        return;
      }
      const url = drivePreview(id);
      pdfState.textContent = 'هيتخزن كده: ' + url;
      const badge = el('div', 'hint', 'بحمّل المعاينة...');
      const fr = el('iframe');
      fr.src = url;
      fr.style.width = '100%';
      fr.style.height = '320px';
      fr.style.border = '1px solid var(--line)';
      fr.style.borderRadius = '11px';
      fr.style.marginTop = '6px';
      let done = false;
      const probe = new Image();
      probe.onload = () => { if (done) return; done = true; badge.textContent = 'الملف متاح ✓'; badge.style.color = 'var(--ok)'; };
      probe.onerror = () => { if (done) return; done = true; badge.textContent = 'الملف مش مشارَك — من درايف: مشاركة ← أي حد عنده اللينك ← Viewer'; badge.style.color = 'var(--danger)'; };
      probe.src = 'https://drive.google.com/thumbnail?id=' + id + '&sz=w200';
      setTimeout(() => { if (!done) { done = true; badge.textContent = 'بص على الإطار تحت: لو فاضي أو بيطلب وصول → الملف مش مشارَك (درايف: مشاركة ← أي حد عنده اللينك ← Viewer).'; } }, 6000);
      pdfBox.appendChild(badge);
      pdfBox.appendChild(fr);
    };
    pdf.addEventListener('input', () => { clearTimeout(pdf._t); pdf._t = setTimeout(renderPdf, 500); });
    renderPdf();
    const coverWrap = el('div');
    coverWrap.style.marginTop = '12px';
    body.appendChild(coverWrap);
    let coverUrl = (!isNew && b.cover_url) ? b.cover_url : null;
    const drawCover = () => {
      coverWrap.innerHTML = '';
      const hd = el('div', 'hint', 'غلاف الكتاب');
      hd.style.fontWeight = '700';
      hd.style.color = 'var(--ink)';
      hd.style.marginBottom = '6px';
      coverWrap.appendChild(hd);
      if (isNew) { coverWrap.appendChild(el('div', 'muted', 'احفظ الكتاب الأول، وبعدها ترفع الغلاف من زرار «تعديل».')); return; }
      const row = el('div', 'row');
      row.style.gap = '10px';
      row.style.alignItems = 'flex-start';
      if (coverUrl) {
        const im = el('img');
        im.src = coverUrl;
        im.style.width = '86px'; im.style.height = '120px';
        im.style.objectFit = 'cover'; im.style.borderRadius = '9px';
        im.style.border = '1px solid var(--line)';
        row.appendChild(im);
      } else {
        const ph = el('div', 'muted', 'مفيش غلاف');
        ph.style.width = '86px'; ph.style.height = '120px';
        ph.style.display = 'flex'; ph.style.alignItems = 'center'; ph.style.justifyContent = 'center';
        ph.style.border = '1px dashed var(--line)'; ph.style.borderRadius = '9px';
        ph.style.fontSize = '12px'; ph.style.textAlign = 'center';
        row.appendChild(ph);
      }
      const col = el('div');
      col.style.flex = '1';
      col.style.minWidth = '0';
      const fin = el('input');
      fin.type = 'file';
      fin.accept = 'image/*';
      fin.style.fontSize = '13px';
      const state = el('div', 'hint', coverUrl ? 'الغلاف الحالي محفوظ. اختار صورة تانية لو عايز تغيّره.' : 'اختار صورة (JPG أو PNG أو WebP). هتتصغّر تلقائيًا لأطول ضلع ٨٠٠ بكسل.');
      const prog = el('div', 'hint', '');
      col.appendChild(fin);
      col.appendChild(state);
      col.appendChild(prog);
      const bts = el('div', 'row');
      bts.style.gap = '6px'; bts.style.marginTop = '6px';
      if (coverUrl) {
        bts.appendChild(btn('حذف الغلاف', 'danger', async () => {
          if (!confirm('تحذف غلاف «' + (b.name || b.id) + '»؟ الملف هيتشال من التخزين كمان.')) return;
          try {
            await rpc('admin_book_cover_set', { p_book_id: b.id, p_url: null });
            const p = coverPathFromUrl(coverUrl);
            if (p) { try { await S.sb.storage.from('covers').remove([p]); } catch (e) {} }
            coverUrl = null;
            drawCover();
            toast('اتشال الغلاف');
          } catch (e) { state.textContent = 'فشل الحذف: ' + errText(e); }
        }));
      }
      col.appendChild(bts);
      row.appendChild(col);
      coverWrap.appendChild(row);
      fin.onchange = async () => {
        const f = fin.files && fin.files[0];
        if (!f) return;
        if (!/^image\//.test(f.type || '')) { state.textContent = 'الملف لازم يكون صورة.'; return; }
        prog.textContent = 'بضغط الصورة...';
        fin.disabled = true;
        try {
          const out = await compressCover(f);
          prog.textContent = fmtSize(f.size) + ' ← ' + fmtSize(out.blob.size)
            + (out.kept ? ' (الصورة أصلًا صغيرة، اترفعت زي ما هي)' : ' (' + String(out.type).replace('image/', '') + '، ' + out.w + '×' + out.h + ')');
          const path = b.id + '/' + Date.now() + '.' + out.ext;
          const up = await S.sb.storage.from('covers').upload(path, out.blob, { contentType: out.type, upsert: false });
          if (up && up.error) throw up.error;
          const pub = S.sb.storage.from('covers').getPublicUrl(path);
          const url = pub && pub.data ? pub.data.publicUrl : null;
          if (!url) throw new Error('مفيش رابط عام للملف');
          await rpc('admin_book_cover_set', { p_book_id: b.id, p_url: url });
          if (coverUrl) {
            const old = coverPathFromUrl(coverUrl);
            if (old && old !== path) { try { await S.sb.storage.from('covers').remove([old]); } catch (e) {} }
          }
          coverUrl = url;
          drawCover();
          toast('اتحفظ الغلاف');
        } catch (e) {
          prog.textContent = '';
          state.textContent = 'فشل الرفع: ' + errText(e);
          fin.disabled = false;
        }
      };
    };
    drawCover();

    const sort = field(body, 'الترتيب', input('number', isNew ? 0 : b.sort));
    const isRef = field(body, 'مرجع؟', select(['no', 'yes'], (!isNew && b.is_ref) ? 'yes' : 'no', { no: 'لأ', yes: 'أيوه' }));
    const active = field(body, 'الحالة', select(['yes', 'no'], (isNew || b.active) ? 'yes' : 'no', { yes: 'مفعّل', no: 'مقفول' }));

    body.appendChild(el('div', 'hint', 'الوثائق هي أدوات الكتاب. الأسئلة بتبقى جوّه الوثيقة، مش في الكتاب.'));
    let picked = ((b && b.docs) ? b.docs.map(x => x.slug) : []).slice();
    const chipBox = el('div', 'row'); chipBox.style.flexWrap = 'wrap'; chipBox.style.gap = '6px';
    const addRow = el('div', 'row'); addRow.style.gap = '6px'; addRow.style.marginTop = '6px';
    const sel = el('select');
    sel.style.padding = '10px'; sel.style.border = '1px solid var(--line)'; sel.style.borderRadius = '11px';
    const fillSel = () => {
      sel.innerHTML = '';
      const free = (allDocs || []).filter(d => picked.indexOf(d.slug) < 0);
      if (!free.length) { const o = el('option', null, 'كل الوثائق مربوطة'); o.value = ''; sel.appendChild(o); return; }
      free.forEach(d => { const o = el('option', null, d.title + ' — ' + d.slug); o.value = d.slug; sel.appendChild(o); });
    };
    const draw = () => {
      chipBox.innerHTML = '';
      if (!picked.length) chipBox.appendChild(el('div', 'muted', 'مفيش وثائق مربوطة بالكتاب ده لسه.'));
      picked.forEach((sl) => {
        const d = (allDocs || []).find(x => x.slug === sl);
        const chip = el('span', 'pill ok', (d ? d.title : sl) + ' ✕');
        chip.style.cursor = 'pointer';
        chip.title = 'اضغط للفصل';
        chip.onclick = () => { picked = picked.filter(x => x !== sl); draw(); };
        chipBox.appendChild(chip);
      });
      fillSel();
    };
    body.appendChild(chipBox);
    addRow.appendChild(sel);
    addRow.appendChild(btn('أضف وثيقة', 'sec', () => {
      const v = sel.value;
      if (!v) return;
      if (picked.indexOf(v) < 0) picked.push(v);
      draw();
    }));
    body.appendChild(addRow);
    draw();

    const err = el('div', 'err'); err.hidden = true; body.appendChild(err);
    const save = btn('حفظ', '', async () => {
      showErr(err, '');
      save.disabled = true;
      try {
        await rpc('admin_curriculum_book_save', {
          p_id: (idIn.value || '').trim(),
          p_tab: tab.id,
          p_name: (name.value || '').trim(),
          p_sub: (sub.value || '').trim() || null,
          p_icon: (icon.value || '').trim() || null,
          p_note: (note.value || '').trim() || null,
          p_is_ref: isRef.value === 'yes',
          p_sort: Number(sort.value || 0),
          p_active: active.value === 'yes',
          p_docs: picked,
          p_pdf_url: drivePreview(driveFileId(pdf.value)) || null
        });
        closeModal();
        toast('اتحفظ');
        await go('books');
      } catch (e) {
        showErr(err, errAr(e));
        save.disabled = false;
      }
    });
    body.appendChild(save);
  });
}

/* ===================== أكواد المنح والمكافآت =====================
   الإدارة هي اللي بتصمم الكود وتمنحه لمعلم على فصل معيّن.
   المعلم: بيستلم أكواده، يوزّعها، ويشوف السجل — قراءة فقط، ممنوع يعمل أكواد.
   الطالب: بيستبدل الكود، والتحقق كله على السيرفر.
   ================================================================ */
function grantKindName(k) { return k === 'gold' ? 'ذهب' : (k === 'xp' ? 'نقاط خبرة' : (k || '—')); }
function grantKindPill(k) { return pill(grantKindName(k), k === 'gold' ? 'warn' : 'ok'); }
function grantAmountText(r) { return '+' + num(r.amount) + ' ' + (r.kind === 'gold' ? 'ذهب' : 'XP'); }
function grantUsesText(r) {
  const used = num(r.uses);
  if (r.max_uses == null) return used + ' / غير محدود';
  return used + ' / ' + num(r.max_uses);
}
function grantState(r) {
  if (!r.active) return pill('موقوف', 'bad');
  if (r.expires_at && new Date(r.expires_at).getTime() <= Date.now()) return pill('منتهي', 'warn');
  if (r.max_uses != null && num(r.uses) >= num(r.max_uses)) return pill('خلص', 'warn');
  return pill('شغّال', 'ok');
}
function grantExpiryText(v) { return v ? fmtDate(v) : '—'; }
/* السيرفر لسه مش عارف الباراميتر (القاعدة من غير v36)؟ */
function paramMissing(e) {
  const m = String((e && e.message) || e);
  return /p_teacher_id|PGRST202|Could not find the function|does not exist|schema cache/i.test(m);
}
async function copyText(t) {
  const s = String(t || '');
  if (!s) return;
  try { await navigator.clipboard.writeText(s); toast('اتنسخ: ' + s); }
  catch (e) {
    const ta = el('textarea'); ta.value = s; ta.style.position = 'fixed'; ta.style.opacity = '0';
    document.body.appendChild(ta); ta.select();
    try { document.execCommand('copy'); toast('اتنسخ: ' + s); } catch (e2) { toast('انسخه بإيدك: ' + s, true); }
    document.body.removeChild(ta);
  }
}

function grantCodeModal(res) {
  modal('كود المكافأة جاهز', (body) => {
    const scopeTxt = res.class_id
      ? 'وشغّال على الفصل اللي اخترته بس.'
      : (res.teacher_id ? 'وشغّال على فصول المعلم المسؤول بس.' : 'وشغّال على الفصل اللي اخترته بس.');
    body.appendChild(el('div', 'hint', 'ده كود مكافأة — مش كود دخول الطالب. ابعته للمعلم أو وزّعه على الطلاب، ' + scopeTxt));
    const box = el('div', 'codebox');
    box.appendChild(el('div', 'mono codetext', res.code));
    body.appendChild(box);
    const meta = el('div', 'row');
    meta.style.marginTop = '10px';
    meta.appendChild(grantKindPill(res.kind));
    meta.appendChild(pill(grantAmountText(res)));
    if (res.max_uses != null) meta.appendChild(pill('لحد ' + res.max_uses + ' طالب'));
    else meta.appendChild(pill('من غير حد'));
    if (res.expires_at) meta.appendChild(pill('ينتهي ' + fmtDate(res.expires_at)));
    body.appendChild(meta);
    const row = el('div', 'row');
    row.style.marginTop = '14px';
    row.appendChild(btn('انسخ الكود', '', () => copyText(res.code)));
    row.appendChild(btn('تمام', 'sec', () => { closeModal(); go('codes'); }));
    body.appendChild(row);
  });
}

/* تعديل كود مكافأة موجود — نفس توقيع admin_grant_code_update */
function grantCodeEdit(r, classes) {
  modal('تعديل كود ' + (r.code || ''), (body) => {
    const grid = el('div', 'grid2');
    body.appendChild(grid);
    const mk = (label, node) => {
      const f = el('div', 'field');
      f.appendChild(el('label', null, label));
      f.appendChild(node);
      grid.appendChild(f);
      return node;
    };

    const teachers = [];
    const seenT = {};
    (classes || []).forEach(c => {
      if (c.teacher_id && !seenT[c.teacher_id]) { seenT[c.teacher_id] = 1; teachers.push({ id: c.teacher_id, name: c.teacher_name || c.teacher_id }); }
    });
    const teacherLabels = { '': 'كل المعلمين' };
    teachers.forEach(t => { teacherLabels[t.id] = t.name; });
    const teacherSel = select([''].concat(teachers.map(t => t.id)), r.teacher_id || '', teacherLabels);

    const classSel = el('select');
    classSel.style.padding = '10px';
    classSel.style.border = '1px solid var(--line)';
    classSel.style.borderRadius = '11px';
    const fillClasses = (keep) => {
      classSel.innerHTML = '';
      const tid = teacherSel.value;
      if (tid) {
        const any = el('option', null, 'كل فصول المعلم (من غير فصل محدد)');
        any.value = '';
        classSel.appendChild(any);
      }
      (classes || []).filter(c => !c.archived && (!tid || c.teacher_id === tid)).forEach(c => {
        const o = el('option', null, (c.class_name || c.name || c.class_id) + (c.teacher_name ? (' — ' + c.teacher_name) : ''));
        o.value = c.class_id;
        classSel.appendChild(o);
      });
      if (keep) classSel.value = keep;
      if (!classSel.value && classSel.options.length) classSel.selectedIndex = 0;
    };
    fillClasses(r.class_id || '');
    teacherSel.onchange = () => fillClasses('');

    const amountIn = input('number', r.amount == null ? 1 : r.amount);
    amountIn.min = '1';
    const maxIn = input('number', r.max_uses == null ? '' : r.max_uses);
    maxIn.placeholder = 'سيبه فاضي = غير محدود';
    const expIn = el('input');
    expIn.type = 'datetime-local';
    if (r.expires_at) {
      const d = new Date(r.expires_at);
      if (isFinite(d.getTime())) {
        const p2 = n => String(n).padStart(2, '0');
        expIn.value = d.getFullYear() + '-' + p2(d.getMonth() + 1) + '-' + p2(d.getDate()) + 'T' + p2(d.getHours()) + ':' + p2(d.getMinutes());
      }
    }
    const noteIn = input('text', r.note || '');
    noteIn.placeholder = 'مثال: مكافأة الواجب';
    const activeSel = select(['1', '0'], r.active ? '1' : '0', { '1': 'شغّال', '0': 'موقوف' });

    mk('المعلم المسؤول (اختياري)', teacherSel);
    mk('الفصل (اختياري لو اخترت معلم)', classSel);
    mk('القيمة', amountIn);
    mk('عدد المستخدمين (اختياري)', maxIn);
    mk('ينتهي في (اختياري)', expIn);
    mk('ملاحظة (اختياري)', noteIn);
    mk('الحالة', activeSel);

    body.appendChild(el('div', 'hint', 'لو الكود اتحقق منه قبل كده، القيمة وعدد المستخدمين ما ينفعش يقلّوا عن المستخدم فعلاً.'));

    const err = el('div', 'err'); err.hidden = true;
    body.appendChild(err);
    const save = btn('حفظ التعديل', '', async () => {
      showErr(err, '');
      const amount = Number(amountIn.value || 0);
      if (!amount || amount < 1) { showErr(err, 'القيمة لازم رقم أكبر من صفر'); return; }
      if (!teacherSel.value && !classSel.value) { showErr(err, 'اختار معلم أو فصل — الكود لازم يبقى مربوط بحاجة'); return; }
      save.disabled = true;
      save.textContent = 'بنحفظ...';
      const noteVal = (noteIn.value || '').trim();
      try {
        await rpc('admin_grant_code_update', {
          p_id: r.id,
          p_amount: amount,
          p_max_uses: maxIn.value ? Number(maxIn.value) : null,
          p_clear_max_uses: !maxIn.value,
          p_expires_at: expIn.value ? new Date(expIn.value).toISOString() : null,
          p_clear_expiry: !expIn.value,
          p_teacher_id: teacherSel.value || null,
          p_clear_teacher: !teacherSel.value,
          p_class_id: classSel.value || null,
          p_clear_class: !classSel.value,
          p_note: noteVal,
          p_active: activeSel.value === '1'
        });
        closeModal();
        toast('اتحفظ التعديل');
        await go('codes');
      } catch (e) {
        showErr(err, notDeployed(e)
          ? 'التعديل محتاج migration v37 تتنفذ على القاعدة الأول (دالة admin_grant_code_update).'
          : errAr(e));
      }
      save.disabled = false;
      save.textContent = 'حفظ التعديل';
    });
    body.appendChild(save);
  });
}

function grantLogModal(title, rows, isAdmin) {
  modal(title, (body) => {
    const box = el('div');
    body.appendChild(box);
    const cols = [
      { label: 'الطالب', render: r => r.student_name || '—' },
      { label: 'الكود', cls: 'mono', render: r => r.code },
      { label: 'اللي خده', render: r => grantAmountText(r) }
    ];
    if (isAdmin) cols.push({ label: 'المعلم', render: r => r.teacher_name || '—' });
    cols.push({ label: 'إمتى', render: r => fmtDate(r.at) });
    table(box, cols, rows || [], 'مفيش استخدامات للكود ده لسه.');
  });
}

async function grantsScreen(host, isAdmin) {
  let codes = [], log = [], classes = [];
  try {
    if (isAdmin) {
      [classes, codes, log] = await Promise.all([
        rpc('admin_grant_classes'), rpc('admin_grant_codes_list'), rpc('admin_grant_redemptions')
      ]);
    } else {
      [codes, log] = await Promise.all([rpc('teacher_grant_codes'), rpc('teacher_grant_redemptions')]);
    }
  } catch (e) {
    host.innerHTML = '';
    const c = card('أكواد المنح');
    c.appendChild(el('div', 'err', 'الميزة دي محتاجة migration_v33_grant_codes.sql يتنفذ على القاعدة الأول.'));
    c.appendChild(el('div', 'hint', 'بعد التنفيذ، الشاشة دي هتشتغل عادي من غير أي تعديل.'));
    host.appendChild(c);
    return;
  }

  host.innerHTML = '';
  const openCodes = (codes || []).filter(r => r.active
    && !(r.expires_at && new Date(r.expires_at).getTime() <= Date.now())
    && (r.max_uses == null || num(r.uses) < num(r.max_uses)));
  const totalUses = (codes || []).reduce((n, r) => n + num(r.uses), 0);
  const top = el('div', 'stat-grid');
  top.appendChild(statBox('أكواد', (codes || []).length));
  top.appendChild(statBox('شغّالة', openCodes.length));
  top.appendChild(statBox('استخدامات', totalUses));
  top.appendChild(statBox('طلبة استخدموا', new Set((log || []).map(r => r.student_name)).size));
  host.appendChild(top);

  /* ---------- فورم الإنشاء: للإدارة بس ---------- */
  if (isAdmin) {
    const form = card('كود مكافأة جديد');
    const grid = el('div', 'grid2');
    form.appendChild(grid);

    const teachers = [];
    const seenT = {};
    (classes || []).forEach(c => {
      if (c.teacher_id && !seenT[c.teacher_id]) { seenT[c.teacher_id] = 1; teachers.push({ id: c.teacher_id, name: c.teacher_name || c.teacher_id }); }
    });
    const classesOf = (tid) => (classes || []).filter(c => c.teacher_id === tid && !c.archived);
    const liveClasses = (classes || []).filter(c => !c.archived);
    const classLabel = (c) => (c.class_name || c.name || c.class_id) + (c.teacher_name ? (' — ' + c.teacher_name) : '');

    /* المعلم المسؤول اختياري: من غيره الفصل بيتختار من كل الفصول */
    const teacherLabels = { '': 'كل المعلمين' };
    teachers.forEach(t => { teacherLabels[t.id] = t.name; });
    const teacherSel = select([''].concat(teachers.map(t => t.id)), '', teacherLabels);
    const classSel = el('select');
    classSel.style.padding = '10px';
    classSel.style.border = '1px solid var(--line)';
    classSel.style.borderRadius = '11px';
    const fillClasses = () => {
      classSel.innerHTML = '';
      const list = teacherSel.value ? classesOf(teacherSel.value) : liveClasses;
      /* ملاحظة: مفيش «كل فصول المعلم» — الدالة admin_grant_code_create بترفض class_id فاضي
         (missing_class)، فالاختيار ده كان بيخلي الإنشاء يفشل دايمًا. الكود لازم يتقفل على فصل. */
      if (!list.length) {
        const op = el('option', null, teacherSel.value ? 'مفيش فصول للمعلم ده' : 'مفيش فصول في النظام');
        op.value = '';
        classSel.appendChild(op);
        return;
      }
      list.forEach(c => {
        const op = el('option', null, classLabel(c));
        op.value = c.class_id;
        classSel.appendChild(op);
      });
    };
    teacherSel.onchange = fillClasses;
    fillClasses();

    const kindSel = select(['gold', 'xp'], 'gold', { gold: 'ذهب', xp: 'نقاط خبرة (XP)' });
    const amountIn = input('number', 10);
    amountIn.min = '1';
    const maxIn = input('number', '');
    maxIn.placeholder = 'سيبه فاضي = غير محدود';
    const expIn = el('input');
    expIn.type = 'datetime-local';
    const noteIn = input('text', '');
    noteIn.placeholder = 'مثال: مكافأة الواجب';

    const mkField = (label, node) => {
      const f = el('div', 'field');
      f.appendChild(el('label', null, label));
      f.appendChild(node);
      grid.appendChild(f);
    };
    mkField('المعلم المسؤول (اختياري)', teacherSel);
    mkField('الفصل', classSel);
    mkField('نوع المنحة', kindSel);
    mkField('القيمة', amountIn);
    mkField('عدد المستخدمين (اختياري)', maxIn);
    mkField('ينتهي في (اختياري)', expIn);
    mkField('ملاحظة (اختياري)', noteIn);
    form.appendChild(el('div', 'hint', 'لو اخترت معلم، قايمة الفصول بتتقلّص على فصوله. لازم تختار فصل — الكود بيتقفل على الفصل اللي تختاره، وكل طالب في الفصل ده يستخدمه مرة واحدة.'));

    const err = el('div', 'err'); err.hidden = true;
    form.appendChild(err);
    const actions = el('div', 'row');
    const makeBtn = btn('اعمل الكود', '', async () => {
      showErr(err, '');
      makeBtn.disabled = true;
      try {
        const amount = Number(amountIn.value || 0);
        if (!amount || amount < 1) throw new Error('bad_amount');
        if (!classSel.value) throw new Error('missing_scope');
        const payload = {
          p_class_id: classSel.value || null,
          p_teacher_id: teacherSel.value || null,
          p_kind: kindSel.value,
          p_amount: amount,
          p_max_uses: maxIn.value ? Number(maxIn.value) : null,
          p_expires_at: expIn.value ? new Date(expIn.value).toISOString() : null,
          p_note: (noteIn.value || '').trim() || null
        };
        let res;
        try {
          res = await rpc('admin_grant_code_create', payload);
        } catch (e) {
          /* القاعدة لسه من غير عمود المعلم (v36)؟ نجرّب من غير p_teacher_id بدل ما الفورم يفشل */
          if (!paramMissing(e)) throw e;
          const p2 = Object.assign({}, payload);
          delete p2.p_teacher_id;
          res = await rpc('admin_grant_code_create', p2);
        }
        grantCodeModal(res);
      } catch (e) {
        showErr(err, errAr(e));
      }
      makeBtn.disabled = false;
    });
    actions.appendChild(makeBtn);
    if (!(classes || []).length) {
      makeBtn.disabled = true;
      actions.appendChild(el('span', 'sub', 'مفيش فصول في النظام لسه.'));
    }
    form.appendChild(actions);
    form.appendChild(el('div', 'warnbox', 'كود المكافأة حاجة، وكود دخول الطالب حاجة تانية. الكود اللي بيتعمل هنا بيبدأ بـGOLD- أو XP-، وبيشتغل لطلاب الفصل ده بس، وكل طالب يستخدمه مرة واحدة. كود الطالب بيدخل بيه اللعبة من شاشة الدخول — مش بيستبدله بمكافأة.'));
    host.appendChild(form);
  } else {
    const info = card('أكوادك');
    info.appendChild(el('div', 'hint', 'دي أكواد المكافآت اللي الإدارة عملتها لك على فصولك. انسخ الكود ووزّعه على طلابك. مفيش إنشاء أكواد من هنا — الإدارة هي اللي بتصمّمها.'));
    info.appendChild(el('div', 'warnbox', 'كود المكافأة حاجة، وكود دخول الطالب حاجة تانية. كود المكافأة بيبدأ بـGOLD- أو XP-، وبيشتغل لطلاب فصلك بس، وكل طالب يستخدمه مرة واحدة.'));
    host.appendChild(info);
  }

  /* ---------- قايمة الأكواد ---------- */
  const head = el('div', 'row');
  head.appendChild(btn('تحديث', 'sec', () => go(isAdmin ? 'codes' : 't-codes')));
  const listCard = card(isAdmin ? 'أكواد المكافآت' : 'الأكواد الممنوحة لك', head);
  const box = el('div'); box.style.marginTop = '6px'; listCard.appendChild(box);
  const cols = [
    { label: 'الكود', cls: 'mono', render: r => {
        const w = el('div', 'row');
        w.appendChild(el('span', 'mono', r.code));
        w.appendChild(btn('نسخ', 'sec', () => copyText(r.code)));
        return w;
      } },
    { label: 'المنحة', render: r => grantKindPill(r.kind) },
    { label: 'القيمة', render: r => grantAmountText(r) },
    { label: 'الفصل', render: r => r.class_name || '—' }
  ];
  if (isAdmin) cols.push({ label: 'المعلم المسؤول', render: r => r.teacher_name || '—' });
  cols.push({ label: 'المستخدمون', render: r => grantUsesText(r) });
  cols.push({ label: 'ينتهي', render: r => grantExpiryText(r.expires_at) });
  cols.push({ label: 'الحالة', render: r => grantState(r) });
  cols.push({ label: 'أوامر', cls: 'acts', render: r => {
      const w = el('div', 'acts');
      w.appendChild(btn('السجل', 'sec', async () => {
        try {
          const rows = isAdmin
            ? await rpc('admin_grant_redemptions', { p_code_id: r.id })
            : await rpc('teacher_grant_redemptions', { p_code_id: r.id });
          grantLogModal('سجل كود المكافأة ' + r.code, rows, isAdmin);
        } catch (e) { showErr($('err-app'), errAr(e)); }
      }));
      if (isAdmin) {
        w.appendChild(btn('تعديل', 'sec', () => grantCodeEdit(r, classes)));
        w.appendChild(btn(r.active ? 'إيقاف' : 'تشغيل', 'sec', async () => {
          try {
            await rpc('admin_grant_code_set', { p_id: r.id, p_active: !r.active });
            toast(r.active ? 'اتوقف' : 'اتشغّل');
            await go('codes');
          } catch (e) { showErr($('err-app'), errAr(e)); }
        }));
        w.appendChild(btn('حذف', 'danger', async () => {
          if (!confirm('حذف كود المكافأة ' + r.code + '؟ الكود هيقف ومش هيظهر في القايمة تاني.')) return;
          try {
            await rpc('admin_grant_code_delete', { p_id: r.id });
            toast('اتحذف الكود');
            await go('codes');
          } catch (e) {
            if (paramMissing(e)) showErr($('err-app'), 'حذف الكود محتاج migration_v39 يتنفذ على القاعدة الأول.');
            else if (/code_used/.test(errText(e))) showErr($('err-app'), 'الكود ده استُخدم قبل كده — أوقفه بدل ما تحذفه.');
            else showErr($('err-app'), errAr(e));
          }
        }));
      }
      return w;
    } });
  table(box, cols, codes || [], isAdmin ? 'مفيش أكواد لسه — اعمل أول كود من الفورم فوق.' : 'مفيش أكواد جاتلك من الإدارة لسه.');
  host.appendChild(listCard);

  /* ---------- آخر الاستخدامات ---------- */
  const logCard = card('آخر الاستخدامات (مين استبدل إيه)');
  const logBox = el('div'); logBox.style.marginTop = '6px'; logCard.appendChild(logBox);
  const logCols = [
    { label: 'الطالب', render: r => r.student_name || '—' },
    { label: 'الكود', cls: 'mono', render: r => r.code },
    { label: 'اللي خده', render: r => grantAmountText(r) },
    { label: 'الفصل', render: r => r.class_name || '—' }
  ];
  if (isAdmin) logCols.push({ label: 'المعلم', render: r => r.teacher_name || '—' });
  logCols.push({ label: 'إمتى', render: r => fmtDate(r.at) });
  table(logBox, logCols, (log || []).slice(0, 40), 'مفيش استخدامات لسه.');
  host.appendChild(logCard);
}

SCREENS.codes = async (host) => { await grantsScreen(host, true); };
SCREENS['t-codes'] = async (host) => { await grantsScreen(host, false); };

/* ============================== الإشعارات ============================== */
/* السيرفر بيرجّع إشعارات القارئ بس (إدارة أو معلم) — الواجهة بتعرض اللي وصلها. */
const NOTIF_SVG = {
  bell: '<path d="M12 3.2a5 5 0 0 0-5 5v3.1c0 .8-.3 1.6-.9 2.2L5 15.1h14l-1.1-1.6a3.4 3.4 0 0 1-.9-2.2V8.2a5 5 0 0 0-5-5Z"/><path d="M10 18.2a2 2 0 0 0 4 0"/>',
  user: '<circle cx="12" cy="8" r="3.1"/><path d="M5.6 19.8c.6-3.2 3.2-5.1 6.4-5.1s5.8 1.9 6.4 5.1"/>',
  ticket: '<path d="M4 8.6A2.6 2.6 0 0 1 6.6 6h10.8A2.6 2.6 0 0 1 20 8.6v.9a2.5 2.5 0 0 0 0 5v.9A2.6 2.6 0 0 1 17.4 18H6.6A2.6 2.6 0 0 1 4 15.4v-.9a2.5 2.5 0 0 0 0-5v-.9Z"/><path d="M12 9.6v4.8"/>',
  inbox: '<path d="M4 13.2h4l1.5 2.4h5l1.5-2.4h4"/><path d="M5.6 5.6h12.8L20 13.2V18a1.6 1.6 0 0 1-1.6 1.6H5.6A1.6 1.6 0 0 1 4 18v-4.8l1.6-7.6Z"/>',
  school: '<path d="M3.6 10.4 12 5.8l8.4 4.6"/><path d="M6 11.4V19h12v-7.6"/><path d="M10 19v-4.2h4V19"/>'
};
const NOTIF_ICON = {
  student_joined: 'user', student_left: 'user',
  code_received: 'ticket', code_redeemed: 'ticket', code_used_up: 'ticket',
  code_expiring: 'ticket', code_expired: 'ticket', code_created: 'ticket',
  teacher_new: 'user', class_new: 'school', plan_request: 'inbox'
};
function svgIcon(name, size) {
  const s = document.createElementNS('http://www.w3.org/2000/svg', 'svg');
  s.setAttribute('viewBox', '0 0 24 24');
  s.setAttribute('width', size || 17);
  s.setAttribute('height', size || 17);
  s.setAttribute('fill', 'none');
  s.setAttribute('stroke', 'currentColor');
  s.setAttribute('stroke-width', '1.7');
  s.setAttribute('stroke-linecap', 'round');
  s.setAttribute('stroke-linejoin', 'round');
  s.innerHTML = NOTIF_SVG[name] || NOTIF_SVG.ticket;
  return s;
}

function arCount(n, one, two, few, many) {
  if (n === 1) return one;
  if (n === 2) return two;
  if (n >= 3 && n <= 10) return few.replace('{}', n);
  return many.replace('{}', n);
}
function fmtAgo(v) {
  if (!v) return '';
  const t = new Date(v).getTime();
  if (!isFinite(t)) return '';
  const m = Math.max(0, Math.round((Date.now() - t) / 60000));
  if (m < 1) return 'دلوقتي';
  if (m < 60) return arCount(m, 'من دقيقة', 'من دقيقتين', 'من {} دقايق', 'من {} دقيقة');
  const h = Math.round(m / 60);
  if (h < 24) return arCount(h, 'من ساعة', 'من ساعتين', 'من {} ساعات', 'من {} ساعة');
  const d = Math.round(h / 24);
  if (d === 1) return 'امبارح';
  if (d < 30) return arCount(d, 'من يوم', 'من يومين', 'من {} أيام', 'من {} يوم');
  return fmtDay(v);
}

function notifWhere(n) {
  const admin = S.role === 'admin';
  if (n.ref_kind === 'code') return admin ? 'codes' : 't-codes';
  if (n.ref_kind === 'student') return admin ? 'students' : 't-classes';
  if (n.ref_kind === 'class') return admin ? 'classes' : 't-classes';
  if (n.ref_kind === 'teacher') return admin ? 'teachers' : 't-home';
  if (n.ref_kind === 'plan') return admin ? 'plans' : 'settings';
  return null;
}

async function bellRefresh() {
  const dot = $('bell-dot'), b = $('btn-bell');
  if (!dot || !S.role) return;
  try {
    const n = num(await rpc('notif_unread'));
    dot.textContent = n > 9 ? '+9' : String(n);
    dot.hidden = !n;
    if (b) b.classList.toggle('on', n > 0);
  } catch (e) {
    dot.hidden = true;
    if (b) b.classList.remove('on');
  }
}

function notifRow(n) {
  const row = el('button', 'notif-row' + (n.is_read ? '' : ' unread'));
  row.type = 'button';
  const ico = el('span', 'notif-ico');
  ico.appendChild(svgIcon(NOTIF_ICON[n.kind] || 'ticket', 16));
  row.appendChild(ico);
  const mid = el('div', 'notif-mid');
  mid.appendChild(el('div', 'notif-title', n.title));
  if (n.body) mid.appendChild(el('div', 'notif-body', n.body));
  mid.appendChild(el('div', 'notif-time', fmtAgo(n.at)));
  row.appendChild(mid);
  if (!n.is_read) row.appendChild(el('span', 'notif-new'));
  row.onclick = async () => {
    try { await rpc('notif_read', { p_id: n.id }); } catch (e) {}
    const where = notifWhere(n);
    closeNotifPop();
    bellRefresh();
    if (where) await go(where);
    else if (S.screen === 'notifs' || S.screen === 't-notifs') await go(S.screen);
  };
  return row;
}

function closeNotifPop() {
  const pop = $('notif-pop');
  if (pop) { pop.hidden = true; pop.innerHTML = ''; }
  document.removeEventListener('click', notifOutside, true);
}
function notifOutside(e) {
  const pop = $('notif-pop');
  if (!pop || pop.hidden) return;
  if (pop.contains(e.target)) return;
  if (e.target && e.target.closest && e.target.closest('#btn-bell')) return;
  closeNotifPop();
}

async function bellOpen() {
  const pop = $('notif-pop');
  if (!pop) return;
  if (!pop.hidden) { closeNotifPop(); return; }
  pop.hidden = false;
  pop.innerHTML = '<div class="notif-empty"><span class="spin"></span> بحمّل...</div>';
  document.addEventListener('click', notifOutside, true);

  let rows = [];
  try { rows = (await rpc('notif_list', { p_limit: 8 })) || []; }
  catch (e) {
    pop.innerHTML = '';
    pop.appendChild(el('div', 'notif-empty', 'الإشعارات محتاجة migration_v34_notifications.sql يتنفذ على القاعدة.'));
    return;
  }

  pop.innerHTML = '';
  const head = el('div', 'notif-head');
  head.appendChild(el('b', null, 'الإشعارات'));
  const markAll = el('button', 'notif-mini', 'تحديد الكل كمقروء');
  markAll.onclick = async (ev) => {
    ev.stopPropagation();
    try { await rpc('notif_read'); } catch (e) {}
    await bellRefresh();
    closeNotifPop();
    await bellOpen();
  };
  head.appendChild(markAll);
  pop.appendChild(head);

  const list = el('div', 'notif-list');
  if (!rows.length) list.appendChild(el('div', 'notif-empty', 'مفيش إشعارات لسه.'));
  rows.forEach(n => list.appendChild(notifRow(n)));
  pop.appendChild(list);

  const foot = el('button', 'notif-more', 'عرض كل الإشعارات');
  foot.onclick = async (ev) => {
    ev.stopPropagation();
    closeNotifPop();
    await go(S.role === 'admin' ? 'notifs' : 't-notifs');
  };
  pop.appendChild(foot);
}

async function notifScreen(host) {
  let rows = [];
  try { rows = (await rpc('notif_list', { p_limit: 100 })) || []; }
  catch (e) {
    host.innerHTML = '';
    const c = card('الإشعارات');
    c.appendChild(el('div', 'err', 'الميزة دي محتاجة migration_v34_notifications.sql يتنفذ على القاعدة الأول.'));
    c.appendChild(el('div', 'hint', 'بعد التنفيذ، الشاشة دي هتشتغل عادي من غير أي تعديل.'));
    host.appendChild(c);
    return;
  }

  host.innerHTML = '';
  const unread = rows.filter(r => !r.is_read).length;
  const since = (h) => rows.filter(r => (Date.now() - new Date(r.at).getTime()) <= h * 3600000).length;
  const top = el('div', 'stat-grid');
  top.appendChild(statBox('إشعارات', rows.length));
  top.appendChild(statBox('غير مقروء', unread));
  top.appendChild(statBox('آخر ٢٤ ساعة', since(24)));
  top.appendChild(statBox('آخر ٧ أيام', since(24 * 7)));
  host.appendChild(top);

  const head = el('div', 'notif-actions');
  const all = btn('تحديد الكل', 'sec', async () => {
    try { await rpc('notif_read'); } catch (e) {}
    await bellRefresh();
    await go(S.screen);
  });
  all.disabled = !unread;
  head.appendChild(all);
  head.appendChild(btn('تحديث', 'sec', () => go(S.screen)));

  const c = card('الإشعارات', head);
  const list = el('div', 'notif-list wide');
  if (!rows.length) list.appendChild(el('div', 'notif-empty', 'مفيش إشعارات لسه — أول ما يحصل حاجة في فصولك هتلاقيها هنا.'));
  rows.forEach(n => list.appendChild(notifRow(n)));
  c.appendChild(list);
  host.appendChild(c);
}

SCREENS.notifs = async (host) => { await notifScreen(host); };
SCREENS['t-notifs'] = async (host) => { await notifScreen(host); };

/* الجرس نفسه: الأيقونة SVG (مش إيموجي — مش كل الأجهزة بتعرضه) */
(function wireBell() {
  const b = $('btn-bell');
  if (!b) return;
  const slot = b.querySelector('.bell-ico');
  if (slot && !slot.firstChild) slot.appendChild(svgIcon('bell', 19));
  b.onclick = (e) => { e.stopPropagation(); bellOpen(); };
})();



SCREENS.teachers = async (host) => {
  const [rows, schools] = await Promise.all([rpc('admin_teachers_list'), rpc('admin_schools_list')]);
  host.innerHTML = '';

  const head = el('div', 'row');
  head.appendChild(btn('معلم جديد', '', () => teacherForm(schools)));
  head.appendChild(btn('تحديث', 'sec', () => go('teachers')));
  const c = card('المعلمون', head);
  const box = el('div'); box.style.marginTop = '6px'; c.appendChild(box);
  table(box, [
    { label: 'الكود', cls: 'mono', render: r => r.uid || '—' },
    { label: 'الاسم', render: r => r.full_name || '—' },
    { label: 'المدرسة', render: r => r.school_name || '—' },
    { label: 'الحالة', render: r => r.disabled ? pill('معطّل', 'bad') : pill('مفعّل', 'ok') },
    { label: 'أوامر', cls: 'acts', render: r => {
        const w = el('div', 'acts');
        w.appendChild(btn('حذف', 'danger', async () => {
          if (!confirm('متأكد إنك عايز تحذف المعلم «' + (r.full_name || r.uid || '') + '»؟ الحذف ده تعطيل، مش مسح نهائي.')) return;
          try { await rpc('admin_soft_delete', { p_kind: 'teacher', p_id: r.user_id }); toast('اتحذف'); await go('teachers'); }
          catch (e) { showErr($('err-app'), errAr(e)); }
        }));
        w.appendChild(btn('جدّد الـUID', 'sec', async () => {
          if (!confirm('تجديد كود ' + (r.uid || '') + '؟ الكود القديم هيبقى مش شغال.')) return;
          try {
            const res = await apiCall('/admin/teacher-rotate', { user_id: r.user_id });
            modal('كود جديد', (b) => {
              b.appendChild(el('p', 'sub', 'سلّم الكود الجديد للمعلم — القديم بطّل. '));
              b.appendChild(el('div', 'bigcode', res.uid));
            });
            await go('teachers');
          } catch (e) { showErr($('err-app'), errAr(e)); }
        }));
        return w;
      } }
  ], rows, 'مفيش معلمين.');
  host.appendChild(c);

  const addRow = el('div', 'row');
  const nameIn = input('text', '', 'اسم المدرسة');
  addRow.appendChild(nameIn);
  addRow.appendChild(btn('إضافة', '', async () => {
    const n = (nameIn.value || '').trim();
    if (!n) return;
    try { await rpc('admin_school_save', { p_id: null, p_name: n, p_archived: false }); toast('اتضافت'); await go('teachers'); }
    catch (e) { showErr($('err-app'), errAr(e)); }
  }));
  const c2 = card('المدارس', addRow);
  const box2 = el('div'); box2.style.marginTop = '6px'; c2.appendChild(box2);
  table(box2, [
    { label: 'المدرسة', render: s => s.name },
    { label: 'الحالة', render: s => s.archived ? pill('مؤرشفة', 'warn') : pill('شغالة', 'ok') },
    { label: '', cls: 'acts', render: s => {
        const w = el('div', 'acts');
        w.appendChild(btn(s.archived ? 'ترجيع' : 'أرشفة', 'sec', async () => {
          try { await rpc('admin_school_save', { p_id: s.id, p_name: null, p_archived: !s.archived }); await go('teachers'); }
          catch (e) { showErr($('err-app'), errAr(e)); }
        }));
        return w;
      } }
  ], schools, 'مفيش مدارس لسه.');
  host.appendChild(c2);
};

function teacherForm(schools) {
  modal('معلم جديد', (body) => {
    const name = field(body, 'اسم المعلم', input('text'));
    const schoolSel = el('select');
    schoolSel.style.padding = '10px';
    schoolSel.style.border = '1px solid var(--line)';
    schoolSel.style.borderRadius = '11px';
    const none = el('option', null, 'بدون مدرسة'); none.value = ''; schoolSel.appendChild(none);
    (schools || []).forEach(s => { const o = el('option', null, s.name); o.value = s.id; schoolSel.appendChild(o); });
    field(body, 'المدرسة', schoolSel);
    const uidIn = field(body, 'كود المعلم (اختياري — فاضي = يتولد)', input('text', '', 'TCH-XXXXX'));
    uidIn.dir = 'ltr';
    const passIn = field(body, 'كلمة السر (اختياري — فاضي = تتولد)', input('text'));
    passIn.dir = 'ltr';
    const err = el('div', 'err'); err.hidden = true; body.appendChild(err);
    const save = btn('إضافة المعلم', '', async () => {
      showErr(err, '');
      const n = (name.value || '').trim();
      if (!n) { showErr(err, 'اكتب اسم المعلم.'); return; }
      save.disabled = true; save.textContent = 'بنضيف...';
      try {
        const res = await apiCall('/admin/teacher-create', {
          full_name: n,
          school_id: schoolSel.value || null,
          uid: (uidIn.value || '').trim().toUpperCase() || null,
          password: (passIn.value || '').trim() || null
        });
        closeModal();
        modal('تمت إضافة المعلم', (b) => {
          b.appendChild(el('p', 'sub', 'سلّم البيانات للمعلم — كلمة السر مش هتتعرض تاني.'));
          b.appendChild(el('div', 'mono', 'الكود: ' + res.uid));
          b.appendChild(el('div', 'mono', 'كلمة السر: ' + res.password));
        });
        await go('teachers');
      } catch (e) {
        showErr(err, errAr(e));
        save.disabled = false; save.textContent = 'إضافة المعلم';
      }
    });
    body.appendChild(save);
  });
}

SCREENS.monsters = async (host) => {
  const rows = await rpc('admin_monsters_list');
  host.innerHTML = '';
  const head = el('div', 'row');
  head.appendChild(btn('وحش جديد', '', () => monsterForm(null)));
  head.appendChild(btn('تحديث', 'sec', () => go('monsters')));
  const c = card('الوحوش', head);
  const box = el('div'); box.style.marginTop = '6px'; c.appendChild(box);
  table(box, [
    { label: 'الاسم', render: m => m.name },
    { label: 'المستوى', render: m => String(num(m.level)) },
    { label: 'الصفة (داخلية)', render: m => pill(m.attribute || '—') },
    { label: 'القوة', render: m => String(num(m.power)) },
    { label: 'الحالة', render: m => m.enabled ? pill('مفعّل', 'ok') : pill('مقفول', 'bad') },
    { label: '', cls: 'acts', render: m => {
        const w = el('div', 'acts');
        w.appendChild(btn('تعديل', 'sec', () => monsterForm(m)));
        w.appendChild(btn('حذف', 'danger', async () => {
          if (!confirm('متأكد إنك عايز تحذف الوحش «' + m.name + '»؟ الحذف ده تعطيل، مش مسح نهائي.')) return;
          try { await rpc('admin_soft_delete', { p_kind: 'monster', p_id: m.id }); toast('اتحذف'); await go('monsters'); }
          catch (e) { showErr($('err-app'), errAr(e)); }
        }));
        return w;
      } }
  ], rows, 'مفيش وحوش.');
  host.appendChild(c);
};

function monsterForm(m) {
  modal(m ? 'تعديل وحش' : 'وحش جديد', (body) => {
    const slug = field(body, 'slug (إنجليزي)', input('text', m ? m.slug : ''));
    slug.dir = 'ltr';
    const level = field(body, 'المستوى', input('number', m ? m.level : 1));
    const enabled = field(body, 'الحالة', select(['true', 'false'], m && m.enabled === false ? 'false' : 'true', { true: 'مفعّل', false: 'مقفول' }));
    const power = field(body, 'القوة', input('number', m ? m.power : 1));
    const attr = field(body, 'الصفة (داخلية — متظهرش للطالب)', input('text', m ? (m.attribute || '') : ''));
    const mode = field(body, 'الوضع (اختياري)', input('text', m ? (m.mode || '') : ''));
    const gold = field(body, 'الذهب (اختياري)', input('number', m && m.gold != null ? m.gold : ''));
    const notes = field(body, 'ملاحظات (اختياري)', textarea(m ? (m.notes || '') : '', 2));
    const err = el('div', 'err'); err.hidden = true; body.appendChild(err);
    const save = btn('حفظ', '', async () => {
      showErr(err, '');
      const s = (slug.value || '').trim();
      if (!s) { showErr(err, 'اكتب الـslug (إنجليزي).'); return; }
      save.disabled = true;
      try {
        await rpc('admin_monster_save', {
          p_id: m ? m.id : null,
          p_slug: s,
          p_level: Number(level.value || 1),
          p_enabled: enabled.value === 'true',
          p_power: Number(power.value || 1),
          p_attribute: (attr.value || '').trim() || null,
          p_mode: (mode.value || '').trim() || null,
          p_gold: gold.value === '' ? null : Number(gold.value),
          p_notes: (notes.value || '').trim() || null
        });
        closeModal();
        toast('اتحفظ');
        await go('monsters');
      } catch (e) {
        showErr(err, errAr(e));
        save.disabled = false;
      }
    });
    body.appendChild(save);
  });
}

SCREENS.schools = async (host) => {
  const schools = await rpc('admin_schools_list');
  host.innerHTML = '';
  const addRow = el('div', 'row');
  const nameIn = input('text', '', 'اسم المدرسة');
  addRow.appendChild(nameIn);
  addRow.appendChild(btn('إضافة', '', async () => {
    const n = (nameIn.value || '').trim();
    if (!n) return;
    try { await rpc('admin_school_save', { p_id: null, p_name: n, p_archived: false }); toast('اتضافت'); await go('schools'); }
    catch (e) { showErr($('err-app'), errAr(e)); }
  }));
  const c = card('المدارس', addRow);
  const box = el('div'); box.style.marginTop = '6px'; c.appendChild(box);
  table(box, [
    { label: 'المدرسة', render: s => s.name },
    { label: 'الحالة', render: s => s.archived ? pill('مؤرشفة', 'warn') : pill('شغالة', 'ok') },
    { label: 'أوامر', cls: 'acts', render: s => {
        const w = el('div', 'acts');
        w.appendChild(btn('تعديل الاسم', 'sec', () => schoolForm(s)));
        w.appendChild(btn(s.archived ? 'ترجيع' : 'أرشفة', 'sec', async () => {
          try { await rpc('admin_school_save', { p_id: s.id, p_name: null, p_archived: !s.archived }); await go('schools'); }
          catch (e) { showErr($('err-app'), errAr(e)); }
        }));
        w.appendChild(btn('حذف', 'danger', async () => {
          if (!confirm('متأكد إنك عايز تحذف مدرسة «' + s.name + '»؟ الحذف ده أرشفة، مش مسح نهائي.')) return;
          try { await rpc('admin_soft_delete', { p_kind: 'school', p_id: s.id }); toast('اتحذفت'); await go('schools'); }
          catch (e) { showErr($('err-app'), errAr(e)); }
        }));
        return w;
      } }
  ], schools, 'مفيش مدارس لسه.');
  host.appendChild(c);
};

function schoolForm(s) {
  modal('تعديل اسم المدرسة', (body) => {
    const n = field(body, 'اسم المدرسة', input('text', s.name || ''));
    const err = el('div', 'err'); err.hidden = true; body.appendChild(err);
    const save = btn('حفظ', '', async () => {
      const v = (n.value || '').trim();
      if (!v) { showErr(err, 'اكتب اسم المدرسة.'); return; }
      save.disabled = true;
      try {
        await rpc('admin_school_save', { p_id: s.id, p_name: v, p_archived: !!s.archived });
        closeModal(); toast('اتحفظ'); await go('schools');
      } catch (e) { showErr(err, errAr(e)); save.disabled = false; }
    });
    body.appendChild(save);
  });
}

SCREENS.stats = async (host) => {
  const s = await rpc('admin_stats');
  host.innerHTML = '';
  const grid = el('div', 'stat-grid');
  [['محاولات', s.attempts], ['متوسط الدقة', s.accuracy == null ? '—' : s.accuracy + '%'],
   ['طلبة نشطين (٧ أيام)', s.active_7d], ['فصول', s.classes], ['وثائق', s.docs], ['أسئلة', s.questions]]
    .forEach(([k, v]) => grid.appendChild(statBox(k, v)));
  host.appendChild(grid);
};

/* ============================== شاشات المعلم ============================== */
function planLimitText(p) {
  if (!p || p.max_students == null) return 'من غير حد';
  return 'لحد ' + p.max_students + ' طالب';
}

async function studentsCard(host) {
  const my = await rpc('teacher_my_plan');
  const c = card('طلابي');
  const used = num(my && my.students);
  const max = (my && my.plan && my.plan.max_students != null) ? num(my.plan.max_students) : null;
  const over = !!(my && my.over_limit) || (max != null && used > max);
  const box = el('div', 'planbox');
  box.appendChild(el('div', 'planname', max == null ? (used + ' طالب · بلا حد') : (used + ' من ' + max + ' طالب')));
  if (max != null) {
    const pct = Math.min(100, Math.round(100 * used / max));
    const bar = el('div');
    bar.style.cssText = 'height:10px;border-radius:6px;background:rgba(255,255,255,.12);overflow:hidden;margin-top:8px';
    const fill = el('div');
    fill.style.cssText = 'height:100%;width:' + pct + '%;background:' + (over ? '#d9534f' : '#d4af37');
    bar.appendChild(fill); box.appendChild(bar);
    box.appendChild(el('div', 'sub', pct + '%' + (over ? ' - تعديت حد الباقة' : '')));
  }
  c.appendChild(box);
  host.appendChild(c);
  return my;
}
SCREENS['t-home'] = async (host) => {
  host.innerHTML = '';
  const clsP = rpc('list_classes');
  const my = await studentsCard(host);
  const cls = await clsP;
  const grid = el('div', 'stat-grid');
  grid.appendChild(statBox('فصولي', (cls || []).length));
  grid.appendChild(statBox('طلابي', num(my && my.students)));
  grid.appendChild(statBox('مستويات متقنة', '—'));
  host.appendChild(grid);
};

SCREENS['t-classes'] = async (host) => {
  const [rows, me, plan] = await Promise.all([
    rpc('list_classes'),
    rpc('teacher_me').catch(() => null),
    rpc('teacher_my_plan').catch(() => null)
  ]);
  S.me = me;
  const classLimit = (plan && plan.plan && typeof plan.plan.max_classes === 'number') ? plan.plan.max_classes : null;
  const atLimit = classLimit !== null && (rows || []).length >= classLimit;
  const codeMap = {};
  await Promise.all((rows || []).map(async (r) => {
    try { codeMap[r.class_id] = await rpc('teacher_class_codes', { p_class_id: r.class_id }); }
    catch (e) { codeMap[r.class_id] = []; }
  }));
  const stats = (id) => {
    const cs = codeMap[id] || [];
    const used = cs.filter(x => x.used).length;
    return { total: cs.length, used: used, free: cs.length - used };
  };
  host.innerHTML = '';
  const add = btn('فصل جديد', '', async () => {
    if (atLimit) return;
    modal('فصل جديد', (body) => {
      const f = el('div', 'field');
      f.appendChild(el('label', null, 'اسم الفصل'));
      const i = el('input'); i.type = 'text'; i.placeholder = 'مثال: ٢/٣ علوم'; f.appendChild(i);
      body.appendChild(f);
      const go2 = btn('إنشاء', '', async () => {
        try {
          const res = await rpc('create_class', { p_name: (i.value || '').trim() });
          closeModal();
          toast('اتعمل الفصل · الكود ' + (res && res.code ? res.code : '') + ' · ولّد أكواد الطلبة من زرار «ولّد أكواد» تحت');
          await go('t-classes');
        } catch (e) { showErr($('err-app'), errAr(e)); }
      });
      body.appendChild(go2);
    });
  });
  const tot = (rows || []).reduce((a, r) => {
    const st = stats(r.class_id); a.total += st.total; a.used += st.used; a.free += st.free; return a;
  }, { total: 0, used: 0, free: 0 });
  const sumRow = el('div', 'stat-grid');
  [['إجمالي الأكواد', tot.total], ['مستخدم', tot.used], ['متاح', tot.free]]
    .forEach(([k, v]) => sumRow.appendChild(statBox(k, v)));
  const headRow = el('div', 'row');
  headRow.appendChild(add);
  if (atLimit) {
    add.disabled = true;
    headRow.appendChild(el('span', 'sub', 'وصلت للحد الأقصى لعدد الفصول (' + classLimit + ' فصل) — كلّم الإدارة لو محتاج فصول أكتر.'));
  }
  const c = card('فصولي', headRow);
  c.appendChild(sumRow);
  const box = el('div'); box.style.marginTop = '6px'; c.appendChild(box);
  table(box, [
    { label: 'الكود', cls: 'mono', render: r => r.code },
    { label: 'الفصل', render: r => r.name },
    { label: 'مستخدم', render: r => String(stats(r.class_id).used) },
    { label: 'متاح', render: r => String(stats(r.class_id).free) },
    { label: 'آخر نشاط', render: r => fmtDate(r.last_seen) },
    { label: '', render: r => btn('افتح الفصل', 'sec', () => { S.cache.class = r.class_id; go('t-classes'); }) }
  ], rows, 'مفيش فصول لسه — اعمل أول فصل.');
  host.appendChild(c);

  for (const r of (rows || [])) {
    const codes = codeMap[r.class_id] || [];
    const head = el('div', 'row');
    head.appendChild(btn('ولّد أكواد', '', async () => {
      try {
        const g = await rpc('teacher_generate_codes', { p_class_id: r.class_id, p_count: 30 });
        toast('اتولّد ' + ((g && g.count) || 0) + ' كود للفصل');
        await go('t-classes');
      } catch (e) { showErr($('err-app'), errAr(e)); }
    }));
    head.appendChild(btn('نسخ الأكواد', 'sec', () => copyCodes(codes)));
    head.appendChild(btn('طباعة كروت', 'sec', () => printCards({
      className: r.name, classCode: r.code,
      teacherName: (S.who && S.who.teacher_name) || '',
      schoolName: (S.me && S.me.school) || '',
      codes: codes
    })));
    const cc = card('أكواد «' + r.name + '» · كود الفصل ' + r.code + ' · ' + codes.length + ' كود', head);
    const bb = el('div'); bb.style.marginTop = '6px'; cc.appendChild(bb);
    if (!codes.length) cc.appendChild(el('p', 'sub', 'مفيش أكواد في الفصل ده لسه — الأكواد بتتولّد تلقائيًا مع إنشاء الفصل.'));
    table(bb, [
      { label: 'الكود', cls: 'mono', render: x => x.code },
      { label: 'الاسم', render: x => x.student_name || '—' },
      { label: 'الحالة', render: x => x.used ? pill('مستخدم', 'ok') : pill('متاح') },
      { label: 'آخر دخول', render: x => x.last_seen ? fmtDate(x.last_seen) : '—' },
      { label: 'QR', render: x => qrNode(x.code, 72) || '—' },
      { label: 'الجهاز', render: x => x.device_bound ? pill('مربوط', 'ok') : pill('مش مربوط') },
      { label: '', cls: 'acts', render: x => {
          const w = el('div', 'row'); w.style.gap = '6px';
          w.appendChild(btn('بيانات', 'sec', () => renameStudent(x, r)));
          w.appendChild(btn('حرّر الجهاز', 'sec', () => releaseDevice(x, r)));
          return w;
        } }
    ], codes, 'مفيش أكواد لسه — الأكواد بتتولّد تلقائيًا مع إنشاء الفصل.');
    host.appendChild(cc);

    const rep = await rpc('class_report', { p_class_id: r.class_id });
    const sh = el('div', 'row');
    sh.appendChild(btn('إضافة طالب', '', () => addStudentModal(r.class_id)));
    const sc = card('طلاب «' + r.name + '» · ' + ((rep || []).length) + ' طالب', sh);
    const sbox = el('div'); sbox.style.marginTop = '6px'; sc.appendChild(sbox);
    table(sbox, STUDENT_COLS, rep || [], 'مفيش طلبة في الفصل ده — زوّد طالب أو اقرأ الكود للطلبة.');
    host.appendChild(sc);
  }
};

const STUDENT_COLS = [
  { label: 'الطالب', render: r => r.display_name },
  { label: 'محاولات', render: r => String(num(r.attempts)) },
  { label: 'دقة', render: r => (r.accuracy == null ? '—' : r.accuracy + '%') },
  { label: 'وثائق بدأها', render: r => String(num(r.docs_started)) },
  { label: 'أتقن', render: r => String(num(r.docs_stamped)) },
  { label: 'إتقان %', render: r => (r.mastery_pct == null ? '—' : r.mastery_pct + '%') },
  { label: 'آخر ظهور', render: r => fmtDate(r.last_seen) }
];

function addStudentModal(classId) {
  if (!classId) return;
  modal('إضافة طالب', (body) => {
    const f1 = el('div', 'field'); f1.appendChild(el('label', null, 'اسم الطالب'));
    const n = el('input'); n.type = 'text'; f1.appendChild(n); body.appendChild(f1);
    const f2 = el('div', 'field'); f2.appendChild(el('label', null, 'رقم موبايل ولي الأمر (اختياري — للاسترجاع)'));
    const p = el('input'); p.type = 'tel'; p.dir = 'ltr'; f2.appendChild(p); body.appendChild(f2);
    const err = el('div', 'err'); err.hidden = true; body.appendChild(err);
    const b = btn('إضافة', '', async () => {
      showErr(err, '');
      if ((n.value || '').trim().length < 2) { showErr(err, 'اكتب اسم الطالب.'); return; }
      b.disabled = true;
      try {
        const res = await rpc('teacher_create_student', { p_class_id: classId, p_name: (n.value || '').trim(), p_phone: (p.value || '').trim() || null });
        closeModal();
        modal('كود الطالب', (bb) => {
          bb.appendChild(el('p', 'sub', 'اقرأ الكود للطالب دلوقتي — مش هيتعرض تاني.'));
          bb.appendChild(el('div', 'bigcode', res.code));
        });
        await go('t-classes');
      } catch (e) { showErr(err, errAr(e)); b.disabled = false; }
    });
    body.appendChild(b);
  });
}

function copyCodes(codes) {
  const txt = (codes || []).map(x => x.code).join('\n');
  const done = () => toast('اتنسخ ' + (codes || []).length + ' كود');
  if (navigator.clipboard && navigator.clipboard.writeText) {
    navigator.clipboard.writeText(txt).then(done).catch(() => fallbackCopy(txt, done));
  } else { fallbackCopy(txt, done); }
}
function fallbackCopy(txt, done) {
  const ta = el('textarea'); ta.value = txt; ta.style.position = 'fixed'; ta.style.opacity = '0';
  document.body.appendChild(ta); ta.select();
  try { document.execCommand('copy'); done(); } catch (e) { showErr($('err-app'), 'مش قادر أنسخ — انسخ من الجدول.'); }
  document.body.removeChild(ta);
}
function renameStudent(x, r) {
  modal('بيانات الطالب · ' + x.code, (body) => {
    body.appendChild(el('p', 'sub', 'كود الطالب في فصل «' + r.name + '». الاسم بيظهر للمعلم في التقارير.'));
    const f = el('div', 'field'); f.appendChild(el('label', null, 'اسم الطالب'));
    const i = el('input'); i.type = 'text'; i.value = x.student_name || ''; f.appendChild(i);
    body.appendChild(f);
    const f2 = el('div', 'field'); f2.appendChild(el('label', null, 'رقم موبايل ولي الأمر'));
    const ph = el('input'); ph.type = 'tel'; ph.inputMode = 'numeric';
    ph.placeholder = '01xxxxxxxxx';
    ph.value = fmtPhone(x.phone);
    f2.appendChild(ph);
    f2.appendChild(el('p', 'sub', 'لو الطالب غيّر الموبايل، بيكتب الرقم ده في اللعبة عشان ينقل الكود على جهازه الجديد.'));
    body.appendChild(f2);
    const err = el('div', 'err'); err.hidden = true; body.appendChild(err);
    body.appendChild(btn('حفظ', '', async (ev) => {
      const b = ev.target; showErr(err, '');
      const v = (i.value || '').trim();
      const p = (ph.value || '').replace(/[^0-9+]/g, '');
      if (v.length < 2) { showErr(err, 'اكتب الاسم (حرفين على الأقل).'); return; }
      if (p && p.replace(/[^0-9]/g, '').length < 10) { showErr(err, 'رقم الموبايل لازم يكون ١٠ أرقام على الأقل.'); return; }
      b.disabled = true;
      try {
        await rpc('teacher_set_student_name', { p_student_id: x.student_id, p_name: v });
        if (x.phone || p) await rpc('teacher_set_guardian_phone', { p_student_id: x.student_id, p_phone: p });
        closeModal(); toast('اتحفظت البيانات'); await go('t-classes');
      } catch (e) { showErr(err, errAr(e)); b.disabled = false; }
    }));
  });
}

SCREENS['t-curriculum'] = async (host) => {
  const first = await rpc('teacher_curriculum', S.tClass ? { p_class_id: S.tClass } : {});
  host.innerHTML = '';
  if (!first || !first.class_id) {
    const c0 = card('المنهج');
    c0.appendChild(el('div', 'muted', 'لسه مفيش فصل على حسابك. اعمل فصل من «فصولي» الأول.'));
    host.appendChild(c0);
    return;
  }
  S.tClass = first.class_id;
  const classes = (first.classes && first.classes.length) ? first.classes : [{ id: first.class_id, name: first.class_name || '' }];
  const per = [];
  for (const c of classes) {
    const d = (c.id === first.class_id) ? first : await rpc('teacher_curriculum', { p_class_id: c.id });
    per.push({ id: c.id, name: c.name || (d && d.class_name) || '', data: d || {} });
  }

  const lvl = {};
  per.forEach(p => {
    ((p.data.tabs) || []).forEach(tt => (tt.books || []).forEach(bb => (bb.docs || []).forEach(dd => {
      if (!lvl[dd.slug]) lvl[dd.slug] = {};
      lvl[dd.slug][p.id] = dd.level;
    })));
  });

  const head = el('div', 'row');
  head.style.justifyContent = 'space-between';
  head.style.marginBottom = '8px';
  head.appendChild(el('b', null, 'المنهج كامل · ' + per.length + ' فصل'));
  host.appendChild(head);
  host.appendChild(el('div', 'hint', 'المنهج كله بكل تبويباته وكتبه، وجنب كل وثيقة عمود لكل فصل من فصولك. غيّر مستوى الوثيقة لفصل معيّن من خانته واضغط حفظ — التغيير بيخص الفصل ده بس.'));

  const tabs = first.tabs || [];
  if (!tabs.length) { host.appendChild(el('div', 'muted', 'مفيش منهج منشور لسه.')); return; }
  tabs.forEach(t => {
    const c = card(t.name + (t.sub ? ' — ' + t.sub : ''));
    const books = t.books || [];
    if (!books.length) c.appendChild(el('div', 'muted', 'مفيش كتب في التبويب ده.'));
    books.forEach(b => {
      const bh = el('div', 'row');
      bh.style.justifyContent = 'space-between';
      bh.style.margin = '10px 0 6px';
      bh.appendChild(el('b', null, b.name));
      bh.appendChild(b.pdf_url ? pill('PDF متاح', 'ok') : pill('مفيش PDF', 'warn'));
      c.appendChild(bh);
      const box = el('div'); c.appendChild(box);
      const docs = b.docs || [];
      if (!docs.length) { box.appendChild(el('div', 'muted', 'الكتاب ده مفيش فيه وثائق منشورة.')); return; }
      const cols = [
        { label: 'الوثيقة', render: d => d.title || d.slug },
        { label: 'أسئلة', render: d => String(d.questions || 0) },
        { label: 'مستوى المنهج', render: d => String(d.base_level) }
      ];
      per.forEach(p => {
        cols.push({ label: p.name, render: d => {
          const cur = (lvl[d.slug] || {})[p.id];
          const inp = input('number', cur);
          inp.min = '1'; inp.max = '10'; inp.step = '1'; inp.style.width = '70px';
          const sv = btn('حفظ', 'sec', async () => {
            const v = Number(inp.value);
            if (!v || v < 1 || v > 10) { toast('المستوى من ١ لـ ١٠', true); return; }
            sv.disabled = true;
            try {
              await rpc('class_doc_level_set', { p_doc_id: d.slug, p_level: v, p_class_id: p.id });
              if (!lvl[d.slug]) lvl[d.slug] = {};
              lvl[d.slug][p.id] = v;
              toast('اتحفظ لـ' + p.name);
            } catch (e) { toast(errAr(e), true); }
            sv.disabled = false;
          });
          const w = el('div', 'row');
          w.style.gap = '6px';
          w.appendChild(inp); w.appendChild(sv);
          return w;
        } });
      });
      table(box, cols, docs, 'مفيش وثائق.');
    });
    host.appendChild(c);
  });
};

SCREENS.farm = async (host) => {
  const [over, def] = await Promise.all([gameOverrides(), gameDefaults()]);
  const farm = Object.assign({}, (def && def.farm) || {}, over.farm || {});
  const crops = Array.isArray(farm.crops) ? farm.crops.slice() : [];
  const fqRows = fqFromGroups(farm.questions);
  const missions = Array.isArray(over.missions) ? over.missions.slice()
    : (Array.isArray(def && def.missions) ? def.missions.slice() : []);
  const editedFarm = !!(over.farm), editedMis = !!over.missions;

  host.innerHTML = '';

  const head1 = el('div', 'row');
  head1.appendChild(btn('محصول جديد', '', () => cropForm(null, crops, farm)));
  if (editedFarm) head1.appendChild(btn('رجّع الأصل', 'sec', async () => {
    if (!confirm('هيتمسح تعديل الأرض كله وترجع للنسخة الأصلية. متأكد؟')) return;
    await rpc('admin_game_config_delete', { p_key: 'farm' }); toast('رجع الأصل'); await go('farm');
  }));
  const c1 = card('المحاصيل' + (editedFarm ? ' (معدّلة)' : ''), head1);
  const b1 = el('div'); b1.style.marginTop = '6px'; c1.appendChild(b1);
  table(b1, [
    { label: 'الاسم', render: x => x.name },
    { label: 'الموسم', render: x => x.season || '—' },
    { label: 'الشهور', render: x => monthsText(x.months) || '—' },
    { label: 'ساعات النمو', render: x => String(num(x.growH)) },
    { label: 'ساعات الري', render: x => String(num(x.waterH)) },
    { label: 'أكل', render: x => String(num(x.food)) },
    { label: 'ذهب', render: x => String(num(x.gold)) },
    { label: 'تكلفة البذور', render: x => String(num(x.seedCost)) },
    { label: 'المسافات', render: x => x.spacing || '—' },
    { label: '', cls: 'acts', render: x => {
        const w = el('div', 'acts');
        w.appendChild(btn('تعديل', 'sec', () => cropForm(x, crops, farm)));
        w.appendChild(btn('حذف', 'danger', async () => {
          if (!confirm('حذف ' + (x.name || x.id) + '؟')) return;
          await saveSection('farm', Object.assign({}, farm, { crops: crops.filter(y => y !== x) }));
        }));
        return w;
      } }
  ], crops, 'مفيش محاصيل — دوس «محصول جديد».');
  host.appendChild(c1);

  const head2 = el('div', 'row');
  head2.appendChild(btn('سؤال جديد', '', () => fqForm(null, fqRows, farm)));
  const c2 = card('أسئلة الأرض', head2);
  const b2 = el('div'); b2.style.marginTop = '6px'; c2.appendChild(b2);
  table(b2, [
    { label: 'المجموعة', render: x => x.__g },
    { label: 'السؤال', render: x => x.q },
    { label: 'الاختيارات', render: x => (Array.isArray(x.a) ? x.a.join(' / ') : '') },
    { label: 'الصح', render: x => (Array.isArray(x.a) && x.a[num(x.c)] != null ? x.a[num(x.c)] : '—') },
    { label: 'ليه', render: x => x.why || '—' },
    { label: '', cls: 'acts', render: x => {
        const w = el('div', 'acts');
        w.appendChild(btn('تعديل', 'sec', () => fqForm(x, fqRows, farm)));
        w.appendChild(btn('حذف', 'danger', async () => {
          if (!confirm('حذف السؤال؟')) return;
          await saveSection('farm', Object.assign({}, farm, { questions: fqToGroups(fqRows.filter(y => y !== x)) }));
        }));
        return w;
      } }
  ], fqRows, 'مفيش أسئلة — دوس «سؤال جديد».');
  host.appendChild(c2);

  const head3 = el('div', 'row');
  head3.appendChild(btn('مهمة جديدة', '', () => missionForm(null, missions)));
  if (editedMis) head3.appendChild(btn('رجّع الأصل', 'sec', async () => {
    if (!confirm('هيتمسح تعديل المهام وترجع النسخة الأصلية. متأكد؟')) return;
    await rpc('admin_game_config_delete', { p_key: 'missions' }); toast('رجع الأصل'); await go('farm');
  }));
  const c3 = card('المهام' + (editedMis ? ' (معدّلة)' : ''), head3);
  const b3 = el('div'); b3.style.marginTop = '6px'; c3.appendChild(b3);
  table(b3, [
    { label: 'المهمة', render: x => x.t },
    { label: 'النوع', render: x => x.kind || '—' },
    { label: 'العدد', render: x => (x.n == null ? '—' : String(x.n)) },
    { label: 'الوجهة', render: x => x.go || '—' },
    { label: '', cls: 'acts', render: x => {
        const w = el('div', 'acts');
        w.appendChild(btn('تعديل', 'sec', () => missionForm(x, missions)));
        w.appendChild(btn('حذف', 'danger', async () => {
          if (!confirm('حذف المهمة؟')) return;
          await saveSection('missions', missions.filter(y => y !== x));
        }));
        return w;
      } }
  ], missions, 'مفيش مهام.');
  host.appendChild(c3);

  const note = el('div', 'muted', editedFarm || editedMis
    ? 'التعديلات محفوظة على السيرفر واللعبة بتقراها أول ما تفتح.'
    : 'اللعبة شغالة دلوقتي على المحتوى المدمج — أي حفظ هنا يبقى تعديل فوقه.');
  note.style.marginTop = '10px';
  host.appendChild(note);
};

function cropForm(c, crops, farmBase) {
  modal(c ? 'تعديل محصول' : 'محصول جديد', (body) => {
    const id = field(body, 'المعرّف (إنجليزي)', input('text', c ? c.id : ''));
    id.dir = 'ltr';
    const name = field(body, 'الاسم', input('text', c ? c.name : ''));
    const season = field(body, 'الموسم', input('text', c ? (c.season || '') : ''));
    const months = field(body, 'الشهور (أرقام من ١ لـ١٢ مفصولة بفاصلة)', input('text', c ? monthsText(c.months) : ''));
    months.dir = 'ltr';
    const growH = field(body, 'ساعات النمو', input('number', c ? c.growH : 4));
    const waterH = field(body, 'ساعات الري', input('number', c ? c.waterH : 2));
    const food = field(body, 'قيمة الأكل', input('number', c ? c.food : 0));
    const gold = field(body, 'الذهب', input('number', c ? c.gold : 0));
    const seedCost = field(body, 'تكلفة البذور', input('number', c ? c.seedCost : 0));
    const spacing = field(body, 'المسافات', input('text', c ? (c.spacing || '') : ''));
    const err = el('div', 'err'); err.hidden = true; body.appendChild(err);
    body.appendChild(btn('حفظ', '', async (ev) => {
      const b = ev.target; showErr(err, '');
      const i = (id.value || '').trim();
      const n = (name.value || '').trim();
      if (!i || !n) { showErr(err, 'المعرّف والاسم مطلوبين.'); return; }
      b.disabled = true;
      const item = {
        id: i, name: n, season: (season.value || '').trim(),
        months: monthsParse(months.value),
        growH: Number(growH.value || 0), waterH: Number(waterH.value || 0),
        food: Number(food.value || 0), gold: Number(gold.value || 0),
        seedCost: Number(seedCost.value || 0), spacing: (spacing.value || '').trim()
      };
      const next = c ? crops.map(x => x === c ? item : x) : crops.concat([item]);
      try { await saveSection('farm', Object.assign({}, farmBase, { crops: next })); }
      catch (e) { showErr(err, errAr(e)); b.disabled = false; }
    }));
  });
}

function fqFromGroups(g) {
  const rows = [];
  if (g && typeof g === 'object' && !Array.isArray(g)) {
    Object.keys(g).forEach(k => {
      (Array.isArray(g[k]) ? g[k] : []).forEach(it => rows.push(Object.assign({ __g: k }, it)));
    });
  }
  return rows;
}

function fqToGroups(rows) {
  const out = {};
  rows.forEach(r => {
    const g = r.__g || 'عام';
    if (!out[g]) out[g] = [];
    out[g].push({ q: r.q, a: r.a, c: r.c, why: r.why });
  });
  return out;
}

function fqForm(q, fqRows, farmBase) {
  modal(q ? 'تعديل سؤال الأرض' : 'سؤال أرض جديد', (body) => {
    const grp = field(body, 'المجموعة (إنجليزي — مثال: soil)', input('text', q ? q.__g : (fqRows[0] ? fqRows[0].__g : 'soil')));
    grp.dir = 'ltr';
    const qq = field(body, 'السؤال', textarea(q ? q.q : '', 2));
    const opts = [0, 1, 2, 3].map(k => field(body, 'الاختيار ' + (k + 1), input('text', q && q.a ? (q.a[k] || '') : '')));
    const correct = field(body, 'رقم الاختيار الصح (١ لـ٤)', input('number', q ? (num(q.c) + 1) : 1));
    const why = field(body, 'ليه (الشرح)', textarea(q ? (q.why || '') : '', 2));
    const err = el('div', 'err'); err.hidden = true; body.appendChild(err);
    body.appendChild(btn('حفظ', '', async (ev) => {
      const b = ev.target; showErr(err, '');
      const text = (qq.value || '').trim();
      const a = opts.map(o => (o.value || '').trim());
      const g = (grp.value || '').trim();
      if (!g) { showErr(err, 'اكتب اسم المجموعة (إنجليزي).'); return; }
      if (!text || a.some(x => !x)) { showErr(err, 'السؤال والاختيارات الأربعة مطلوبين.'); return; }
      const cIdx = Math.min(3, Math.max(0, Number(correct.value || 1) - 1));
      b.disabled = true;
      const item = { __g: g, q: text, a: a, c: cIdx, why: (why.value || '').trim() };
      const next = q ? fqRows.map(x => x === q ? item : x) : fqRows.concat([item]);
      try { await saveSection('farm', Object.assign({}, farmBase, { questions: fqToGroups(next) })); }
      catch (e) { showErr(err, errAr(e)); b.disabled = false; }
    }));
  });
}

function missionForm(m, missions) {
  modal(m ? 'تعديل مهمة' : 'مهمة جديدة', (body) => {
    const t = field(body, 'نص المهمة', textarea(m ? m.t : '', 2));
    const kind = field(body, 'النوع (kind)', input('text', m ? (m.kind || '') : ''));
    kind.dir = 'ltr';
    const n = field(body, 'العدد المطلوب', input('number', m && m.n != null ? m.n : 1));
    const go_ = field(body, 'الوجهة (go)', input('text', m ? (m.go || '') : ''));
    go_.dir = 'ltr';
    const err = el('div', 'err'); err.hidden = true; body.appendChild(err);
    body.appendChild(btn('حفظ', '', async (ev) => {
      const b = ev.target; showErr(err, '');
      const text = (t.value || '').trim();
      if (!text) { showErr(err, 'نص المهمة مطلوب.'); return; }
      b.disabled = true;
      const item = { t: text, kind: (kind.value || '').trim(), n: Number(n.value || 1), go: (go_.value || '').trim() };
      const next = m ? missions.map(x => x === m ? item : x) : missions.concat([item]);
      try { await saveSection('missions', next); }
      catch (e) { showErr(err, errAr(e)); b.disabled = false; }
    }));
  });
}

/* ============================== طباعة كروت الأكواد ============================== */
function printCards(opts) {
  const esc = (v) => String(v == null ? '' : v).replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));
  const gameUrl = (typeof CFG !== 'undefined' && CFG.gameUrl) ? CFG.gameUrl : '';
  const cards = (opts.codes || []).map(c => {
    const used = !!c.used;
    return '<div class="card' + (used ? ' used' : '') + '">'
      + '<div class="top"></div>'
      + '<div class="body">'
      + '<div class="qr">' + qrSvgTag(c.code, 2, 3) + '</div>'
      + '<div class="code">' + esc(c.code) + '</div>'
      + '<div class="cls">' + esc(opts.className) + ' · ' + esc(opts.classCode) + '</div>'
      + (opts.schoolName ? '<div class="meta">' + esc(opts.schoolName) + '</div>' : '')
      + (opts.teacherName ? '<div class="meta">' + esc(opts.teacherName) + '</div>' : '')
      + '<div class="hint">افتح اللعبة واكتب الكود</div>'
      + (used ? '<div class="stamp">مستخدم</div>' : '')
      + '</div></div>';
  }).join('');
  const html = '<!doctype html><html lang="ar" dir="rtl"><head><meta charset="utf-8">'
    + '<title>كروت أكواد ' + esc(opts.className) + '</title><style>'
    + '@page{size:A4;margin:5mm}'
    + '*{box-sizing:border-box}'
    + 'html,body{background:#fff;color:#000;margin:0;padding:0;font-family:"Segoe UI",Tahoma,Arial,sans-serif}'
    + 'body{padding:3mm;position:relative}'
    + '.bar{display:flex;gap:4mm;align-items:center;justify-content:space-between;padding:0 0 3mm;max-width:194mm;margin:0 auto}'
    + '.bar label{font-size:3.2mm;color:#3b4450}'
    + '.bar button{font:inherit;font-size:3.5mm;padding:2mm 4mm;border:0.3mm solid #0f766e;color:#0f766e;background:#fff;border-radius:1.5mm;cursor:pointer}'
    + '.phead{display:flex;align-items:flex-end;justify-content:space-between;gap:4mm;padding:0 0 2mm;max-width:194mm;margin:0 auto}'
    + '.brand{font-size:5.4mm;font-weight:800;color:#0f766e;white-space:nowrap}'
    + '.brand .mk{color:#c9a227;font-size:4.6mm}'
    + '.phead .side{font-size:3.2mm;text-align:left;line-height:1.35;color:#16202b}'
    + '.phead .side b{font-size:3.7mm;color:#0f766e}'
    + '.url{font-size:2.1mm;direction:ltr;unicode-bidi:embed;color:#3b4450}'
    + '.rule{height:1mm;background:#0f766e;border-bottom:0.5mm solid #c9a227;max-width:194mm;margin:0 auto 4mm}'
    + '.grid{display:grid;grid-template-columns:repeat(6,1fr);gap:3mm;width:194mm;max-width:194mm;margin:0 auto}'
    + '.card{background:#fff;border:0.3mm dashed #c9a227;border-radius:2.5mm;height:49mm;overflow:hidden;display:flex;flex-direction:column;break-inside:avoid;page-break-inside:avoid}'
    + '.card .top{height:2mm;background:#0f766e;border-bottom:0.6mm solid #c9a227;flex:0 0 auto}'
    + '.card .body{flex:1 1 auto;display:flex;flex-direction:column;justify-content:center;align-items:center;gap:0.7mm;padding:1.5mm 1mm;text-align:center}'
    + '.card .qr{width:15mm;height:15mm;flex:0 0 auto}'
    + '.card .qr svg{width:100%;height:100%;display:block}'
    + '.card .code{font-size:4.6mm;font-weight:800;direction:ltr;line-height:1.1;white-space:nowrap;color:#000}'
    + '.card .cls{font-size:2.4mm;font-weight:700;color:#0f766e}'
    + '.card .meta{font-size:2.2mm;line-height:1.25;color:#3b4450}'
    + '.card .hint{font-size:1.9mm;line-height:1.25;color:#667085}'
    + '.card .stamp{font-size:2.4mm;font-weight:700;color:#b42318}'
    + '.card.used{display:none}'
    + 'body.show-used .card.used{display:flex}'
    + '.marks{display:none}'
    + '.marks i{position:absolute;width:4mm;height:4mm}'
    + '.marks i:nth-child(1){top:0;right:0;border-top:0.25mm solid #000;border-right:0.25mm solid #000}'
    + '.marks i:nth-child(2){top:0;left:0;border-top:0.25mm solid #000;border-left:0.25mm solid #000}'
    + '.marks i:nth-child(3){bottom:0;right:0;border-bottom:0.25mm solid #000;border-right:0.25mm solid #000}'
    + '.marks i:nth-child(4){bottom:0;left:0;border-bottom:0.25mm solid #000;border-left:0.25mm solid #000}'
    + '@media print{.bar{display:none}.marks{display:block}}'
    + '</style></head><body>'
    + '<div class="bar"><label><input type="checkbox" onchange="document.body.classList.toggle(\'show-used\',this.checked)"> إظهار الأكواد المستخدمة</label>'
    + '<button onclick="window.print()">طباعة</button></div>'
    + '<div class="phead"><div class="brand"><span class="mk">◈</span> مدينة العلم</div>'
    + '<div class="side"><div><b>كروت أكواد</b> — ' + esc(opts.className) + ' · ' + esc(opts.classCode) + '</div>'
    + '<div class="url">افتح اللعبة: ' + esc(gameUrl) + ' واكتب الكود</div></div></div>'
    + '<div class="rule"></div>'
    + '<div class="marks"><i></i><i></i><i></i><i></i></div>'
    + '<div class="grid">' + cards + '</div></body></html>';
  const w = window.open('', '_blank');
  if (!w) { toast('المتصفح منع فتح نافذة الطباعة'); return; }
  w.document.open(); w.document.write(html); w.document.close();
}

/* ============================== الإقلاع ============================== */
/* الشكل بيظهر فورًا: القايمة والهيدر من HTML، والدور من آخر دخول متخزن محليًا.
   اللي بيتأكد من السيرفر هو whoami بعد كده — ولو الدور اتغير بنعيد بناء القايمة. */
const CACHE_KEY = 'madina_panel_me';

function show(view) {
  ['view-boot', 'view-login', 'view-app'].forEach(v => { const n = $(v); if (n) n.hidden = v !== view; });
}

function readMe() {
  try { return JSON.parse(localStorage.getItem(CACHE_KEY) || 'null'); } catch (e) { return null; }
}
function writeMe(v) { try { localStorage.setItem(CACHE_KEY, JSON.stringify(v || {})); } catch (e) {} }
function hasStoredSession() {
  try { return Object.keys(localStorage).some(k => k.indexOf('-auth-token') >= 0); } catch (e) { return false; }
}
function roleBadge() {
  return S.role === 'admin' ? 'إدارة' : ('معلم · ' + ((S.who && S.who.teacher_uid) || '—'));
}

/* بيرسم القايمة والهيدر والهيكل العظمي من غير أي بيانات */
function paintShell(role, email) {
  S.role = role;
  $('role-badge').textContent = role === 'admin' ? 'إدارة' : 'معلم';
  $('who').textContent = email || '';
  const first = role === 'admin' ? 'overview' : 't-home';
  if (!S.screen || !navItems().some(([id]) => id === S.screen)) S.screen = first;
  buildNav();
  document.querySelectorAll('#nav button').forEach(b => b.classList.toggle('on', b.dataset.screen === S.screen));
  $('screen-title').textContent = TITLES[S.screen] || '';
  skeleton($('screen'));
  show('view-app');
  mark('shell');
}

async function initSupabase() {
  const mod = await import('https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2/+esm');
  S.sb = mod.createClient(CFG.projectUrl, CFG.anonKey, { auth: { persistSession: true } });
  S.sb.auth.onAuthStateChange((_e, session) => { S.session = session; if (session) enterApp(); else show('view-login'); });
  const { data } = await S.sb.auth.getSession();
  S.session = data && data.session;
  if (S.session) await enterApp(); else show('view-login');
}

let _enterUid = null, _enterAt = 0;
async function enterApp() {
  const uid = (S.session && S.session.user && S.session.user.id) || null;
  const now = Date.now();
  if (uid && uid === _enterUid && now - _enterAt < 5000) return;
  _enterUid = uid; _enterAt = now;
  if (S.pickUid && S.pickUid !== uid) pickClear();
  S.pickUid = uid;

  const me = readMe();
  if (!S.role && me && me.role) paintShell(me.role, me.email);
  if (S.role) { show('view-app'); if (!$('screen').firstChild) skeleton($('screen')); }
  else { show('view-boot'); }

  /* البيانات بتبدأ في نفس وقت whoami — مش بعدها */
  const firstP = S.screen ? go(S.screen) : null;

  try {
    S.who = await rpc('whoami');
  } catch (e) {
    if (firstP) firstP.catch(() => {});
    showErr($('err-app'), errAr(e));
    return;
  }
  mark('whoami');
  const role = S.who.admin ? 'admin' : 'teacher';
  const changed = S.role !== role;
  writeMe({ role: role, email: S.who.email || '' });
  S.role = role;
  show('view-app');
  $('role-badge').textContent = roleBadge();
  $('who').textContent = S.who.email || '';
  buildNav();
  document.querySelectorAll('#nav button').forEach(b => b.classList.toggle('on', b.dataset.screen === S.screen));
  if (changed || !S.screen) {
    if (firstP) firstP.catch(() => {});
    await go(role === 'admin' ? 'overview' : 't-home');
  } else if (firstP) {
    await firstP;
  }
  mark('ready');
  bellRefresh();
}

function setLoginRole(role) {
  S.loginRole = role;
  const t = $('role-teacher'), a = $('role-admin');
  if (t && a) {
    t.className = 'btn' + (role === 'teacher' ? '' : ' quiet');
    a.className = 'btn' + (role === 'admin' ? '' : ' quiet');
  }
  const lab = $('login-id-label'), inp = $('login-email');
  if (lab) lab.textContent = role === 'admin' ? 'الإيميل' : 'كود المعلم (TCH-…)';
  if (inp) { inp.placeholder = role === 'admin' ? 'name@example.com' : 'TCH-XXXXX'; inp.value = ''; }
  showErr($('login-err'), '');
}
// لو الـHTML مش فيه تبويبات الأدوار، نضيفها هنا (الواجهة بس — الصلاحيات من السيرفر)
(function ensureRoleTabs() {
  if (document.getElementById('role-tabs')) return;
  const form = document.getElementById('login-form');
  if (!form || !form.parentNode) return;
  const wrap = document.createElement('div');
  wrap.id = 'role-tabs';
  wrap.style.cssText = 'display:flex;gap:8px;margin-top:14px';
  const t = document.createElement('button');
  t.type = 'button'; t.id = 'role-teacher'; t.className = 'btn'; t.textContent = 'معلم';
  t.style.cssText = 'flex:1;padding:11px';
  const a = document.createElement('button');
  a.type = 'button'; a.id = 'role-admin'; a.className = 'btn quiet'; a.textContent = 'موظف';
  a.style.cssText = 'flex:1;padding:11px';
  wrap.appendChild(t); wrap.appendChild(a);
  form.parentNode.insertBefore(wrap, form);
})();

S.loginRole = 'teacher';
if ($('role-teacher')) $('role-teacher').onclick = () => setLoginRole('teacher');
if ($('role-admin')) $('role-admin').onclick = () => setLoginRole('admin');
setLoginRole('teacher');

$('login-form').addEventListener('submit', async (e) => {
  e.preventDefault();
  showErr($('login-err'), '');
  const b = $('btn-login'); b.disabled = true; b.textContent = 'بندخل...';
  try {
    const idRaw = $('login-email').value.trim();
    const looksEmail = idRaw.indexOf('@') > 0;
    if (S.loginRole === 'admin' || looksEmail) {
      const { error } = await S.sb.auth.signInWithPassword({ email: idRaw, password: $('login-pass').value });
      if (error) throw new Error('bad_credentials');
    } else {
      if (!/^TCH-/i.test(idRaw)) throw new Error('bad_uid_format');
      const res = await apiCall('/login', { id: idRaw.toUpperCase(), password: $('login-pass').value });
      if (!res || !res.session || !res.session.access_token) throw new Error('bad_credentials');
      const { error } = await S.sb.auth.setSession({ access_token: res.session.access_token, refresh_token: res.session.refresh_token });
      if (error) throw new Error('bad_credentials');
    }
  } catch (e) {
    const msg = String((e && e.message) || e);
    showErr($('login-err'), msg === 'bad_uid_format'
      ? 'اكتب كود المعلم بالشكل TCH-XXXXX، أو اختار «موظف» لو بتدخل بإيميل.'
      : (S.loginRole === 'admin' ? 'الإيميل أو كلمة السر غلط.' : 'الكود أو كلمة السر غلط.'));
  }
  b.disabled = false; b.textContent = 'دخول';
});

$('btn-out').onclick = async () => {
  try { await S.sb.auth.signOut(); } catch (e) {}
  S.session = null; S.screen = null; S.role = null; S.who = null;
  writeMe(null);
  pickClear();
  document.body.classList.remove('has-pickbar');
  $('screen').innerHTML = '';
  $('nav').innerHTML = '';
  show('view-login');
};
$('btn-menu').setAttribute('aria-controls', 'sidebar');
$('btn-menu').setAttribute('aria-expanded', 'false');
$('btn-menu').onclick = () => {
  const open = $('sidebar').classList.toggle('open');
  $('btn-menu').setAttribute('aria-expanded', open ? 'true' : 'false');
};

/* الإقلاع:
   - فيه جلسة محفوظة؟ نرسم القايمة والهيدر والهيكل العظمي فورًا من آخر دور معروف.
   - مفيش جلسة؟ شاشة الدخول تظهر فورًا، والزرار بس هو اللي يستنى المكتبة. */
(function bootStart() {
  const me = readMe();
  const signed = hasStoredSession();
  if (signed && me && me.role) { paintShell(me.role, me.email); }
  else if (signed) { show('view-boot'); }
  else { show('view-login'); }
  mark('boot-shown');
})();

$('btn-login').disabled = true;
$('btn-login').textContent = 'بنجهّز...';
initSupabase()
  .then(() => { $('btn-login').disabled = false; $('btn-login').textContent = 'دخول'; })
  .catch(() => {
    show('view-login');
    $('btn-login').disabled = true;
    $('btn-login').textContent = 'دخول';
    showErr($('login-err'), 'مش قادر أحمّل الاتصال، جرّب تحديث الصفحة.');
  });

/* =====================================================================
   وضع الفصل — مسابقة على البروجكتر (فكرة «لماح») بأسئلة المنهج
   المعلم بيعمل جلسة هنا، بيفتح اللعبة على البروجكتر بلينك الجلسة،
   وبعد المباراة بيعتمد الفايز → ١٠٠ نقطة للفصل في مسابقة الأسبوع (مرة واحدة).
   ===================================================================== */
const CLASS_GAME_URL = 'https://maxzero20261-design.github.io/madina-city/madina-city.html';
const CLASS_SUBJECTS = ['عربي', 'رياضيات', 'دين', 'تاريخ', 'جغرافيا', 'علوم', 'تكنولوجيا', 'فقه', 'منهج ممتع'];
const CLASS_LINKS_KEY = 'madina-class-links-v1';

function classKeys() {
  try { return JSON.parse(localStorage.getItem(CLASS_LINKS_KEY) || '{}'); } catch (e) { return {}; }
}
function classKeySave(id, key) {
  const m = classKeys(); m[id] = key;
  try { localStorage.setItem(CLASS_LINKS_KEY, JSON.stringify(m)); } catch (e) {}
}
function classUrls(id, key) {
  // اللعبة بتقرا الفصل من cls وتوكن المضيف من h (assets/app-classbooks.js)،
  // وشاشة العرض (assets/app-class.js) ماببتقراش غير ?class=display.
  const q = '?class=host&cls=' + encodeURIComponent(id) + '&h=' + encodeURIComponent(key);
  const d = '?class=display';
  return { host: CLASS_GAME_URL + q, display: CLASS_GAME_URL + d };
}

function classLinkRow(label, url) {
  const row = el('div', 'row');
  row.style.cssText = 'gap:8px;flex-wrap:wrap;margin-top:6px;align-items:center';
  row.appendChild(el('span', 'muted', label));
  const a = el('a', 'mono', url);
  a.href = url; a.target = '_blank'; a.rel = 'noopener';
  a.style.cssText = 'direction:ltr;word-break:break-all;font-size:12px;flex:1 1 240px';
  row.appendChild(a);
  row.appendChild(btn('نسخ', 'sec', () => copyText(url)));
  return row;
}

SCREENS['t-class'] = async (host) => { await SCREENS.classGame(host); };

SCREENS.classGame = async (host) => {
  host.innerHTML = '';
  let rows = [];
  try {
    rows = ((await rpc('admin_classes_list')) || []).filter(r => !r.archived);
  } catch (e) { toast(errText(e), true); }
  const nameOf = {};
  rows.forEach(r => { nameOf[r.class_id] = r.name; });

  let sessions = [], noFn = false;
  try { sessions = (await rpc('class_session_list', { p_limit: 20 })) || []; }
  catch (e) { noFn = /find|exist|schema cache|does not/i.test(errText(e)); }

  if (noFn) {
    const w = card('وضع الفصل');
    w.appendChild(el('div', 'hint', 'شاشة وضع الفصل محتاجة migration_v39_class_mode.sql يترفع على القاعدة الأول.'));
    host.appendChild(w);
    return;
  }

  /* ---------------- جلسة جديدة ---------------- */
  const c = card('جلسة جديدة');
  c.appendChild(el('p', 'sub', 'اختار المادة والفصول (٢ لـ٤). اللعبة بتفتح على البروجكتر، والفرق بتبقى الفصول اللي هتختارها.'));
  const subj = el('select');
  subj.style.cssText = 'font:inherit;padding:8px 10px;border-radius:8px;border:1px solid var(--line,#3a2c15);background:#120d06;color:inherit;min-width:160px';
  CLASS_SUBJECTS.forEach(s => { const o = el('option', null, s); o.value = s; subj.appendChild(o); });
  const srow = el('div', 'row');
  srow.style.cssText = 'gap:10px;flex-wrap:wrap;align-items:center;margin-top:6px';
  srow.appendChild(el('span', 'muted', 'المادة'));
  srow.appendChild(subj);
  c.appendChild(srow);

  const pick = el('div');
  pick.style.cssText = 'display:flex;flex-wrap:wrap;gap:10px;margin-top:10px';
  const boxes = [];
  rows.forEach(r => {
    const lab = el('label', 'row');
    lab.style.cssText = 'gap:6px;align-items:center;padding:6px 10px;border:1px solid var(--line,#3a2c15);border-radius:8px;cursor:pointer';
    const cb = el('input'); cb.type = 'checkbox'; cb.value = r.class_id;
    cb.style.cssText = 'width:18px;height:18px;margin:0;accent-color:#c9a227;flex:0 0 auto';
    lab.appendChild(cb);
    lab.appendChild(el('span', null, r.name + (r.code ? ' · ' + r.code : '')));
    cb.addEventListener('change', () => {
      const on = boxes.filter(x => x.checked);
      if (on.length > 4) { cb.checked = false; toast('أقصى عدد فصول في المباراة ٤', true); }
      syncPick();
    });
    boxes.push(cb);
    pick.appendChild(lab);
  });
  c.appendChild(pick);
  const pickHint = el('div', 'hint', '');
  c.appendChild(pickHint);
  function syncPick() {
    const n = boxes.filter(x => x.checked).length;
    pickHint.textContent = n < 2 ? 'اختار فصلين على الأقل.' : (n + ' فصول — تمام.');
  }
  syncPick();

  const links = el('div');
  c.appendChild(links);

  const go1 = btn('اعمل جلسة', '', async () => {
    const ids = boxes.filter(x => x.checked).map(x => x.value);
    if (ids.length < 2 || ids.length > 4) { toast('اختار من ٢ لـ٤ فصول', true); return; }
    go1.disabled = true;
    try {
      const teams = ids.map(id => ({ name: nameOf[id] || 'فصل', class_id: id }));
      const r = await rpc('class_session_create', { p_subject: subj.value, p_class_ids: ids, p_teams: teams });
      classKeySave(r.id, r.host_key);
      links.innerHTML = '';
      links.appendChild(el('p', 'sub', 'الجلسة جاهزة. افتح لينك المضيف على اللابتوب، وشاشة العرض على البروجكتر.'));
      const u = classUrls(r.id, r.host_key);
      links.appendChild(classLinkRow('شاشة المضيف', u.host));
      links.appendChild(classLinkRow('شاشة العرض', u.display));
      toast('اتعملت الجلسة');
      await go('t-class');
    } catch (e) { toast(errText(e), true); }
    go1.disabled = false;
  });
  c.appendChild(go1);
  host.appendChild(c);

  /* ---------------- الجلسات ---------------- */
  const sc = card('الجلسات', btn('تحديث', 'sec', () => go('t-class')));
  const keys = classKeys();
  const box = el('div');
  sc.appendChild(box);
  const statusPill = (st) => {
    if (st === 'awarded') return pill('اتعمدت', 'ok');
    if (st === 'finished') return pill('خلصت — مستنية الاعتماد', 'warn');
    if (st === 'canceled') return pill('ملغية', 'bad');
    return pill('مفتوحة', '');
  };
  table(box, [
    { label: 'التاريخ', render: r => fmtDate(r.created_at) },
    { label: 'المادة', render: r => r.subject },
    { label: 'الفصول', render: r => (r.class_ids || []).map(id => nameOf[id] || '—').join(' + ') },
    { label: 'الحالة', render: r => statusPill(r.status) },
    { label: 'الفايز', render: r => r.winner_class_id ? (nameOf[r.winner_class_id] || '—') : '—' },
    { label: '', cls: 'acts', render: r => {
        const w = el('div', 'acts');
        if (r.status === 'finished') {
          w.appendChild(btn('اعتمد الفايز', '', () => awardModal(r, nameOf)));
        } else if (r.status === 'open' && keys[r.id]) {
          const u = classUrls(r.id, keys[r.id]);
          const a = el('a', 'btn sec sm', 'لينك المضيف');
          a.href = u.host; a.target = '_blank'; a.rel = 'noopener';
          w.appendChild(a);
        } else if (r.status === 'awarded') {
          w.appendChild(el('span', 'muted', '١٠٠ نقطة اتحسبت'));
        }
        return w;
      } }
  ], sessions, 'مفيش جلسات لسه. اعمل جلسة من فوق.');
  host.appendChild(sc);

  const info = card('إزاي بتتحسب في المسابقة');
  info.appendChild(el('div', 'hint', 'الفصل الفايز في المباراة بياخد ١٠٠ نقطة على مسابقة الأسبوع، وبحد أقصى مباراة واحدة محسوبة لكل فصل في نفس الأسبوع. المبلغ قابل للتغيير من إعدادات المسابقة (class_mode_points).'));
  host.appendChild(info);
};

function awardModal(session, nameOf) {
  const teams = (session.teams && session.teams.length) ? session.teams : (session.class_ids || []).map((id, i) => ({ name: nameOf[id] || ('فصل ' + (i + 1)), class_id: id, score: 0 }));
  modal('اعتماد الفايز — ' + (session.subject || ''), (body) => {
    body.appendChild(el('p', 'sub', 'اختار الفريق الفايز. الاعتماد بيدّي الفصل ١٠٠ نقطة في مسابقة الأسبوع، ومش بيتكرر لنفس الفصل في نفس الأسبوع.'));
    let sel = -1;
    const wrap = el('div');
    wrap.style.cssText = 'display:flex;flex-direction:column;gap:8px;margin:10px 0';
    teams.forEach((t, i) => {
      const lab = el('label', 'row');
      lab.style.cssText = 'gap:8px;align-items:center;padding:8px 10px;border:1px solid var(--line,#3a2c15);border-radius:8px;cursor:pointer';
      const rb = el('input'); rb.type = 'radio'; rb.name = 'clsWin'; rb.value = String(i);
      rb.style.cssText = 'width:18px;height:18px;margin:0;accent-color:#c9a227;flex:0 0 auto';
      rb.addEventListener('change', () => { sel = i; });
      lab.appendChild(rb);
      lab.appendChild(el('b', null, t.name || ('فصل ' + (i + 1))));
      if (t.score != null) lab.appendChild(el('span', 'muted', ' · ' + num(t.score) + ' نقطة'));
      wrap.appendChild(lab);
    });
    body.appendChild(wrap);
    const err = el('div', 'err'); err.hidden = true;
    body.appendChild(err);
    const b = btn('اعتمد', '', async () => {
      if (sel < 0) { showErr(err, 'اختار الفريق الأول.'); return; }
      b.disabled = true;
      try {
        const res = await rpc('class_session_award', { p_id: session.id, p_winner_index: sel });
        if (res && res.awarded) { toast('اتحسبت ' + num(res.points) + ' نقطة لـ' + (nameOf[res.class_id] || 'الفصل')); closeModal(); await go('t-class'); }
        else if (res && res.reason === 'class_already_counted_this_week') { showErr(err, 'الفصل ده اتحسب له مباراة في نفس الأسبوع بالفعل.'); }
        else if (res && res.already) { showErr(err, 'الجلسة دي اتعمدت قبل كده.'); }
        else { showErr(err, 'ماحصلش اعتماد.'); }
      } catch (e) { showErr(err, errText(e)); }
      b.disabled = false;
    });
    body.appendChild(b);
  });
}
