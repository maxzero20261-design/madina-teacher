import { CFG } from './config.js';

/* =====================================================================
   مدينة العلم — لوحة المعلم
   صفحة واحدة، مفيش build. بتتكلم مع Edge Function اسمها teacher-api.
   كل الصلاحيات على السيرفر؛ اللوحة مجرد عرض.
   ===================================================================== */

const CFG_KEY = 'madina-teacher-cfg-v1';
// إعدادات الاتصال مدموجة — مفيش أي شاشة إعداد ولا مفاتيح للمستخدم
const DEFAULT_CFG = CFG;

const S = {
  cfg: null,
  sb: null,
  session: null,
  mock: false,
  classes: [],
  currentId: null,
  students: [],
  questions: [],
  tab: 'students',
  busy: false
};

const $ = (id) => document.getElementById(id);
const el = (tag, cls, text) => {
  const n = document.createElement(tag);
  if (cls) n.className = cls;
  if (text != null) n.textContent = text;
  return n;
};

/* ---------------------------- أدوات ---------------------------- */

function toast(msg, bad) {
  const t = $('toast');
  t.textContent = msg;
  t.className = 'toast on' + (bad ? ' bad' : '');
  clearTimeout(toast._t);
  toast._t = setTimeout(() => { t.className = 'toast'; }, 2600);
}

function showErr(node, msg) {
  if (!node) return;
  node.textContent = msg || '';
  node.hidden = !msg;
}

async function rpcCall(name, args) {
  const { data, error } = await S.sb.rpc(name, args || {});
  if (error) throw new Error(error.message || String(error));
  return data;
}

function fmtDate(iso) {
  if (!iso) return '—';
  try {
    const d = new Date(iso);
    if (isNaN(d)) return '—';
    const now = Date.now();
    const diff = (now - d.getTime()) / 1000;
    if (diff < 60) return 'دلوقتي';
    if (diff < 3600) return `قبل ${Math.floor(diff / 60)} د`;
    if (diff < 86400) return `قبل ${Math.floor(diff / 3600)} س`;
    if (diff < 86400 * 7) return `قبل ${Math.floor(diff / 86400)} يوم`;
    return d.toLocaleDateString('ar-EG', { day: 'numeric', month: 'short' });
  } catch (e) { return '—'; }
}

function pct(v) {
  const n = Number(v);
  return isFinite(n) ? n.toFixed(1).replace(/\.0$/, '') : '0';
}

function deriveApiUrl(projectUrl) {
  const u = String(projectUrl || '').trim().replace(/\/+$/, '');
  if (!u) return '';
  if (/\/functions\/v1\/[^/]+$/.test(u)) return u;             // رابط الدالة كامل
  return u + '/functions/v1/teacher-api';
}

function loadCfg() {
  try { return JSON.parse(localStorage.getItem(CFG_KEY) || 'null'); } catch (e) { return null; }
}
function saveCfg(cfg) {
  try { localStorage.setItem(CFG_KEY, JSON.stringify(cfg)); } catch (e) {}
}
function clearCfg() {
  try { localStorage.removeItem(CFG_KEY); } catch (e) {}
}

/* ---------------------------- API ---------------------------- */

async function api(path, opts = {}) {
  if (S.mock) return mockApi(path, opts);
  const token = S.session && S.session.access_token;
  if (!token) throw new Error('not_signed_in');
  const res = await fetch(S.cfg.apiUrl + path, {
    method: opts.method || 'GET',
    headers: {
      'content-type': 'application/json',
      authorization: 'Bearer ' + token
    },
    body: opts.body ? JSON.stringify(opts.body) : undefined
  });
  let body = null;
  try { body = await res.json(); } catch (e) { body = null; }
  if (!res.ok || (body && body.ok === false)) {
    const err = new Error((body && body.error) || ('http_' + res.status));
    err.status = res.status;
    err.body = body;
    throw err;
  }
  return body;
}

const ERR_TEXT = {
  not_signed_in: 'الجلسة انتهت. سجّل دخول تاني.',
  not_your_class: 'الفصل ده مش بتاعك.',
  not_your_student: 'الطالب ده مش في فصولك.',
  missing_class: 'اختار فصل الأول.',
  schema_missing: 'السكيما مش متشغّلة على المشروع. شغّل schema.sql في SQL Editor.',
  server_not_configured: 'الواجهة مش مضبوطة على السيرفر (SUPABASE_URL / ANON_KEY).',
  network: 'النت مش راضي يشتغل. جرّب تاني.'
};
function errText(e) {
  if (!e) return ERR_TEXT.network;
  if (e.status === 429) return 'محاولات كتير. استنى شوية وجرب تاني.';
  return ERR_TEXT[e.message] || ('حصل خطأ: ' + (e.message || 'مجهول'));
}

