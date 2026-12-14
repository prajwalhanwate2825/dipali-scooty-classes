import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);

  try {
    const url = Deno.env.get("SUPABASE_URL")!;
    const anonKey = Deno.env.get("SUPABASE_ANON_KEY")!;
    const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
    const body = await req.json();
    const action = body?.action;
    const admin = createClient(url, serviceKey);
    if (action === "register") {
      const code = String(body?.student_code || "").trim().toUpperCase();
      const password = String(body?.password || "");
      if (!/^DSC[0-9]{3,}$/.test(code)) return json({ error: "योग्य Student ID टाका." }, 400);
      if (password.length < 8) return json({ error: "Password किमान 8 अक्षरांचा असावा." }, 400);
      const { data: student, error: studentError } = await admin.from("students")
        .select("id,student_code,full_name").eq("student_code", code).maybeSingle();
      if (studentError) return json({ error: "Student Database तपासताना अडचण: " + studentError.message }, 500);
      if (!student) return json({ error: "हा Student ID Admission मध्ये सापडला नाही. तपासलेला ID: " + code }, 404);
      const { data: existing } = await admin.from("profiles").select("user_id")
        .eq("student_id", student.id).maybeSingle();
      if (existing?.user_id) return json({ error: "या Student ID चे Account आधीच तयार आहे. Login करा." }, 409);
      const email = code.toLowerCase() + "@login.dipali-scooty.invalid";
      const { data: created, error: createError } = await admin.auth.admin.createUser({
        email, password, email_confirm: true,
        user_metadata: { full_name: student.full_name, student_code: code },
      });
      if (createError) return json({ error: "Account तयार करता आला नाही: " + createError.message }, 400);
      const { error: linkError } = await admin.from("profiles").upsert({
        user_id: created.user.id, full_name: student.full_name, role: "student", student_id: student.id,
      }, { onConflict: "user_id" });
      if (linkError) {
        await admin.auth.admin.deleteUser(created.user.id);
        return json({ error: "Student Profile जोडता आले नाही: " + linkError.message }, 500);
      }
      return json({ student_id: code, created: true });
    }
    const authHeader = req.headers.get("Authorization");
    if (!authHeader) return json({ error: "Login आवश्यक आहे." }, 401);
    const caller = createClient(url, anonKey, { global: { headers: { Authorization: authHeader } } });
    const { data: userData, error: userError } = await caller.auth.getUser();
    if (userError || !userData.user) return json({ error: "Login session वैध नाही." }, 401);
    const { data: profile, error: profileError } = await admin
      .from("profiles").select("role").eq("user_id", userData.user.id).maybeSingle();
    if (profileError || profile?.role !== "owner") return json({ error: "फक्त Owner हा Student Login Account तयार किंवा Reset करू शकतो." }, 403);

    const studentId = String(body?.student_id || "");
    if (!studentId) return json({ error: "Student record निवडलेला नाही." }, 400);

    const { data: student, error: studentError } = await admin
      .from("students").select("id,student_code,full_name").eq("id", studentId).maybeSingle();
    if (studentError || !student?.student_code) return json({ error: "Student ID सापडला नाही. आधी Automatic Student ID SQL चालवा." }, 404);

    const email = student.student_code.toLowerCase() + "@login.dipali-scooty.invalid";
    const randomBytes = new Uint8Array(12);
    crypto.getRandomValues(randomBytes);
    const temporaryPassword = Array.from(randomBytes, b => b.toString(16).padStart(2, "0")).join("") + "aA!";
    let authUserId: string | null = null;

    if (action === "create") {
      const { data: created, error: createError } = await admin.auth.admin.createUser({
        email,
        password: temporaryPassword,
        email_confirm: true,
        user_metadata: { full_name: student.full_name, student_code: student.student_code },
      });
      if (createError) return json({ error: "Login Account तयार करता आला नाही: " + createError.message }, 400);
      authUserId = created.user.id;
    } else if (action === "reset") {
      const { data: linked, error: linkedError } = await admin
        .from("profiles").select("user_id").eq("student_id", student.id).maybeSingle();
      if (linkedError || !linked?.user_id) return json({ error: "या विद्यार्थ्याचा Login Account अजून तयार नाही." }, 404);
      authUserId = linked.user_id;
      const { error: updateError } = await admin.auth.admin.updateUserById(authUserId, { password: temporaryPassword });
      if (updateError) return json({ error: "Password Reset करता आला नाही: " + updateError.message }, 400);
    } else {
      return json({ error: "Invalid action." }, 400);
    }

    const { error: profileUpsertError } = await admin.from("profiles").upsert({
      user_id: authUserId,
      full_name: student.full_name,
      role: "student",
      student_id: student.id,
    }, { onConflict: "user_id" });
    if (profileUpsertError) return json({ error: "Account तयार झाले, पण Student profile link करता आला नाही: " + profileUpsertError.message }, 500);

    return json({ student_id: student.student_code, temporary_password: temporaryPassword });
  } catch (error) {
    return json({ error: error instanceof Error ? error.message : "Server error" }, 500);
  }
});