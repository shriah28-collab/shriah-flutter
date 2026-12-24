// Claude for the Flutter app: one call helper, usage log and monthly limit (same tables as the web app).
import type { Ctx } from "./index.ts";

export const MODEL = { fast: "claude-haiku-5-5", smart: "claude-sonnet-5-5" } as const;
// Estimated USD per 1 million tokens, only for the usage panel (same numbers as the web).
const PRICE: Record<string, [number, number]> = { "claude-haiku-5-5": [1, 5], "claude-sonnet-5-5": [3, 15] };

export type Ask = { system: string; messages: any[]; tools?: any[]; lastRound?: boolean; maxTokens: number; tier?: "fast" | "smart"; feature: string };

export const aiKey = () => Deno.env.get("ANTHROPIC_API_KEY") ?? "";
export const riyadhNow = () => new Date(Date.now() + 3 * 3600e3);
export const riyadhMonth = () => riyadhNow().toISOString().slice(0, 7);

async function log(ctx: Ctx, feature: string, model: string, inTok: number, outTok: number, cost: number, error?: string) {
  const { error: e } = await ctx.admin.from("ai_usage_log").insert({
    user_id: ctx.userId, feature, model, input_tokens: Math.round(inTok), output_tokens: outTok, cost_usd: cost, ok: !error, error: error?.slice(0, 200) ?? null,
  });
  if (e) console.error("usage log", e.message);
}

/** Every row of a query, 1000 at a time. [build] returns a fresh, ordered query. */
export async function allRows(build: () => any, max = 50_000): Promise<any[]> {
  const out: any[] = [];
  for (let at = 0; at < max; at += 1000) {
    const { data, error } = await build().range(at, at + 999);
    if (error) throw new Error(error.message);
    out.push(...(data ?? []));
    if ((data ?? []).length < 1000) return out;
  }
  throw new Error("Too many rows. Use a shorter period.");
}

async function checkBudget(ctx: Ctx) {
  const { data: cfg } = await ctx.admin.from("ai_config").select("hard_stop,monthly_limit_usd").eq("id", 1).maybeSingle();
  if (!cfg?.hard_stop || !(Number(cfg.monthly_limit_usd) > 0)) return;
  const from = new Date(`${riyadhMonth()}-01T00:00:00+03:00`).toISOString();
  const rows = await allRows(() => ctx.admin.from("ai_usage_log").select("cost_usd").gte("created_at", from).order("id"));
  if (rows.reduce((a, x) => a + Number(x.cost_usd), 0) >= Number(cfg.monthly_limit_usd)) throw new Error("Monthly AI limit reached. Super Admin can raise it in the AI page.");
}

/** One Claude answer (raw: it can hold tool calls). */
export async function claude(ctx: Ctx, r: Ask): Promise<any> {
  if (!aiKey()) throw new Error("The Claude key is not added on the server yet.");
  await checkBudget(ctx);
  const model = MODEL[r.tier ?? "fast"];
  const res = await fetch("https://api.anthropic.com/v1/messages", {
    method: "POST",
    headers: { "content-type": "application/json", "x-api-key": aiKey(), "anthropic-version": "2023-06-01" },
    body: JSON.stringify({
      model, max_tokens: r.maxTokens, messages: r.messages, ...(r.tools ? { tools: r.tools, ...(r.lastRound ? { tool_choice: { type: "none" } } : {}) } : {}),
      system: [{ type: "text", text: r.system, cache_control: { type: "ephemeral" } }],
    }),
    signal: AbortSignal.timeout(110_000),
  });
  if (!res.ok) {
    console.error("claude", res.status, (await res.text()).slice(0, 500));
    await log(ctx, r.feature, model, 0, 0, 0, `HTTP ${res.status}`);
    if (res.status === 429 || res.status === 529) throw new Error("AI is busy right now. Try again shortly.");
    if ([401, 402, 403].includes(res.status)) throw new Error("AI service key or credits problem. Check the Anthropic account.");
    throw new Error(`AI service is unavailable (${res.status}).`);
  }
  const j = await res.json(), u = j?.usage ?? {}, [pi, po] = PRICE[model];
  const plain = Number(u.input_tokens ?? 0), wrote = Number(u.cache_creation_input_tokens ?? 0), read = Number(u.cache_read_input_tokens ?? 0), out = Number(u.output_tokens ?? 0);
  await log(ctx, r.feature, model, plain + wrote + read, out, ((plain + wrote * 1.25 + read * 0.1) * pi + out * po) / 1e6);
  return j;
}