/* ---------------------------- الإقلاع ---------------------------- */

async function init() {
  const qs = new URLSearchParams(location.search);
  S.mock = qs.get('mock') === '1';

  if (S.mock) {
    $('demo-banner').hidden = false;
    S.cfg = { apiUrl: 'mock', gameUrl: '' };
    S.session = { user: { email: 'teacher@demo' } };
    await enterApp();
    return;
  }

  const savedCfg = loadCfg();
  S.cfg = (savedCfg && savedCfg.projectUrl && savedCfg.anonKey) ? savedCfg : DEFAULT_CFG;
  saveCfg(S.cfg);
  if (false) {
    show('view-setup');
    return;
  }
  await initSupabase();
}

function show(id) {
  ['view-setup', 'view-login', 'view-app'].forEach((v) => { $(v).hidden = v !== id; });
}

async function initSupabase() {
  try {
    const mod = await import('https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2/+esm');
    S.sb = mod.createClient(S.cfg.projectUrl, S.cfg.anonKey, {
      auth: { persistSession: true, detectSessionInUrl: true }
    });
  } catch (e) {
    show('view-login');
    showErr($('login-err'), 'مش قادر أحمّل مكتبة Supabase. اتأكد من النت، أو إن الصفحة مفتوحة على https.');
    return;
  }

  S.sb.auth.onAuthStateChange((_evt, session) => {
    S.session = session;
    if (session) { enterApp(); } else { show('view-login'); }
  });

  const { data } = await S.sb.auth.getSession();
  S.session = data && data.session;
  if (S.session) await enterApp();
  else show('view-login');
}

/* ---------------------------- الدخول ---------------------------- */

$('cfg-reload').addEventListener('click', () => location.reload());

$('login-form').addEventListener('submit', async (e) => {
  e.preventDefault();
  showErr($('login-err'), '');
  const id = $('login-email').value.trim();
  const pass = $('login-pass').value;
  if (!id || !pass) { showErr($('login-err'), 'اكتب الكود وكلمة السر.'); return; }
  const btn = $('btn-login');
  btn.disabled = true;
  btn.textContent = 'بندخل...';
  try {
    if (id.indexOf('@') >= 0) {
      const { error } = await S.sb.auth.signInWithPassword({ email: id, password: pass });
      if (error) throw error;
    } else {
      const base = deriveApiUrl(S.cfg && S.cfg.projectUrl);
      const res = await fetch(base + '/login', {
        method: 'POST',
        headers: { 'content-type': 'application/json', apikey: (S.cfg && S.cfg.anonKey) || '' },
        body: JSON.stringify({ id: id.toUpperCase(), password: pass })
      });
      let body = null;
      try { body = await res.json(); } catch (err) { body = null; }
      if (!res.ok || !body || body.ok !== true) {
        const code = (body && body.error) || ('http_' + res.status);
        const map = {
          bad_uid: 'الكود ده مش موجود. راجع الكود مع الإدارة.',
          bad_password: 'كلمة السر غلط.',
          teacher_disabled: 'الحساب معطّل. كلّم الإدارة.',
          bad_uid_format: 'شكل الكود مش صح (زي TCH-7K4M2).',
          bad_uid: 'الكود ده مش موجود. راجع الكود مع الإدارة.'
        };
        throw new Error(map[code] || code);
      }
      const { error } = await S.sb.auth.setSession({
        access_token: body.session.access_token,
        refresh_token: body.session.refresh_token
      });
      if (error) throw error;
      try { sessionStorage.setItem('madina_teacher_uid', body.uid || ''); } catch (err) {}
    }
  } catch (err) {
    const m = (err && (err.message || err.error_description)) || String(err);
    showErr($('login-err'), /invalid/i.test(m) ? 'الكود أو كلمة السر غلط.' : m);
  } finally {
    btn.disabled = false;
    btn.textContent = 'دخول';
  }
});

/* ---------------------------- التطبيق ---------------------------- */

async function enterApp() {
  show('view-app');
  let label = (S.session && S.session.user && S.session.user.email) || (S.mock ? 'teacher@demo' : '');
  try {
    const savedUid = sessionStorage.getItem('madina_teacher_uid');
    if (savedUid) label = savedUid;
  } catch (e) {}
  if (!S.mock && S.session && S.sb) {
    try {
      const { data } = await S.sb.rpc('teacher_me');
      if (data && data.uid) label = data.uid;
    } catch (e) {}
  }
  const who = $('who');
  who.innerHTML = '';
  if (label) {
    const b = el('b', null, label);
    who.appendChild(b);
  }
  const out = el('button', 'btn quiet sm', 'خروج');
  out.addEventListener('click', async () => {
    if (S.mock) { location.href = location.pathname; return; }
    await S.sb.auth.signOut();
    S.session = null;
    show('view-login');
  });
  who.appendChild(out);

  await loadClasses();
  loadPlan();
}

