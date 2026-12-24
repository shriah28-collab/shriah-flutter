// The picture search services themselves. Each call returns pictures and, when known, the credits left.
export type Suggestion = { thumbnail: string; image: string; title: string; source: string; width?: number; height?: number };
export type ProviderName = "serper" | "serpapi" | "brave" | "duckduckgo" | "bing";
export type ProviderRow = {
  provider: ProviderName; enabled: boolean; api_key: string | null; priority: number; credit_limit: number | null;
  used_month: string | null; used_count: number; balance: number | null; balance_at: string | null; last_error: string | null;
};

export const UA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0 Safari/537.36";
const OFF_UA = "ShriahERP/1.0 (product image lookup)";

type Call = { items: Suggestion[]; balance?: number | null; spent?: number };

async function serperCall(key: string, q: string, n: number): Promise<Call> {
  const res = await fetch("https://google.serper.dev/images", {
    method: "POST", headers: { "X-API-KEY": key, "Content-Type": "application/json" },
    body: JSON.stringify({ q, num: Math.min(10, n), gl: "sa", hl: "en" }), signal: AbortSignal.timeout(8000),
  });
  if (!res.ok) throw new Error(`Serper answered ${res.status}`);
  const j: any = await res.json().catch(() => null);
  const credits = Number(j?.credits);
  const items = ((j?.images ?? []) as any[])
    .filter((r) => r?.imageUrl && /^https?:\/\//.test(r.imageUrl) && (Number(r.imageWidth) || 400) >= 300 && (Number(r.imageHeight) || 400) >= 300)
    .map((r) => ({ thumbnail: String(r.thumbnailUrl || r.imageUrl), image: String(r.imageUrl), title: String(r.title ?? ""), source: "Google (Serper)", width: r.imageWidth, height: r.imageHeight }));
  // Serper's "credits" field is what THIS search cost, not what is left.
  return { items, spent: Number.isFinite(credits) && credits > 0 ? credits : 1 };
}

async function serpapiCall(key: string, q: string, n: number): Promise<Call> {
  const res = await fetch(`https://serpapi.com/search.json?engine=google_images&q=${encodeURIComponent(q)}&hl=en&gl=sa&ijn=0&api_key=${encodeURIComponent(key)}`, { signal: AbortSignal.timeout(12000) });
  if (!res.ok) throw new Error(`SerpApi answered ${res.status}`);
  const j: any = await res.json().catch(() => null);
  if (j?.error) throw new Error(String(j.error).slice(0, 120));
  const items = ((j?.images_results ?? []) as any[])
    .filter((r) => r?.original && /^https?:\/\//.test(r.original) && (Number(r.original_width) || 400) >= 300 && (Number(r.original_height) || 400) >= 300)
    .slice(0, Math.max(n, 10))
    .map((r) => ({ thumbnail: String(r.thumbnail || r.original), image: String(r.original), title: String(r.title ?? ""), source: "Google (SerpApi)", width: r.original_width, height: r.original_height }));
  return { items };
}

async function braveCall(key: string, q: string, n: number): Promise<Call> {
  const res = await fetch(`https://api.search.brave.com/res/v1/images/search?q=${encodeURIComponent(q)}&count=${Math.min(20, n)}&safesearch=strict`, {
    headers: { "X-Subscription-Token": key, Accept: "application/json" }, signal: AbortSignal.timeout(8000),
  });
  if (!res.ok) throw new Error(`Brave answered ${res.status}`);
  // "X-RateLimit-Remaining: 1, 1999" = per-second, per-month. The last number is what is left this month.
  const rem = (res.headers.get("x-ratelimit-remaining") ?? "").split(",").map((x) => Number(x.trim())).filter((x) => Number.isFinite(x));
  const j: any = await res.json().catch(() => null);
  const items = ((j?.results ?? []) as any[])
    .filter((r) => r?.properties?.url && /^https?:\/\//.test(r.properties.url))
    .map((r) => ({ thumbnail: String(r.thumbnail?.src || r.properties.url), image: String(r.properties.url), title: String(r.title ?? ""), source: "Brave", width: r.properties?.width, height: r.properties?.height }));
  return { items, balance: rem.length ? rem[rem.length - 1] : undefined };
}

async function ddgCall(q: string, n: number): Promise<Call> {
  const h = await fetch(`https://duckduckgo.com/?q=${encodeURIComponent(q)}&iax=images&ia=images`, { headers: { "User-Agent": UA }, signal: AbortSignal.timeout(6000) });
  const html = await h.text();
  const m = html.match(/vqd=["']?(\d-[0-9-]+)["']?/) || html.match(/vqd=([0-9-]+)/);
  if (!m) throw new Error("DuckDuckGo blocked this server");
  const res = await fetch(`https://duckduckgo.com/i.js?l=us-en&o=json&q=${encodeURIComponent(q)}&vqd=${m[1]}&f=,,,,,&p=1`, {
    headers: { "User-Agent": UA, Referer: "https://duckduckgo.com/", Accept: "application/json" }, signal: AbortSignal.timeout(6000),
  });
  if (!res.ok) throw new Error(`DuckDuckGo answered ${res.status}`);
  const j: any = await res.json().catch(() => null);
  return { items: ((j?.results ?? []) as any[]).slice(0, n * 2).map((r) => ({ thumbnail: r.thumbnail, image: r.image, title: r.title ?? "", source: "DuckDuckGo", width: r.width, height: r.height })) };
}

async function bingCall(q: string, n: number): Promise<Call> {
  const qft = "&qft=" + encodeURIComponent("+filterui:imagesize-large+filterui:photo-photo");
  const res = await fetch(`https://www.bing.com/images/search?q=${encodeURIComponent(q)}&form=IRFLTR&first=1&count=35&setlang=en-US&cc=US&adlt=strict${qft}`, {
    headers: { "User-Agent": UA, "Accept-Language": "en-US,en;q=0.9", Accept: "text/html" }, signal: AbortSignal.timeout(8000),
  });
  if (!res.ok) throw new Error(`Bing answered ${res.status}`);
  const html = await res.text();
  const out: Suggestion[] = [];
  const re = /\sm="(\{[^"]*murl[^"]*\})"/g;
  let m: RegExpExecArray | null;
  while ((m = re.exec(html)) && out.length < n * 2) {
    try {
      const j = JSON.parse(m[1].replace(/&quot;/g, '"').replace(/&amp;/g, "&"));
      if (j?.murl && /^https?:\/\//.test(j.murl)) out.push({ thumbnail: String(j.turl || j.murl), image: String(j.murl), title: String(j.t ?? ""), source: "Bing" });
    } catch { /* skip */ }
  }
  if (out.length) return { items: out };
  // Last free resort: openly licensed photos.
  const r2 = await fetch(`https://api.openverse.org/v1/images/?q=${encodeURIComponent(q)}&page_size=${Math.min(20, n * 2)}&mature=false`, { headers: { "User-Agent": OFF_UA, Accept: "application/json" }, signal: AbortSignal.timeout(7000) });
  if (!r2.ok) throw new Error(`Bing/Openverse found nothing (${r2.status})`);
  const j2: any = await r2.json().catch(() => null);
  return { items: ((j2?.results ?? []) as any[]).filter((r) => r?.url).map((r) => ({ thumbnail: String(r.thumbnail || r.url), image: String(r.url), title: String(r.title ?? ""), source: "Openverse" })) };
}

export async function callProvider(r: ProviderRow, q: string, n: number): Promise<Call> {
  switch (r.provider) {
    case "serper": return serperCall(r.api_key!, q, n);
    case "serpapi": return serpapiCall(r.api_key!, q, n);
    case "brave": return braveCall(r.api_key!, q, n);
    case "duckduckgo": return ddgCall(q, n);
    default: return bingCall(q, n);
  }
}

/** Credits left (no search is spent). */
export async function fetchBalance(r: ProviderRow): Promise<number | null> {
  try {
    if (r.provider === "serper" && r.api_key) {
      const res = await fetch("https://google.serper.dev/account", { headers: { "X-API-KEY": r.api_key }, signal: AbortSignal.timeout(6000) });
      if (!res.ok) return null;
      const j: any = await res.json().catch(() => null); const b = Number(j?.balance);
      return Number.isFinite(b) ? b : null;
    }
    if (r.provider === "serpapi" && r.api_key) {
      const res = await fetch(`https://serpapi.com/account.json?api_key=${encodeURIComponent(r.api_key)}`, { signal: AbortSignal.timeout(6000) });
      if (!res.ok) return null;
      const j: any = await res.json().catch(() => null);
      const b = Number(j?.total_searches_left ?? j?.plan_searches_left);
      return Number.isFinite(b) ? b : null;
    }
  } catch { /* ignore */ }
  return null;
}
