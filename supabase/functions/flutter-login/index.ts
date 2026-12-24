// Username/password login for the ShRiAh Flutter app.
// Same rules as the web app's erpPasswordLogin (src/lib/login.functions.ts on cloudflare-migration).
import { createClient } from "npm:@supabase/supabase-js@2";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ ok: false, reason: "method" }, 405);

  let identifier = "";
  let password = "";
  try {
    const body = await req.json();
    identifier = String(body?.identifier ?? "").trim();
    password = String(body?.password ?? "");
  } catch {
    return json({ ok: false, reason: "bad_request" }, 400);
  }
  if (!identifier || identifier.length > 255 || !password || password.length > 128) {
    return json({ ok: false, reason: "bad_request" }, 400);
  }

  const admin = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  // 3 wrong passwords lock the account for 5 minutes, even for the right password (same as the web).
  const { data: lockedUntil, error: lockError } = await admin.rpc("erp_login_locked_until", { _identifier: identifier });
  if (lockError) return json({ ok: false, reason: "error" }, 500);
  if (lockedUntil) return json({ ok: false, reason: "locked", until: String(lockedUntil) });

  const { data: matches, error } = await admin.rpc("verify_erp_login", { _identifier: identifier, _password: password });
  if (error) return json({ ok: false, reason: "error" }, 500);

  const match = Array.isArray(matches) ? matches[0] : null;
  if (!match?.email) {
    const { data: fail } = await admin.rpc("erp_login_failed", { _identifier: identifier });
    if (fail?.locked_until) return json({ ok: false, reason: "locked", until: String(fail.locked_until) });
    return json({ ok: false, tries_left: typeof fail?.tries_left === "number" ? fail.tries_left : null });
  }

  // An account that cannot be checked is not let in.
  const { data: prof, error: profError } = await admin.from("profiles").select("id,is_disabled").eq("id", match.user_id).maybeSingle();
  if (profError || !prof) return json({ ok: false, reason: "error" }, 500);
  if (prof.is_disabled) return json({ ok: false, reason: "inactive" });
  const { data: emps, error: empError } = await admin.from("employees").select("status").eq("user_id", prof.id);
  if (empError) return json({ ok: false, reason: "error" }, 500);
  if (emps?.some((e: any) => e.status === "inactive")) return json({ ok: false, reason: "inactive" });

  const { data: link, error: linkError } = await admin.auth.admin.generateLink({ type: "magiclink", email: match.email });
  if (linkError) return json({ ok: false, reason: "error" }, 500);

  const props = (link as any)?.properties ?? {};
  return json({ ok: true, email: match.email, token_hash: props.hashed_token ?? null });
});