async function loadClasses() {
  const box = $('class-list');
  box.innerHTML = '';
  box.appendChild(el('div', 'loading')).appendChild(el('span', 'spin'));
  box.lastChild.appendChild(document.createTextNode(' بنحمّل...'));

  try {
    const body = await api('/classes');
    S.classes = (body && body.classes) || [];
  } catch (e) {
    box.innerHTML = '';
    box.appendChild(el('div', 'err', errText(e)));
    return;
  }

  box.innerHTML = '';
  if (!S.classes.length) {
    box.appendChild(el('div', 'empty', 'مفيش فصول لسه. اعمل أول فصل من تحت.'));
    return;
  }
  S.classes.forEach((c) => {
    const b = el('button', 'crow' + (c.class_id === S.currentId ? ' on' : ''));
    b.type = 'button';
    b.appendChild(el('span', 'nm', c.name));
    const mt = el('span', 'mt');
    mt.appendChild(el('span', 'code-pill', c.code));
    mt.appendChild(el('span', null, `${c.students} طالب`));
    b.appendChild(mt);
    b.addEventListener('click', () => selectClass(c.class_id));
    box.appendChild(b);
  });

  if (S.currentId && !S.classes.some((c) => c.class_id === S.currentId)) S.currentId = null;
  if (!S.currentId && S.classes.length) selectClass(S.classes[0].class_id);
  else if (S.currentId) renderDetail();
}

$('btn-new-class').addEventListener('click', async () => {
  const input = $('new-class-name');
  const name = input.value.trim();
  const errBox = $('new-class-err');
  showErr(errBox, '');
  if (!name) { showErr(errBox, 'اكتب اسم الفصل الأول.'); return; }

  const btn = $('btn-new-class');
  btn.disabled = true;
  btn.textContent = 'بنعمل...';
  try {
    const body = await api('/create-class', { method: 'POST', body: { name } });
    input.value = '';
    await loadClasses();
    if (body && body.class && body.class.class_id) {
      S.currentId = body.class.class_id;
      await loadClasses();
      showCodeModal({
        title: 'الفصل اتعمل',
        name: body.class.name,
        code: body.class.code,
        kind: 'class'
      });
    }
  } catch (e) {
    showErr(errBox, errText(e));
  } finally {
    btn.disabled = false;
    btn.textContent = 'إنشاء فصل بكود';
  }
});

async function selectClass(id) {
  S.currentId = id;
  S.tab = 'students';
  Array.from(document.querySelectorAll('.crow')).forEach((n, i) => {
    n.classList.toggle('on', S.classes[i] && S.classes[i].class_id === id);
  });
  renderDetail();
  await Promise.all([loadReport(), loadQuestions()]);
}

function currentClass() {
  return S.classes.find((c) => c.class_id === S.currentId) || null;
}

async function loadReport() {
  if (!S.currentId) return;
  const box = $('students-body');
  try {
    const body = await api('/report?class_id=' + encodeURIComponent(S.currentId));
    S.students = (body && body.rows) || [];
    renderStudents();
    renderStats();
  } catch (e) {
    if (box) box.innerHTML = `<tr><td colspan="6"><div class="err">${errText(e)}</div></td></tr>`;
  }
}

async function loadQuestions() {
  if (!S.currentId) return;
  try {
    const body = await api('/questions?class_id=' + encodeURIComponent(S.currentId));
    S.questions = (body && body.rows) || [];
    renderQuestions();
  } catch (e) {
    const box = $('questions-body');
    if (box) box.innerHTML = `<tr><td colspan="5"><div class="err">${errText(e)}</div></td></tr>`;
  }
}

/* ---------------------------- العرض ---------------------------- */

