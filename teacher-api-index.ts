// =====================================================================
// مدينة العلم — واجهة الـAPI (Supabase Edge Function)
//
// نشر:  supabase functions deploy teacher-api --no-verify-jwt
// محتاجة SUPABASE_URL وSUPABASE_ANON_KEY (موجودين تلقائيًا في Supabase).
// اختياري: ALLOWED_ORIGINS = "https://site1,https://site2" لتقييد الـCORS.
//
// كل المسارات بتحوّل لـRPC في Postgres؛ المنطق والصلاحيات كلها في schema.sql.
// الواجهة دي مش بتتحقق من الصلاحيات بنفسها — بتتحقق بس من شكل الطلب،
// واللي بيقرر هو auth.uid() والتوكن جوه الدوال.
// =====================================================================

declare const Deno: {
  env: { get(key: string): string | undefined };
  serve(handler: (req: Request) => Promise<Response> | Response): void;
};

const SUPABASE_URL = (Deno.env.get("SUPABASE_URL") ?? "").replace(/\/+$/, "");
const ANON_KEY = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
const SERVICE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
const ALLOWED = (Deno.env.get("ALLOWED_ORIGINS") ?? "")
  .split(",")
  .map((s) => s.trim())
  .filter(Boolean);

type Json = Record<string, unknown>;

function corsFor(req: Request): Record<string, string> {
  const origin = req.headers.get("origin") ?? "";
  const allow = ALLOWED.length === 0 ? "*" : (ALLOWED.includes(origin) ? origin : ALLOWED[0]);
  return {
    "Access-Control-Allow-Origin": allow,
    "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
    "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
    "Access-Control-Max-Age": "86400",
    Vary: "Origin",
  };
}

function json(req: Request, body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsFor(req), "content-type": "application/json; charset=utf-8" },
  });
}

function fail(req: Request, code: string, status = 400, detail?: unknown): Response {
  return json(req, { ok: false, error: code, detail: detail ?? null }, status);
}

// ---------------------------------------------------------------------
// أدوات
// ---------------------------------------------------------------------

async function rpc(
  name: string,
  args: Json,
  auth: string,
): Promise<{ ok: boolean; status: number; data: unknown }> {
  const res = await fetch(`${SUPABASE_URL}/rest/v1/rpc/${name}`, {
    method: "POST",
    headers: {
      apikey: ANON_KEY,
      ...(auth ? { Authorization: auth } : {}),
      "content-type": "application/json",
      Prefer: "return=representation",
    },
    body: JSON.stringify(args),
  });
  const text = await res.text();
  let data: unknown = null;
  try {
    data = text ? JSON.parse(text) : null;
  } catch {
    data = text;
  }
  return { ok: res.ok, status: res.status, data };
}

/** أول اسم خطأ طالع من Postgres (الدوال بترفع رموز زي bad_token). */
function pgCode(data: unknown): string {
  const raw = typeof data === "string" ? data : JSON.stringify(data ?? "");
  const known = [
    "bad_token", "bad_device", "bad_recovery", "bad_rows", "bad_state",
    "state_too_big", "class_not_found", "not_signed_in", "not_your_class",
    "not_your_student", "too_many_attempts", "recovery_code_exhausted",
  ];
  for (const code of known) {
    if (raw.includes(code)) return code;
  }
  return "db_error";
}

const STATUS: Record<string, number> = {
  bad_token: 401,
  not_signed_in: 401,
  bad_recovery: 401,
  bad_device: 400,
  bad_rows: 400,
  bad_state: 400,
  state_too_big: 413,
  class_not_found: 404,
  not_your_class: 403,
  not_your_student: 403,
  too_many_attempts: 429,
};

// ---------------------------------------------------------------------
// كود المعلم: توليد + حساب Auth داخلي
// ---------------------------------------------------------------------

const UID_ALPHABET = "23456789ABCDEFGHJKMNPQRSTUVWXYZ"; // بدون 0/O/1/I/L

function randChars(n: number): string {
  const buf = new Uint8Array(n * 2);
  crypto.getRandomValues(buf);
  let out = "";
  for (let i = 0; i < n; i++) out += UID_ALPHABET[buf[i] % UID_ALPHABET.length];
  return out;
}

function newUid(): string {
  return "TCH-" + randChars(5);
}