export const textOf = (j: any): string => (j?.content ?? []).filter((c: any) => c.type === "text").map((c: any) => c.text).join("").trim();

/** Question with an optional photo, text answer. */
export async function aiText(ctx: Ctx, r: { system: string; user: string; image?: string; maxTokens: number; tier?: "fast" | "smart"; feature: string }): Promise<string> {
  const content: any[] = [];
  if (r.image) {
    const m = /^data:(image\/[a-z+]+);base64,(.+)$/s.exec(r.image);
    if (!m) throw new Error("The image could not be read.");
    content.push({ type: "image", source: { type: "base64", media_type: m[1], data: m[2] } });
  }
  content.push({ type: "text", text: r.user });
  return textOf(await claude(ctx, { system: r.system, messages: [{ role: "user", content }], maxTokens: r.maxTokens, tier: r.tier, feature: r.feature }));
}

/** The first JSON object in an answer. */
export function parseJson(text: string): any {
  const m = text.match(/\{[\s\S]*\}/);
  try { return JSON.parse(m ? m[0] : text); } catch { throw new Error("AI returned an unreadable answer."); }
}

// ---------------- who may use what (same rules as lib/core/access.dart) ----------------
const VIEW: Record<string, string> = {
  "shop": "shop.view", "store-admin": "wholesale.view", "company-vault": "important_papers.view", "purchase-tax": "purchase_tax.view", "daily-report": "daily_report.view",
  "price-compare": "price_compare.view", "my-expenses": "my_wallet.view", "reports": "reports.view", "summary": "summary.view", "daily-closing": "daily_closing.view",
  "employees": "employees.view", "company-transactions": "company_transactions.view", "sales-return": "sales_return.view", "ai-insights": "ai_insights.view", "settings": "settings.view",
};
const ROLE: Record<string, string[]> = {
  manager: ["summary", "shop", "reports", "daily-closing", "ai-insights", "employees", "company-transactions", "settings", "store-admin", "sales-return", "my-expenses", "price-compare", "company-vault", "purchase-tax", "daily-report"],
  accountant: ["reports", "daily-closing", "summary", "price-compare", "daily-report"],
  cashier: ["shop", "price-compare", "my-expenses", "daily-report"],
  purchaser: ["price-compare", "my-expenses"], verifier: ["price-compare", "my-expenses"],
  deliveryman: ["store-admin", "price-compare", "my-expenses"], sales_delivery: ["store-admin", "price-compare", "my-expenses"],
  salesman: ["price-compare", "my-expenses"], staff: ["summary", "shop", "reports", "price-compare", "my-expenses", "daily-report"],
};
/** sales: a sales delivery login, which the app shows no buying prices and no sales of others. */
export type Access = { admin: boolean; sales: boolean; pages: Set<string> };

export function pagesFor(basics: any, rba: any): Access {
  const roles: string[] = basics?.roles ?? [];
  if (roles.includes("admin") || roles.includes("super_admin")) return { admin: true, sales: false, pages: new Set(Object.keys(VIEW)) };
  const pages = new Set<string>();
  if (rba?.controlled === true) {
    const keys = new Set<string>();
    for (const a of rba.assignments ?? []) for (const k of a.keys ?? []) if (a.shop_scope !== "hide" || !String(k).startsWith("shop.")) keys.add(String(k));
    for (const [p, k] of Object.entries(VIEW)) if (keys.has(k)) pages.add(p);
  } else {
    for (const g of basics?.grants ?? []) pages.add(String(g));
    for (const r of roles) { for (const p of ROLE[r] ?? []) pages.add(p); if (r !== "viewer") pages.add("price-compare"); }
  }
  return { admin: false, sales: roles.includes("sales_delivery") && !roles.includes("manager"), pages };
}

export async function accessOf(ctx: Ctx): Promise<Access> {
  const [b, r] = await Promise.all([ctx.supabase.rpc("my_access_basics"), ctx.supabase.rpc("rba_access_of", { _uid: ctx.userId })]);
  if (b.error || r.error) throw new Error("Could not check your permissions. Try again.");
  return pagesFor(b.data, r.data);
}

/** Stops unless the person may open at least one of the pages. */
export async function needPage(ctx: Ctx, ...any: string[]): Promise<Access> {
  const a = await accessOf(ctx);
  if (!a.admin && !any.some((p) => a.pages.has(p))) throw new Error("You don't have permission to perform this action.");
  return a;
}
export async function needAdmin(ctx: Ctx) {
  if (!(await accessOf(ctx)).admin) throw new Error("Administrator access required.");
}