function renderDetail() {
  const c = currentClass();
  const box = $('detail');
  box.innerHTML = '';
  if (!c) {
    const card = el('div', 'card pad');
    card.appendChild(el('div', 'empty', 'اختار فصل من القايمة، أو اعمل فصل جديد.'));
    box.appendChild(card);
    return;
  }

  // ----- رأس الفصل -----
  const card = el('div', 'card pad');
  const head = el('div', 'chead');

  const left = el('div');
  left.appendChild(el('h1', null, c.name));
  const met = el('div', 'met', `اتعمل ${fmtDate(c.created_at)} · ${c.students} طالب`);
  left.appendChild(met);
  head.appendChild(left);

  const jc = el('div', 'joincode');
  jc.appendChild(el('div', 'lbl', 'كود الفصل — اكتبه للطلبة'));
  jc.appendChild(el('div', 'big', c.code));
  const row = el('div', 'row');
  const copyCode = el('button', 'btn ghost sm', 'نسخ الكود');
  copyCode.addEventListener('click', () => copyText(c.code, 'الكود اتنسخ'));
  row.appendChild(copyCode);
  if (S.cfg && S.cfg.gameUrl) {
    const link = S.cfg.gameUrl + (S.cfg.gameUrl.includes('?') ? '&' : '?') + 'class=' + c.code;
    const copyLink = el('button', 'btn quiet sm', 'نسخ لينك الدخول');
    copyLink.addEventListener('click', () => copyText(link, 'لينك الدخول اتنسخ'));
    row.appendChild(copyLink);
  }
  const refresh = el('button', 'btn quiet sm', 'تحديث');
  refresh.addEventListener('click', () => { loadReport(); loadQuestions(); loadClasses(); });
  row.appendChild(refresh);
  jc.appendChild(row);
  head.appendChild(jc);
  card.appendChild(head);

  // ----- الأرقام -----
  const stats = el('div', 'stats');
  stats.appendChild(stat('الطلبة', '—', 'stat-total'));
  stats.appendChild(stat('متوسط دقة الإجابات', '—', 'stat-acc'));
  stats.appendChild(stat('دروس متقنة (مختومة)', '—', 'stat-stamped'));
  card.appendChild(stats);

  // ----- التابات -----
  const tabs = el('div', 'tabs');
  [['students', 'الطلبة'], ['questions', 'أضعف الأسئلة']].forEach(([k, label]) => {
    const t = el('button', 'tab' + (S.tab === k ? ' on' : ''), label);
    t.type = 'button';
    t.addEventListener('click', () => { S.tab = k; renderDetail(); });
    tabs.appendChild(t);
  });
  card.appendChild(tabs);

  const tbar = el('div', 'tbar');
  if (S.tab === 'students') {
    tbar.appendChild(el('div', 'note', 'الدقة من كل الإجابات. الإتقان = دروس مختومة ÷ دروس بدأها.'));
    const csv = el('button', 'btn ghost sm', 'تصدير CSV');
    csv.addEventListener('click', exportCsv);
    tbar.appendChild(csv);
  } else {
    tbar.appendChild(el('div', 'note', 'مرتبة بالأكثر غلط. الأسئلة اللي اتحلت مرة واحدة بس مش بتظهر.'));
  }
  card.appendChild(tbar);

  // ----- الجدول -----
  const wrap = el('div', 'tblwrap');
  const table = el('table');
  if (S.tab === 'students') {
    table.innerHTML = `
      <thead><tr>
        <th>الاسم</th><th class="num">آخر ظهور</th><th class="num">محاولات</th>
        <th class="num">دقة</th><th class="num">إتقان</th><th></th>
      </tr></thead>
      <tbody id="students-body"><tr><td colspan="6"><div class="loading"><span class="spin"></span> بنحمّل...</div></td></tr></tbody>`;
  } else {
    table.innerHTML = `
      <thead><tr>
        <th>السؤال</th><th class="num">محاولات</th><th class="num">غلط</th>
        <th class="num">نسبة الغلط</th><th class="num">طلبة غلطوا</th>
      </tr></thead>
      <tbody id="questions-body"><tr><td colspan="5"><div class="loading"><span class="spin"></span> بنحمّل...</div></td></tr></tbody>`;
  }
  wrap.appendChild(table);
  card.appendChild(wrap);
  box.appendChild(card);

  renderStats();
  if (S.tab === 'students') renderStudents(); else renderQuestions();
}

function stat(k, v, id) {
  const d = el('div', 'stat');
  d.appendChild(el('div', 'k', k));
  const val = el('div', 'v', v);
  if (id) val.id = id;
  d.appendChild(val);
  return d;
}

function renderStats() {
  const total = S.students.length;
  const avgAcc = total ? S.students.reduce((a, s) => a + Number(s.accuracy || 0), 0) / total : 0;
  const stamped = S.students.reduce((a, s) => a + Number(s.docs_stamped || 0), 0);
  const set = (id, v) => { const n = $(id); if (n) n.textContent = v; };
  set('stat-total', String(total));
  set('stat-acc', pct(avgAcc) + '٪');
  set('stat-stamped', String(stamped));
}

