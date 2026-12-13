// Server-side actions for the ShRiAh Flutter app. Each action is a 1:1 port of a web
// createServerFn (same checks, same writes). Call: POST { action, data } with the user's JWT.
import { createClient } from "npm:@supabase/supabase-js@2";
import { employeeActions } from "./employee.ts";
import { securityActions } from "./security.ts";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });

export type Ctx = { supabase: any; admin: any; userId: string };
export type Action = (data: any, ctx: Ctx) => Promise<unknown>;

const actions: Record<string, Action> = {
  ...employeeActions,
  ...securityActions,
};

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  const auth = req.headers.get("Authorization") ?? "";
  const url = Deno.env.get("SUPABASE_URL")!;
  const supabase = createClient(url, Deno.env.get("SUPABASE_ANON_KEY")!, {
    global: { headers: { Authorization: auth } },
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const { data: u, error: ue } = await supabase.auth.getUser(auth.replace(/^Bearer\s+/i, ""));
  if (ue || !u?.user) return json({ error: "Not signed in" }, 401);
  const admin = createClient(url, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false, autoRefreshToken: false } });
  let body: any;
  try {
    body = await req.json();
  } catch {
    return json({ error: "Bad request" }, 400);
  }
  const fn = actions[String(body?.action ?? "")];
  if (!fn) return json({ error: "Unknown action" }, 404);
  try {
    const result = await fn(body?.data ?? {}, { supabase, admin, userId: u.user.id });
    return json({ ok: true, result });
  } catch (e) {
    return json({ error: (e as Error)?.message ?? "Failed" }, 400);
  }
});
