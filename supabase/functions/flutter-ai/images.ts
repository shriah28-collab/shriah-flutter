// Find Image: search sources, saved pictures, cache and credit limits (web image-search.server.ts, find-product-image.functions.ts, image-search-config.functions.ts).
// The API keys stay on the server; the app only learns whether one exists and its last 4 characters.
import { createClient } from "npm:@supabase/supabase-js@2";
import { z } from "npm:zod@3";
import type { Action, Ctx } from "./index.ts";
import { aiKey, aiText, needAdmin, needPage, parseJson, riyadhMonth } from "./core.ts";
import { callProvider, fetchBalance, type ProviderName, type ProviderRow, type Suggestion, UA } from "./sources.ts";

const PROVIDER_LABEL: Record<ProviderName, string> = {
  serper: "Serper (Google Images)", serpapi: "SerpApi (Google Images)", brave: "Brave Search", duckduckgo: "DuckDuckGo", bing: "Bing (free, built-in)",
};
const NEEDS_KEY: Record<ProviderName, boolean> = { serper: true, serpapi: true, brave: true, duckduckgo: false, bing: false };

const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false, autoRefreshToken: false } }) as any;
type SearchSettings = { auto_fallback: boolean; cache_days: number; results_per_search: number };

async function loadProviders(): Promise<ProviderRow[]> {
  const { data } = await db.from("image_search_providers").select("*").order("priority", { ascending: true });
  // The web server can hold a Serper / Brave key of its own; the same key can be given here as a secret.
  return ((data ?? []) as ProviderRow[]).map((r) => {
    const env = r.provider === "serper" ? Deno.env.get("SERPER_API_KEY") : r.provider === "brave" ? Deno.env.get("BRAVE_API_KEY") : undefined;
    return { ...r, api_key: r.api_key || env || null };
  });
}
async function loadSettings(): Promise<SearchSettings> {
  const { data } = await db.from("image_search_settings").select("auto_fallback,cache_days,results_per_search").eq("id", 1).maybeSingle();
  return { auto_fallback: data?.auto_fallback ?? false, cache_days: data?.cache_days ?? 30, results_per_search: data?.results_per_search ?? 10 };
}

/** Used this month, with the counter reset on the 1st (Saudi time). */
function usedThisMonth(r: ProviderRow): number { return r.used_month === riyadhMonth() ? r.used_count : 0; }
function limitReached(r: ProviderRow): boolean { return r.credit_limit != null && r.credit_limit > 0 && usedThisMonth(r) >= r.credit_limit; }
function isUsable(r: ProviderRow): boolean {
  return r.enabled && (!NEEDS_KEY[r.provider] || !!r.api_key) && !limitReached(r);
}

async function recordUse(r: ProviderRow, patch: { balance?: number | null; spent?: number; error?: string | null } = {}) {
  const month = riyadhMonth();
  const used = (r.used_month === month ? r.used_count : 0) + 1;
  const upd: Record<string, unknown> = { used_month: month, used_count: used, last_error: patch.error ?? null, updated_at: new Date().toISOString() };
  if (patch.balance != null) { upd.balance = patch.balance; upd.balance_at = new Date().toISOString(); }
  else if (patch.spent && r.balance != null) { upd.balance = Math.max(0, r.balance - patch.spent); upd.balance_at = new Date().toISOString(); }
  await db.from("image_search_providers").update(upd).eq("provider", r.provider);
}
async function recordError(r: ProviderRow, msg: string) {
  await db.from("image_search_providers").update({ last_error: msg.slice(0, 200), updated_at: new Date().toISOString() }).eq("provider", r.provider);
}

/** Cache / library key: lower-case words only, so "Almarai  Milk 1L" and "almarai milk 1l" are the same request. */
function normalizeKey(text: string): string {
  return text.toLowerCase().replace(/[^a-z0-9؀-ۿঀ-৿]+/g, " ").replace(/\s+/g, " ").trim();
}