function renderStudents() {
  const body = $('students-body');
  if (!body) return;
  body.innerHTML = '';
  if (!S.students.length) {
    const tr = el('tr');
    const td = el('td');
    td.colSpan = 6;
    td.appendChild(el('div', 'empty', 'مفيش طلبة في الفصل ده لسه. ابعتلهم كود الفصل.'));
    tr.appendChild(td);
    body.appendChild(tr);
    return;
  }
  S.students.forEach((s) => {
    const tr = el('tr');

    const tdName = el('td', 'namecell', s.display_name || 'طالب');
    tr.appendChild(tdName);

    tr.appendChild(el('td', 'num dim', fmtDate(s.last_seen)));
    tr.appendChild(el('td', 'num', String(s.attempts || 0)));

    const acc = Number(s.accuracy || 0);
    const tdAcc = el('td', 'num');
    tdAcc.appendChild(document.createTextNode(pct(acc) + '٪'));
    const bar = el('span', 'mbar');
    const fill = el('i');
    fill.style.width = Math.max(0, Math.min(100, acc)) + '%';
    bar.appendChild(fill);
    tdAcc.appendChild(bar);
    tr.appendChild(tdAcc);

    const mst = Number(s.mastery_pct || 0);
    const tdM = el('td', 'num');
    tdM.appendChild(document.createTextNode(pct(mst) + '٪'));
    const mbar = el('span', 'mbar');
    const mfill = el('i');
    mfill.style.width = Math.max(0, Math.min(100, mst)) + '%';
    mfill.style.background = '#a97b0a';
    mbar.appendChild(mfill);
    tdM.appendChild(mbar);
    tr.appendChild(tdM);

    const tdA = el('td');
    tdA.style.whiteSpace = 'nowrap';
    const details = el('button', 'btn quiet sm', 'تفاصيل');
    details.addEventListener('click', () => openStudent(s));
    tdA.appendChild(details);
    tdA.appendChild(document.createTextNode(' '));
    const renew = el('button', 'btn quiet sm', 'جدّد كود الاسترجاع');
    renew.addEventListener('click', () => renewRecovery(s, renew));
    tdA.appendChild(renew);
    tr.appendChild(tdA);

    body.appendChild(tr);
  });
}

function renderQuestions() {
  const body = $('questions-body');
  if (!body) return;
  body.innerHTML = '';
  if (!S.questions.length) {
    const tr = el('tr');
    const td = el('td');
    td.colSpan = 5;
    td.appendChild(el('div', 'empty', 'لسه مفيش إجابات كفاية في الفصل ده.'));
    tr.appendChild(td);
    body.appendChild(tr);
    return;
  }
  S.questions.forEach((q) => {
    const tr = el('tr');
    const tdQ = el('td', 'qtext');
    tdQ.appendChild(document.createTextNode(q.q_text || '(نص السؤال مش متسجل)'));
    tdQ.appendChild(el('span', 'qid', `${q.doc_id} · ${q.question_id || '—'}`));
    tr.appendChild(tdQ);
    tr.appendChild(el('td', 'num', String(q.attempts)));
    tr.appendChild(el('td', 'num', String(q.wrong)));
    const wp = Number(q.wrong_pct || 0);
    const tdP = el('td', 'num');
    const pill = el('span', 'pill ' + (wp >= 60 ? 'hot' : wp >= 35 ? 'warm' : 'cool'), pct(wp) + '٪');
    tdP.appendChild(pill);
    tr.appendChild(tdP);
    tr.appendChild(el('td', 'num', String(q.students_wrong || 0)));
    body.appendChild(tr);
  });
}

/* ---------------------------- أفعال ---------------------------- */

function copyText(text, msg) {
  const done = () => toast(msg || 'اتنسخ');
  try {
    if (navigator.clipboard && navigator.clipboard.writeText) {
      navigator.clipboard.writeText(text).then(done, () => fallbackCopy(text, done));
      return;
    }
  } catch (e) {}
  fallbackCopy(text, done);
}

function fallbackCopy(text, done) {
  try {
    const ta = document.createElement('textarea');
    ta.value = text;
    ta.style.position = 'fixed';
    ta.style.opacity = '0';
    document.body.appendChild(ta);
    ta.select();
    document.execCommand('copy');
    document.body.removeChild(ta);
    done();
  } catch (e) {
    toast('مش قادر أنسخ تلقائيًا. حدد الكود بايدك.', true);
  }
}

function closeModal() {
  $('modal-root').innerHTML = '';
}

function showCodeModal({ title, name, code, kind }) {
  const root = $('modal-root');
  root.innerHTML = '';
  const back = el('div', 'modal-back');
  const box = el('div', 'modal');

  const head = el('div', 'mhead');
  const h = el('h3', null, title);
  head.appendChild(h);
  const x = el('button', 'xbtn', '×');
  x.setAttribute('aria-label', 'إغلاق');
  x.addEventListener('click', closeModal);
  head.appendChild(x);
  box.appendChild(head);

  if (name) box.appendChild(el('p', 'sub', name));

  box.appendChild(el('div', 'bigcode', code));

  const copy = el('button', 'btn ghost sm', 'انسخ');
  copy.style.width = '100%';
  copy.addEventListener('click', () => copyText(code, 'اتنسخ'));
  box.appendChild(copy);

  box.appendChild(el('div', 'warnbox',
    kind === 'class'
      ? 'الكود ده بيتكتب للطلبة مرة واحدة. تقدر تشوفه تاني من اللوحة في أي وقت.'
      : 'اقرأ الكود للطالب دلوقتي. مش هيتعرض تاني — لو ضاع، اضغط «جدّد كود الاسترجاع» من تاني.'));

  const actions = el('div', 'actions');
  const ok = el('button', 'btn', 'تمام');
  ok.addEventListener('click', closeModal);
  actions.appendChild(ok);
  box.appendChild(actions);

  back.appendChild(box);
  back.addEventListener('click', (e) => { if (e.target === back) closeModal(); });
  root.appendChild(back);
  try { copy.focus(); } catch (e) {}
}