function newPassword(): string {
  return randChars(8);
}

/** إيميل داخلي للحساب — مش بيتعرض للمعلم ومش بيتبعت عليه بريد. */
function teacherEmail(uid: string): string {
  return uid.toLowerCase() + "@teachers.madina-ilm.app";
}

function svcHeaders(): Record<string, string> {
  return {
    apikey: SERVICE_KEY,
    Authorization: `Bearer ${SERVICE_KEY}`,
    "content-type": "application/json",
  };
}

async function svcRpc(
  name: string,
  args: Json,
): Promise<{ ok: boolean; status: number; data: unknown }> {
  const res = await fetch(`${SUPABASE_URL}/rest/v1/rpc/${name}`, {
    method: "POST",
    headers: svcHeaders(),
    body: JSON.stringify(args),
  });
  const text = await res.text();
  let data: unknown = null;
  try {
    data = text ? JSON.parse(text) : null;
  } catch {
    data = text;
  }
  return { ok: res.ok, status: res.status, data };
}

/** نداء Auth Admin API (إنشاء/تعديل/حذف مستخدم). */
async function svcAuth(
  path: string,
  method: string,
  body?: unknown,
): Promise<{ ok: boolean; status: number; data: Json }> {
  const res = await fetch(`${SUPABASE_URL}/auth/v1/admin/${path}`, {
    method,
    headers: svcHeaders(),
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  const text = await res.text();
  let data: Json = {};
  try {
    data = text ? JSON.parse(text) as Json : {};
  } catch {
    data = { raw: text };
  }
  return { ok: res.ok, status: res.status, data };
}

/** دخول بإيميل وباسورد عبر Auth، بيرجّع التوكنز. */
async function signIn(
  email: string,
  password: string,
): Promise<{ ok: boolean; status: number; data: Json }> {
  const res = await fetch(`${SUPABASE_URL}/auth/v1/token?grant_type=password`, {
    method: "POST",
    headers: { apikey: ANON_KEY, "content-type": "application/json" },
    body: JSON.stringify({ email, password }),
  });
  const text = await res.text();
  let data: Json = {};
  try {
    data = text ? JSON.parse(text) as Json : {};
  } catch {
    data = { raw: text };
  }
  return { ok: res.ok, status: res.status, data };
}

const UID_RE = /^TCH-[2-9A-HJ-NP-Z]{5}$/;

function bearer(req: Request): string {
  const h = req.headers.get("authorization") ?? "";
  return h.toLowerCase().startsWith("bearer ") ? h : "";
}

/** توكن معلم حقيقي، مش الـanon key. */
function teacherToken(req: Request): string {
  const h = bearer(req);
  if (!h) return "";
  if (h.slice(7).trim() === ANON_KEY) return "";
  return h;
}

function str(v: unknown, max = 200): string {
  return typeof v === "string" ? v.slice(0, max) : "";
}

function num(v: unknown): number | null {
  return typeof v === "number" && Number.isFinite(v) ? Math.round(v) : null;
}

function uuidish(v: unknown): string {
  const s = str(v, 40).trim();
  return /^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$/.test(s)
    ? s
    : "";
}

function cleanAttempts(input: unknown): Json[] {
  if (!Array.isArray(input)) return [];
  return input.slice(0, 500).flatMap((raw) => {
    const r = raw as Json;
    const docId = str(r?.doc_id, 64);
    if (!docId) return [];
    return [{
      doc_id: docId,
      question_id: str(r?.question_id, 64) || null,
      q_text: str(r?.q_text, 200) || null,
      ok: r?.ok === true,
      ms: num(r?.ms),
      client_id: str(r?.client_id, 80) || null,
      at: str(r?.at, 40) || null,
      stamped: r?.stamped === true,
    }];
  });
}

// ---------------------------------------------------------------------
Deno.serve(async (req: Request): Promise<Response> => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsFor(req) });

  if (!SUPABASE_URL || !ANON_KEY) {
    return fail(req, "server_not_configured", 500);
  }

  const url = new URL(req.url);
  // Supabase بيسلّم المسار كامل: /functions/v1/teacher-api/xxx
  let path = url.pathname;
  const at = path.indexOf("/teacher-api");
  if (at >= 0) path = path.slice(at + "/teacher-api".length);
  path = path.replace(/\/+$/, "") || "/";

  const anonAuth = "";
  const teacher = teacherToken(req);

  try {
    // ---------------- عام ----------------
    if (req.method === "GET" && path === "/health") {
      const r = await rpc("health", {}, anonAuth);
      if (!r.ok) return fail(req, "schema_missing", 500, r.data);
      return json(req, { ok: true, ...(r.data as Json) });
    }

    // ---------------- الطالب ----------------
    if (req.method === "POST" && path === "/join") {
      const body = (await req.json().catch(() => ({}))) as Json;
      const code = str(body.code, 12).trim().toUpperCase();
      const deviceKey = str(body.device_key, 128);
      const name = str(body.name, 40);
      if (!code || !deviceKey) return fail(req, "missing_fields", 400);
      const r = await rpc("join_class", { p_code: code, p_device_key: deviceKey, p_name: name }, anonAuth);
      if (!r.ok) {
        const code_ = pgCode(r.data);
        return fail(req, code_, STATUS[code_] ?? 400, r.data);
      }
      return json(req, { ok: true, session: r.data });
    }

    if (req.method === "POST" && path === "/recover") {
      const body = (await req.json().catch(() => ({}))) as Json;
      const code = str(body.code, 12).trim().toUpperCase();
      const recovery = str(body.recovery, 12).trim().toUpperCase();
      const deviceKey = str(body.device_key, 128);
      const name = str(body.name, 40);
      if (!code || !recovery || !deviceKey) return fail(req, "missing_fields", 400);
      const r = await rpc("recover_student", {
        p_code: code,
        p_recovery: recovery,
        p_device_key: deviceKey,
        p_name: name,
      }, anonAuth);
      if (!r.ok) {
        const c = pgCode(r.data);
        return fail(req, c, STATUS[c] ?? 400, r.data);
      }
      const data = r.data as Json;
      if (data && data.ok === false) {
        const c = String(data.error ?? "bad_recovery");
        return fail(req, c, STATUS[c] ?? 401);
      }
      return json(req, { ok: true, session: data });
    }

    if (req.method === "POST" && path === "/result") {
      const body = (await req.json().catch(() => ({}))) as Json;
      const token = str(body.token, 128);
      if (!token) return fail(req, "missing_token", 401);

      const rows = cleanAttempts(body.attempts);
      let inserted = 0;
      if (rows.length) {
        const r = await rpc("push_attempts", { p_token: token, p_rows: rows }, anonAuth);
        if (!r.ok) {
          const c = pgCode(r.data);
          return fail(req, c, STATUS[c] ?? 400, r.data);
        }
        inserted = typeof r.data === "number" ? r.data : rows.length;
      }

      let rev: number | null = null;
      if (body.state && typeof body.state === "object") {
        const s = await rpc("put_state", {
          p_token: token,
          p_state: body.state,
          p_rev: num(body.rev),
        }, anonAuth);
        if (!s.ok) {
          const c = pgCode(s.data);
          // الحفظ فشل بس المحاولات اترفعت — بنقول للعميل يخلي الحالة عنده.
          return json(req, { ok: true, inserted, rev: null, state_error: c });
        }
        if (typeof s.data === "number") rev = s.data;
      }
      return json(req, { ok: true, inserted, rev });
    }

    if (req.method === "GET" && path === "/state") {
      const token = str(url.searchParams.get("token"), 128);
      if (!token) return fail(req, "missing_token", 401);
      const r = await rpc("get_state", { p_token: token }, anonAuth);
      if (!r.ok) {
        const c = pgCode(r.data);
        return fail(req, c, STATUS[c] ?? 400, r.data);
      }
      return json(req, { ok: true, ...(r.data as Json) });
    }

    if (req.method === "POST" && path === "/state") {
      const body = (await req.json().catch(() => ({}))) as Json;
      const token = str(body.token, 128);
      if (!token) return fail(req, "missing_token", 401);
      if (!body.state || typeof body.state !== "object") return fail(req, "missing_state", 400);
      const r = await rpc("put_state", {
        p_token: token,
        p_state: body.state,
        p_rev: num(body.rev),
      }, anonAuth);
      if (!r.ok) {
        const c = pgCode(r.data);
        return fail(req, c, STATUS[c] ?? 400, r.data);
      }
      return json(req, { ok: true, rev: typeof r.data === "number" ? r.data : null });
    }

    // ---------------- المعلم ----------------
    if (path === "/create-class" && req.method === "POST") {
      if (!teacher) return fail(req, "not_signed_in", 401);
      const body = (await req.json().catch(() => ({}))) as Json;
      const r = await rpc("create_class", { p_name: str(body.name, 80) || "فصل جديد" }, teacher);
      if (!r.ok) {
        const c = pgCode(r.data);
        return fail(req, c, STATUS[c] ?? 400, r.data);
      }
      return json(req, { ok: true, class: r.data });
    }

    if (path === "/classes" && req.method === "GET") {
      if (!teacher) return fail(req, "not_signed_in", 401);
      const r = await rpc("list_classes", {}, teacher);
      if (!r.ok) {
        const c = pgCode(r.data);
        return fail(req, c, STATUS[c] ?? 400, r.data);
      }
      return json(req, { ok: true, classes: r.data });
    }

    if (path === "/report" && req.method === "GET") {
      if (!teacher) return fail(req, "not_signed_in", 401);
      const classId = uuidish(url.searchParams.get("class_id"));
      if (!classId) return fail(req, "missing_class", 400);
      const r = await rpc("class_report", { p_class_id: classId }, teacher);
      if (!r.ok) {
        const c = pgCode(r.data);
        return fail(req, c, STATUS[c] ?? 400, r.data);
      }
      return json(req, { ok: true, rows: r.data });
    }

    if (path === "/questions" && req.method === "GET") {
      if (!teacher) return fail(req, "not_signed_in", 401);
      const classId = uuidish(url.searchParams.get("class_id"));
      if (!classId) return fail(req, "missing_class", 400);
      const limit = num(Number(url.searchParams.get("limit"))) ?? 40;
      const r = await rpc("class_questions", { p_class_id: classId, p_limit: limit }, teacher);
      if (!r.ok) {
        const c = pgCode(r.data);
        return fail(req, c, STATUS[c] ?? 400, r.data);
      }
      return json(req, { ok: true, rows: r.data });
    }

    if (path === "/student" && req.method === "GET") {
      if (!teacher) return fail(req, "not_signed_in", 401);
      const studentId = uuidish(url.searchParams.get("student_id"));
      if (!studentId) return fail(req, "missing_student", 400);
      const r = await rpc("student_detail", { p_student_id: studentId }, teacher);
      if (!r.ok) {
        const c = pgCode(r.data);
        return fail(req, c, STATUS[c] ?? 400, r.data);
      }
      return json(req, { ok: true, rows: r.data });
    }

    if (path === "/renew-recovery" && req.method === "POST") {
      if (!teacher) return fail(req, "not_signed_in", 401);
      const body = (await req.json().catch(() => ({}))) as Json;
      const studentId = uuidish(body.student_id);
      if (!studentId) return fail(req, "missing_student", 400);
      const r = await rpc("renew_recovery", { p_student_id: studentId }, teacher);
      if (!r.ok) {
        const c = pgCode(r.data);
        return fail(req, c, STATUS[c] ?? 400, r.data);
      }
      return json(req, { ok: true, ...(r.data as Json) });
    }

    // ---------------- دخول المعلم بالكود ----------------
    if (req.method === "POST" && path === "/login") {
      const body = (await req.json().catch(() => ({}))) as Json;
      const raw = str(body.id, 80).trim().toUpperCase();
      const password = str(body.password, 200);
      if (!raw || !password) return fail(req, "missing_fields", 400);
      if (!UID_RE.test(raw)) return fail(req, "bad_uid", 400);
      if (!SERVICE_KEY) return fail(req, "server_not_configured", 500);
      const look = await svcRpc("teacher_login_lookup", { p_uid: raw });
      if (!look.ok) return fail(req, "db_error", 500, look.data);
      const row = look.data as Json | null;
      if (!row || !row.email) return fail(req, "bad_uid", 401);
      if (row.disabled === true) return fail(req, "teacher_disabled", 403);
      const tok = await signIn(String(row.email), password);
      if (!tok.ok) return fail(req, "bad_password", 401);
      return json(req, { ok: true, uid: raw, full_name: row.full_name ?? null, session: tok.data });
    }

    // ---------------- إدارة المعلمين (أدمن بس) ----------------
    if (req.method === "POST" && path.startsWith("/admin/")) {
      if (!teacher) return fail(req, "not_signed_in", 401);
      if (!SERVICE_KEY) return fail(req, "server_not_configured", 500);
      const guard = await rpc("is_admin", {}, teacher);
      if (!guard.ok || guard.data !== true) return fail(req, "not_admin", 403);

      const body = (await req.json().catch(() => ({}))) as Json;
      const action = path.slice("/admin/".length);

      if (action === "teacher-create") {
        const fullName = str(body.full_name, 80).trim();
        const schoolId = uuidish(body.school_id);
        let password = str(body.password, 72);
        if (!fullName) return fail(req, "missing_fields", 400);
        if (!password) password = newPassword();

        for (let attempt = 0; attempt < 6; attempt++) {
          const uid = newUid();
          const created = await svcAuth("users", "POST", {
            email: teacherEmail(uid),
            password,
            email_confirm: true,
            user_metadata: { full_name: fullName, role: "teacher" },
          });
          if (!created.ok) {
            const msg = JSON.stringify(created.data ?? "");
            // الإيميل الداخلي موجود بالفعل (تصادم كود) — جرّب كود تاني
            if (created.status === 422 || /already|exists|registered/i.test(msg)) continue;
            return fail(req, "auth_error", 400, created.data);
          }
          const userId = String(created.data.id ?? "");
          if (!userId) return fail(req, "auth_error", 400, created.data);

          const saved = await rpc("admin_teacher_save", {
            p_user_id: userId,
            p_school_id: schoolId || null,
            p_full_name: fullName,
            p_disabled: false,
          }, teacher);
          if (!saved.ok) {
            await svcAuth(`users/${userId}`, "DELETE");
            const c = pgCode(saved.data);
            return fail(req, c, STATUS[c] ?? 400, saved.data);
          }

          const reserved = await rpc("admin_teacher_reserve_uid", { p_user_id: userId }, teacher);
          if (!reserved.ok) {
            await svcAuth(`users/${userId}`, "DELETE");
            const c = pgCode(reserved.data);
            return fail(req, c, STATUS[c] ?? 400, reserved.data);
          }
          const finalUid = String(reserved.data ?? uid).toUpperCase();
          if (finalUid !== uid) {
            await svcAuth(`users/${userId}`, "PUT", { email: teacherEmail(finalUid), email_confirm: true });
          }
          return json(req, { ok: true, user_id: userId, uid: finalUid, password });
        }
        return fail(req, "uid_exhausted", 500);
      }

      if (action === "teacher-rotate") {
        const userId = uuidish(body.user_id);
        if (!userId) return fail(req, "missing_user", 400);
        const reserved = await rpc("admin_teacher_reserve_uid", { p_user_id: userId }, teacher);
        if (!reserved.ok) {
          const c = pgCode(reserved.data);
          return fail(req, c, STATUS[c] ?? 400, reserved.data);
        }
        const uid = String(reserved.data ?? "").toUpperCase();
        // مزامنة الإيميل الداخلي (مش شرط للدخول، بس بيسهّل التتبّع)
        await svcAuth(`users/${userId}`, "PUT", { email: teacherEmail(uid), email_confirm: true });
        return json(req, { ok: true, uid });
      }

      if (action === "teacher-password") {
        const userId = uuidish(body.user_id);
        if (!userId) return fail(req, "missing_user", 400);
        let password = str(body.password, 72);
        if (!password) password = newPassword();
        const upd = await svcAuth(`users/${userId}`, "PUT", { password });
        if (!upd.ok) return fail(req, "auth_error", 400, upd.data);
        return json(req, { ok: true, password });
      }

      if (action === "teacher-delete") {
        const userId = uuidish(body.user_id);
        if (!userId) return fail(req, "missing_user", 400);
        const del = await svcAuth(`users/${userId}`, "DELETE");
        if (!del.ok && del.status !== 404) return fail(req, "auth_error", 400, del.data);
        return json(req, { ok: true });
      }

      return fail(req, "not_found", 404);
    }

    return fail(req, "not_found", 404);
  } catch (err) {
    return fail(req, "unexpected", 500, String(err));
  }
});