/** Keeps only results whose title/address mention enough of the searched words. */
function relevant(query: string, text: string): boolean {
  const stop = new Set(["product", "package", "packaging", "the", "and", "for", "with", "white", "background"]);
  const tokens = query.toLowerCase().split(/[^a-z0-9؀-ۿ]+/).filter((t) => t.length >= 3 && !stop.has(t) && !/^\d+[a-z]*$/.test(t));
  if (!tokens.length) return true;
  const hay = text.toLowerCase();
  const hits = tokens.filter((t) => hay.includes(t)).length;
  if (tokens.length >= 2 && !hay.includes(tokens[0])) return false;
  return hits >= Math.ceil(tokens.length / 2);
}

// ---------- balances (no search is spent) ----------
async function refreshBalances(): Promise<void> {
  for (const r of await loadProviders()) {
    if (r.provider !== "serper" && r.provider !== "serpapi") continue;
    if (!r.api_key) continue;
    const b = await fetchBalance(r);
    if (b != null) await db.from("image_search_providers").update({ balance: b, balance_at: new Date().toISOString(), last_error: null }).eq("provider", r.provider);
  }
}

// ---------- smart query ----------
/** One good query the first time: English brand + type + size, plus "white background" for clean photos. */
async function smartQuery(text: string, ctx: Ctx): Promise<string> {
  let q = text.trim();
  if (/[^\x00-\x7f]/.test(q) && aiKey()) {
    // Arabic / Bengali names: turned into an English phrase once (before spending a search).
    try {
      const out = await aiText(ctx, {
        system: "You help find a product photo on the web. Turn the product name (may be Arabic, Bengali, English or mixed, may have typos) into the best SHORT English image-search phrase: brand + product type + size if given. Use the real brand spelling. Answer ONLY JSON {\"q\":\"...\"}.",
        user: q, maxTokens: 80, feature: "Find image",
      });
      const r = String(parseJson(out)?.q ?? "").trim();
      if (r.length >= 3 && r.length <= 120) q = r;
    } catch { /* keep the original text */ }
  }
  return /white background|product/i.test(q) ? q : `${q} product white background`;
}

// ---------- library + cache ----------
async function fromLibrary(key: string): Promise<Suggestion[]> {
  if (!key) return [];
  const { data } = await db.from("image_library").select("url,title").eq("query_key", key).order("created_at", { ascending: false }).limit(6);
  return ((data ?? []) as any[]).map((r) => ({ thumbnail: r.url, image: r.url, title: r.title ?? "", source: "Saved before" }));
}
async function addToLibrary(queryText: string, url: string, title?: string | null) {
  const key = normalizeKey(queryText);
  if (!key) return;
  await db.from("image_library").upsert({ query_key: key, url, title: title ?? null }, { onConflict: "url" });
}
async function fromCache(key: string, days: number): Promise<{ results: Suggestion[]; provider: string | null } | null> {
  const { data } = await db.from("image_search_cache").select("results,provider,created_at").eq("query_key", key).maybeSingle();
  if (!data) return null;
  if (Date.now() - new Date(data.created_at).getTime() > days * 86_400_000) return null;
  return { results: data.results as Suggestion[], provider: data.provider ?? null };
}
async function toCache(key: string, provider: string, results: Suggestion[]) {
  if (!key || !results.length) return;
  await db.from("image_search_cache").upsert({ query_key: key, provider, results, created_at: new Date().toISOString() }, { onConflict: "query_key" });
}
async function clearCache() { await db.from("image_search_cache").delete().neq("query_key", ""); }

// ---------- the search ----------
type SearchResult = {
  suggestions: Suggestion[];
  from: "library" | "cache" | "api" | "none";
  used: ProviderName | null;
  next: ProviderName | null; // the next source the person may try by hand
  note: string;
  allOff?: boolean;
};
const inflight = new Map<string, Promise<SearchResult>>();

const MIN_GOOD = 3;