async function renewRecovery(student, btn) {
  const ok = window.confirm(
    `هيتعمل كود استرجاع جديد لـ«${student.display_name}» والكود القديم يبقى لاغي.\nالطالب الحالي مش هيتطرد من جهازه. تكمل؟`
  );
  if (!ok) return;

  btn.disabled = true;
  const old = btn.textContent;
  btn.textContent = '...';
  try {
    const body = await api('/renew-recovery', {
      method: 'POST',
      body: { student_id: student.student_id }
    });
    showCodeModal({
      title: 'كود استرجاع جديد',
      name: body.display_name || student.display_name,
      code: body.recovery_code,
      kind: 'student'
    });
  } catch (e) {
    toast(errText(e), true);
  } finally {
    btn.disabled = false;
    btn.textContent = old;
  }
}

async function openStudent(s) {
  const root = $('modal-root');
  root.innerHTML = '';
  const back = el('div', 'modal-back');
  const box = el('div', 'modal');

  const head = el('div', 'mhead');
  head.appendChild(el('h3', null, s.display_name || 'طالب'));
  const x = el('button', 'xbtn', '×');
  x.addEventListener('click', closeModal);
  head.appendChild(x);
  box.appendChild(head);
  box.appendChild(el('p', 'sub', `${s.attempts} محاولة · دقة ${pct(s.accuracy)}٪ · ${s.docs_stamped} درس متقن`));

  const wrap = el('div', 'tblwrap');
  wrap.style.boxShadow = 'none';
  const t = el('table');
  t.innerHTML = `<thead><tr><th>الدرس</th><th class="num">محاولات</th><th class="num">صح</th>
    <th class="num">دقة</th><th class="num">متقن</th></tr></thead><tbody>
    <tr><td colspan="5"><div class="loading"><span class="spin"></span> بنحمّل...</div></td></tr></tbody>`;
  wrap.appendChild(t);
  box.appendChild(wrap);

  const actions = el('div', 'actions');
  const close = el('button', 'btn', 'إغلاق');
  close.addEventListener('click', closeModal);
  actions.appendChild(close);
  box.appendChild(actions);

  back.appendChild(box);
  back.addEventListener('click', (e) => { if (e.target === back) closeModal(); });
  root.appendChild(back);

  try {
    const body = await api('/student?student_id=' + encodeURIComponent(s.student_id));
    const rows = (body && body.rows) || [];
    const tb = t.querySelector('tbody');
    tb.innerHTML = '';
    if (!rows.length) {
      const tr = el('tr');
      const td = el('td');
      td.colSpan = 5;
      td.appendChild(el('div', 'empty', 'مفيش دروس مسجّلة لسه.'));
      tr.appendChild(td);
      tb.appendChild(tr);
      return;
    }
    rows.forEach((r) => {
      const tr = el('tr');
      tr.appendChild(el('td', 'namecell', r.doc_id));
      tr.appendChild(el('td', 'num', String(r.attempts)));
      tr.appendChild(el('td', 'num', String(r.correct)));
      tr.appendChild(el('td', 'num', pct(r.accuracy) + '٪'));
      tr.appendChild(el('td', 'num', r.stamped ? '✓' : '—'));
      tb.appendChild(tr);
    });
  } catch (e) {
    t.querySelector('tbody').innerHTML = `<tr><td colspan="5"><div class="err">${errText(e)}</div></td></tr>`;
  }
}

/* ---------------------------- CSV ---------------------------- */

