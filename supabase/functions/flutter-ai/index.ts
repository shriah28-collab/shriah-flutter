// AI and Find Image for the ShRiAh Flutter app. Call: POST { action, data } with the user's JWT.
// Reads run as the signed-in user (Row Level Security), so nobody learns more here than the app shows them.
import { createClient } from "npm:@supabase/supabase-js@2";
import { askActions } from "./ask.ts";
import { invoiceActions } from "./invoice.ts";
import { imageActions } from "./images.ts";
import { productActions } from "./products.ts";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });

export type Ctx = { supabase: any; admin: any; userId: string };
export type Action = (data: any, ctx: Ctx) => Promise<unknown>;

const actions: Record<string, Action> = { ...askActions, ...invoiceActions, ...imageActions, ...productActions };

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  const auth = req.headers.get("Authorization") ?? "";
  const url = Deno.env.get("SUPABASE_URL")!;
  const off = { auth: { persistSession: false, autoRefreshToken: false } };
  const supabase = createClient(url, Deno.env.get("SUPABASE_ANON_KEY")!, { global: { headers: { Authorization: auth } }, ...off });
  const { data: u, error: ue } = await supabase.auth.getUser(auth.replace(/^Bearer\s+/i, ""));
  if (ue || !u?.user) return json({ error: "Not signed in" }, 401);
  const admin = createClient(url, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, off);
  let body: any;
  try {
    body = await req.json();
  } catch {
    return json({ error: "Bad request" }, 400);
  }
  const name = String(body?.action ?? "");
  if (!Object.hasOwn(actions, name)) return json({ error: "Unknown action" }, 404);
  try {
    return json({ ok: true, result: await actions[name](body?.data ?? {}, { supabase, admin, userId: u.user.id }) });
  } catch (e) {
    if ((e as any)?.name === "ZodError") return json({ error: "Bad request" }, 400);
    console.error(name, (e as Error)?.message);
    return json({ error: (e as Error)?.message ?? "Failed" }, 400);
  }
});