function searchImages(input: { text: string; barcode?: string; provider?: ProviderName; ctx: Ctx; force?: boolean }): Promise<SearchResult> {
  const text = (input.text || input.barcode || "").trim();
  const key = normalizeKey(text);
  const flight = `${key}|${input.provider ?? ""}`;
  const running = inflight.get(flight);
  if (running) return running; // the same request twice = one search
  const job = run(text, key, input).finally(() => inflight.delete(flight));
  inflight.set(flight, job);
  return job;
}

async function run(text: string, key: string, input: { barcode?: string; provider?: ProviderName; ctx: Ctx; force?: boolean }): Promise<SearchResult> {
  if (!key) return { suggestions: [], from: "none", used: null, next: null, note: "Type a name, barcode or brand." };
  const settings = await loadSettings();
  const rows = await loadProviders();
  const manual = !!input.provider;

  let seen: Suggestion[] = [];
  let firstFrom: SearchResult["from"] = "none";
  let firstProvider: ProviderName | null = null;

  if (!manual) {
    const lib = await fromLibrary(key);
    if (lib.length >= MIN_GOOD) return { suggestions: lib, from: "library", used: null, next: null, note: "Pictures you saved before. No search credit used." };
    const c = await fromCache(key, settings.cache_days);
    if (c && c.results.length >= MIN_GOOD) return { suggestions: [...lib, ...c.results].slice(0, 20), from: "cache", used: (c.provider as ProviderName) ?? null, next: nextAfter(rows, (c.provider as ProviderName) ?? null), note: "Found earlier. No search credit used." };
    seen = [...lib];
  } else {
    const c = input.force ? null : await fromCache(key, settings.cache_days);
    if (c) { seen = c.results; firstFrom = "cache"; firstProvider = (c.provider as ProviderName) ?? null; }
  }

  if (!manual && !rows.some((r) => r.enabled)) {
    return { suggestions: seen.slice(0, 20), from: seen.length ? "library" : "none", used: null, next: null, allOff: true, note: "All search sources are off, so no new results. Turn one on in Settings → Find Image." };
  }

  const q = await smartQuery(text, input.ctx);
  const queue = manual ? rows.filter((r) => r.provider === input.provider && (input.force ? (!NEEDS_KEY[r.provider] || !!r.api_key) : isUsable(r))) : rows.filter(isUsable);
  const notes: string[] = [];
  let used: ProviderName | null = firstProvider;
  let lastTried: ProviderName | null = manual ? input.provider! : null;

  for (const r of queue) {
    lastTried = r.provider;
    try {
      const call = await callProvider(r, q, settings.results_per_search);
      const good = call.items.filter((x) => x.thumbnail && x.image && (input.force || relevant(text, `${x.title} ${x.source} ${x.image}`)) && !seen.some((y) => y.image === x.image));
      await recordUse(r, { balance: call.balance, spent: call.spent });
      if (good.length) { seen = [...seen, ...good]; used = r.provider; }
      else notes.push(`${PROVIDER_LABEL[r.provider]} found no good picture.`);
      if (seen.length >= MIN_GOOD) break;
      // Few results: a second search only happens when auto-fallback is ON (otherwise the person taps "Try next source").
      if (!settings.auto_fallback) break;
    } catch (e: any) {
      // A failed call normally costs nothing, so moving on to the next source is safe.
      const msg = String(e?.message ?? e).replace(/https?:\/\/\S+/g, "(address)"); // a web address can hold the key
      await recordError(r, msg);
      notes.push(`${PROVIDER_LABEL[r.provider]}: ${msg}`);
    }
  }

  if (!queue.length) notes.push(manual ? "That source is off, has no key, or its credit limit is reached." : "No search source is ready. Turn one on in Settings → Find Image.");
  if (seen.length && used && !input.force) await toCache(key, used, seen);
  return {
    suggestions: seen.slice(0, 20),
    from: seen.length ? (firstFrom === "cache" && used === firstProvider ? "cache" : "api") : "none",
    used,
    next: nextAfter(rows, lastTried),
    note: notes.join(" "),
  };
}