function csvCell(v) {
  const s = String(v == null ? '' : v);
  return /[",\n\r]/.test(s) ? '"' + s.replace(/"/g, '""') + '"' : s;
}

function buildCsv() {
  const c = currentClass();
  const head = ['الاسم', 'تاريخ الانضمام', 'آخر ظهور', 'محاولات', 'إجابات صح', 'دقة %', 'دروس بدأها', 'دروس متقنة', 'إتقان %'];
  const lines = [head.map(csvCell).join(',')];
  S.students.forEach((s) => {
    lines.push([
      s.display_name || '',
      s.joined_at ? new Date(s.joined_at).toISOString().slice(0, 16).replace('T', ' ') : '',
      s.last_seen ? new Date(s.last_seen).toISOString().slice(0, 16).replace('T', ' ') : '',
      s.attempts || 0, s.correct || 0, pct(s.accuracy),
      s.docs_started || 0, s.docs_stamped || 0, pct(s.mastery_pct)
    ].map(csvCell).join(','));
  });
  return { csv: lines.join('\r\n'), name: c ? c.name : 'class' };
}

function exportCsv() {
  if (!S.students.length) { toast('مفيش بيانات تتصدّر لسه', true); return; }
  const { csv, name } = buildCsv();
  const blob = new Blob(['\ufeff' + csv], { type: 'text/csv;charset=utf-8;' });
  const url = URL.createObjectURL(blob);
  const a = document.createElement('a');
  const safe = String(name).replace(/[\\/:*?"<>|]/g, '-').replace(/\s+/g, '-');
  a.href = url;
  a.download = `madina-${safe}-${new Date().toISOString().slice(0, 10)}.csv`;
  document.body.appendChild(a);
  a.click();
  document.body.removeChild(a);
  setTimeout(() => URL.revokeObjectURL(url), 1500);
  toast('الملف اتنزّل');
}

/* =====================================================================
   وضع تجريبي — بيانات وهمية بالكامل، عشان الصفحة تتشاف من غير مشروع.
   ===================================================================== */

const MOCK = (() => {
  const cls = [
    { class_id: 'c-1', code: 'AB12CD', name: '٢/٣ علوم', created_at: '2026-11-02T09:00:00Z', archived: false, students: 6, last_seen: '2026-12-22T10:00:00Z' },
    { class_id: 'c-2', code: 'QX77RT', name: '٣/١ أحياء', created_at: '2026-12-01T09:00:00Z', archived: false, students: 4, last_seen: '2026-12-21T10:00:00Z' }
  ];
  const students = {};
  const questions = {};
  const names = ['طالب ١', 'طالب ٢', 'طالب ٣', 'طالب ٤', 'طالب ٥', 'طالب ٦', 'طالب ٧', 'طالب ٨', 'طالب ٩', 'طالب ١٠'];

  cls.forEach((c, ci) => {
    students[c.class_id] = names.slice(ci * 2, ci * 2 + c.students).map((nm, i) => {
      const att = 40 + i * 13 + ci * 7;
      const corr = Math.round(att * (0.45 + ((i * 7) % 40) / 100));
      const started = 3 + (i % 4);
      const stamped = Math.max(0, started - (i % 3));
      return {
        student_id: `s-${ci}-${i}`,
        display_name: nm,
        joined_at: `2026-11-${String(3 + i).padStart(2, '0')}T09:00:00Z`,
        last_seen: `2026-12-${String(20 + (i % 3)).padStart(2, '0')}T14:0${i}:00Z`,
        attempts: att, correct: corr,
        accuracy: Math.round((corr * 1000) / att) / 10,
        docs_started: started, docs_stamped: stamped,
        mastery_pct: Math.round((stamped * 1000) / started) / 10
      };
    });
    questions[c.class_id] = [
      { doc_id: 'd1', question_id: 'q3', q_text: 'إيه الفرق بين التبخر والتكاثف؟', attempts: 22, wrong: 17, wrong_pct: 77.3, students_attempted: 9, students_wrong: 8 },
      { doc_id: 'd2', question_id: 'q1', q_text: 'أي الأعضاء دي مسؤول عن امتصاص الماء؟', attempts: 18, wrong: 11, wrong_pct: 61.1, students_attempted: 8, students_wrong: 7 },
      { doc_id: 'd1', question_id: 'q7', q_text: 'وحدة قياس الكتلة في النظام الدولي', attempts: 20, wrong: 8, wrong_pct: 40.0, students_attempted: 10, students_wrong: 6 },
      { doc_id: 'd3', question_id: 'q2', q_text: 'دورة الماء بتبدأ من فين؟', attempts: 16, wrong: 4, wrong_pct: 25.0, students_attempted: 9, students_wrong: 3 }
    ];
  });

  return { cls, students, questions };
})();

async function mockApi(path, opts) {
  await new Promise((r) => setTimeout(r, 220));
  const url = path.split('?')[0];
  if (url === '/classes') return { ok: true, classes: MOCK.cls };
  if (url === '/report') {
    const id = new URLSearchParams(path.split('?')[1] || '').get('class_id');
    return { ok: true, rows: MOCK.students[id] || [] };
  }
  if (url === '/questions') {
    const id = new URLSearchParams(path.split('?')[1] || '').get('class_id');
    return { ok: true, rows: MOCK.questions[id] || [] };
  }
  if (url === '/student') return { ok: true, rows: [] };
  if (url === '/create-class') {
    const c = {
      class_id: 'c-' + Date.now(), code: 'NEW' + String(Math.floor(Math.random() * 900) + 100),
      name: (opts.body && opts.body.name) || 'فصل جديد', created_at: new Date().toISOString(),
      archived: false, students: 0, last_seen: null
    };
    MOCK.cls.push(c);
    MOCK.students[c.class_id] = [];
    MOCK.questions[c.class_id] = [];
    return { ok: true, class: c };
  }
  if (url === '/renew-recovery') {
    const code = Array.from({ length: 6 }, () => '0123456789ABCDEFGHJKMNPQRSTVWXYZ'[Math.floor(Math.random() * 32)]).join('');
    return { ok: true, student_id: opts.body.student_id, recovery_code: code };
  }
  throw new Error('mock_unknown_route');
}

/* ---------------------------- الباقة ---------------------------- */
function planLimit(p) {
  if (!p || p.max_students == null) return 'من غير حد';
  return 'لحد ' + p.max_students + ' طالب';
}

function planPrice(p) {
  if (!p || p.price_egp == null) return '—';
  return p.price_egp === 0 ? 'مجانًا' : p.price_egp + ' ج في الشهر';
}

async function loadPlan() {
  const box = $('plan-box');
  if (!box) return;
  if (S.mock) { box.textContent = 'الباقة المجانية · لحد ١٠ طلبة'; return; }
  try {
    const my = await rpcCall('teacher_my_plan');
    box.innerHTML = '';
    if (my && my.status === 'active' && my.plan) {
      box.appendChild(el('div', 'planname', my.plan.name));
      box.appendChild(el('div', 'plansub', planLimit(my.plan) + ' · باقي ' + (my.days_left || 0) + ' يوم'));
    } else {
      box.appendChild(el('div', 'planname', 'مفيش باقة مفعّلة'));
    }
    box.appendChild(el('div', 'plansub', 'عندك ' + ((my && my.students) || 0) + ' طالب'));
    if (my && my.over_limit) {
      box.appendChild(el('div', 'warnbox', 'عدد الطلبة عدّى حد الباقة. اطلب ترقية عشان تسجّل طلبة جداد.'));
    }
    if (my && my.pending) box.appendChild(el('div', 'plansub', 'فيه طلب مستني موافقة الإدارة.'));
  } catch (e) {
    box.textContent = 'مش قادر أجيب الباقة دلوقتي.';
  }
}

async function openPlans() {
  const root = $('modal-root');
  root.innerHTML = '';
  const back = el('div', 'modal-back');
  const box = el('div', 'modal');
  const head = el('div', 'mhead');
  head.appendChild(el('h3', null, 'الباقات'));
  const x = el('button', 'xbtn', '×');
  x.setAttribute('aria-label', 'إغلاق');
  x.addEventListener('click', closeModal);
  head.appendChild(x);
  box.appendChild(head);
  const listBox = el('div', 'planlist');
  listBox.appendChild(el('div', 'sub', 'بنحمّل...'));
  box.appendChild(listBox);
  back.appendChild(box);
  back.addEventListener('click', (e) => { if (e.target === back) closeModal(); });
  root.appendChild(back);
  if (S.mock) { listBox.textContent = 'الباقات مش متاحة في الوضع التجريبي.'; return; }
  try {
    const plans = await rpcCall('plans_list');
    const my = await rpcCall('teacher_my_plan');
    const currentId = (my && my.plan && my.plan.id) || null;
    listBox.innerHTML = '';
    if (!plans || !plans.length) {
      listBox.appendChild(el('div', 'sub', 'مفيش باقات متاحة دلوقتي.'));
      return;
    }
    plans.forEach((p) => {
      const row = el('div', 'planrow');
      row.appendChild(el('div', 'planname', p.name));
      row.appendChild(el('div', 'plansub', planLimit(p) + ' · ' + planPrice(p)));
      const b = el('button', 'btn sm', currentId === p.id ? 'باقتك الحالية' : 'اطلب الباقة');
      b.disabled = currentId === p.id;
      b.addEventListener('click', async () => {
        b.disabled = true;
        const old = b.textContent;
        b.textContent = 'بنبعت...';
        try {
          await rpcCall('teacher_request_plan', { p_plan_id: p.id });
          toast('وصل طلبك للإدارة');
          closeModal();
          loadPlan();
        } catch (e) {
          toast('مش قادر أبعت الطلب', true);
          b.disabled = false;
          b.textContent = old;
        }
      });
      row.appendChild(b);
      listBox.appendChild(row);
    });
  } catch (e) {
    listBox.innerHTML = '';
    listBox.appendChild(el('div', 'sub', 'مش قادر أجيب الباقات دلوقتي.'));
  }
}

$('btn-plans').addEventListener('click', openPlans);

/* ---------------------------- انطلاق ---------------------------- */
init();