/** The usable source after `current` in the person's order (for the "Try next source" button). */
function nextAfter(rows: ProviderRow[], current: ProviderName | null): ProviderName | null {
  const usable = rows.filter(isUsable).map((r) => r.provider);
  if (!usable.length) return null;
  if (!current) return null;
  const i = usable.indexOf(current);
  if (i === -1) return usable[0] ?? null;
  return usable[i + 1] ?? null;
}

// ---------- saving a chosen picture ----------
const BUCKET = "shop-product-images";
/** Picture type from the first bytes, for servers that send a wrong content-type. */
function sniffImage(b: Uint8Array): string | null {
  if (b[0] === 0xff && b[1] === 0xd8) return "image/jpeg";
  if (b[0] === 0x89 && b[1] === 0x50 && b[2] === 0x4e && b[3] === 0x47) return "image/png";
  if (b[0] === 0x47 && b[1] === 0x49 && b[2] === 0x46) return "image/gif";
  if (b[0] === 0x52 && b[1] === 0x49 && b[2] === 0x46 && b[3] === 0x46 && b[8] === 0x57 && b[9] === 0x45) return "image/webp";
  return null;
}

/** Only public web addresses (no local or private network). Exported for the test. */
export function publicUrl(u: string): boolean {
  try {
    const x = new URL(u), h = x.hostname.toLowerCase();
    if ((x.protocol !== "https:" && x.protocol !== "http:") || x.username || x.password || (x.port && x.port !== "80" && x.port !== "443")) return false;
    if (h.startsWith("[") || !h.includes(".") || /\.(local|internal|localhost)\.?$/.test(h)) return false;
    return !/^(0|10|127|169\.254|192\.168|172\.(1[6-9]|2\d|3[01])|100\.(6[4-9]|[7-9]\d|1[01]\d|12[0-7]))\./.test(h);
  } catch { return false; }
}
/** Downloads a picture; null when the address gives none. Every redirect is checked again. */
async function fetchImage(url: string): Promise<{ buf: Uint8Array; type: string } | null> {
  try {
    for (let hop = 0; hop < 5; hop++) {
      if (!publicUrl(url)) return null;
      const res = await fetch(url, { headers: { "User-Agent": UA, "Accept": "image/webp,image/png,image/jpeg,image/*;q=0.8", "Referer": new URL(url).origin + "/" }, redirect: "manual", signal: AbortSignal.timeout(15_000) });
      const to = res.headers.get("location");
      if (res.status >= 300 && res.status < 400 && to) { await res.body?.cancel(); url = new URL(to, url).href; continue; }
      if (!res.ok || Number(res.headers.get("content-length") ?? 0) > 8 * 1024 * 1024) { await res.body?.cancel(); return null; }
      const buf = new Uint8Array(await res.arrayBuffer());
      const type = sniffImage(buf);
      return type && buf.byteLength <= 8 * 1024 * 1024 ? { buf, type } : null;
    }
  } catch { /* blocked, slow or broken address */ }
  return null;
}

const provider = z.enum(["serper", "serpapi", "brave", "duckduckgo", "bing"]);
const seesProducts = (ctx: Ctx) => needPage(ctx, "price-compare", "store-admin");
const must = (r: { error: any }) => { if (r.error) throw new Error(r.error.message); };

export const imageActions: Record<string, Action> = {
  img_search: async (raw, ctx) => {
    const d = z.object({ text: z.string().trim().min(1).max(200), provider: provider.optional() }).parse(raw);
    await seesProducts(ctx);
    return await searchImages({ text: d.text, provider: d.provider, ctx });
  },
  img_save: async (raw, ctx) => {
    const d = z.object({ url: z.string().url().max(2000), fallbackUrl: z.string().url().max(2000).optional(), queryText: z.string().max(200).optional(), title: z.string().max(300).optional() }).parse(raw);
    await seesProducts(ctx);
    // Many shop sites block downloads of the full picture; then the search engine's preview copy is used.
    const got = (await fetchImage(d.url)) ?? (d.fallbackUrl ? await fetchImage(d.fallbackUrl) : null);
    if (!got) throw new Error("This picture's website blocks downloads. Please pick another picture.");
    const path = `web-${Date.now()}-${Math.random().toString(36).slice(2, 8)}.${got.type === "image/jpeg" ? "jpg" : got.type.split("/")[1]}`;
    must(await db.storage.from(BUCKET).upload(path, got.buf, { contentType: got.type, cacheControl: "31536000", upsert: false }));
    const url = db.storage.from(BUCKET).getPublicUrl(path).data.publicUrl;
    // The next search for the same product shows this picture first and spends no credit.
    if (d.queryText?.trim()) await addToLibrary(d.queryText, url, d.title);
    return { url };
  },
  img_config: async (_raw, ctx) => {
    await needAdmin(ctx);
    const [rows, settings] = await Promise.all([loadProviders(), loadSettings()]);
    return {
      settings,
      providers: rows.map((r) => ({
        provider: r.provider, enabled: r.enabled, needsKey: NEEDS_KEY[r.provider], hasKey: !!r.api_key, keyTail: r.api_key ? r.api_key.slice(-4) : null,
        creditLimit: r.credit_limit, usedThisMonth: usedThisMonth(r), limitReached: limitReached(r), balance: r.balance, lastError: r.last_error,
      })),
    };
  },
  img_save_provider: async (raw, ctx) => {
    const d = z.object({ provider, enabled: z.boolean().optional(), apiKey: z.string().trim().min(8).max(300).optional(), creditLimit: z.number().int().min(0).max(10_000_000).nullable().optional() }).parse(raw);
    await needAdmin(ctx);
    const patch: Record<string, unknown> = { updated_at: new Date().toISOString() };
    if (d.enabled !== undefined) patch.enabled = d.enabled;
    if (d.apiKey) patch.api_key = d.apiKey;
    if (d.creditLimit !== undefined) patch.credit_limit = d.creditLimit || null;
    must(await db.from("image_search_providers").update(patch).eq("provider", d.provider));
    return { ok: true };
  },
  img_save_order: async (raw, ctx) => {
    const d = z.object({ order: z.array(provider).min(1).max(5) }).parse(raw);
    await needAdmin(ctx);
    for (const [i, p] of d.order.entries()) must(await db.from("image_search_providers").update({ priority: i + 1 }).eq("provider", p));
    return { ok: true };
  },
  img_save_settings: async (raw, ctx) => {
    const d = z.object({ autoFallback: z.boolean().optional(), cacheDays: z.number().int().min(1).max(365).optional(), resultsPerSearch: z.number().int().min(3).max(20).optional() }).parse(raw);
    await needAdmin(ctx);
    const patch = Object.fromEntries(Object.entries({ auto_fallback: d.autoFallback, cache_days: d.cacheDays, results_per_search: d.resultsPerSearch }).filter(([, v]) => v !== undefined));
    if (Object.keys(patch).length) must(await db.from("image_search_settings").update(patch).eq("id", 1));
    return { ok: true };
  },
  img_balances: async (_raw, ctx) => { await needAdmin(ctx); await refreshBalances(); return { ok: true }; },
  /** One real search (uses 1 credit) so the person knows the source works. */
  img_test: async (raw, ctx) => {
    const d = z.object({ provider, query: z.string().max(200).optional() }).parse(raw);
    await needAdmin(ctx);
    const res = await searchImages({ text: d.query?.trim() || "pepsi can", provider: d.provider, ctx, force: true });
    return { count: res.suggestions.length, message: res.note, pictures: res.suggestions.slice(0, 6).map((x) => ({ thumbnail: x.thumbnail, title: x.title })) };
  },
  img_clear_cache: async (_raw, ctx) => { await needAdmin(ctx); await clearCache(); return { ok: true }; },
};
