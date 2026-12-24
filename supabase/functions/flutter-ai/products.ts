// Price Compare: which product is in a photo, and search tags (web ai.functions.ts aiIdentifyProduct, pc-tags.functions.ts, price-compare/tags.ts).
import { z } from "npm:zod@3";
import type { Action } from "./index.ts";
import { aiKey, aiText, needPage, parseJson } from "./core.ts";

/** Below this many good tags the product is flagged for review instead of being filled with weak tags. */
export const MIN_GOOD_TAGS = 40;
export const MAX_TAGS = 130;

const ARABIC_DIGITS = "٠١٢٣٤٥٦٧٨٩";
const BENGALI_DIGITS = "০১২৩৪৫৬৭৮৯";

/** Lower-case search key: Arabic harakat/tatweel removed, Arabic/Bangla digits → 0-9, punctuation → space. */
export function tagKey(s: string): string {
  let t = s.normalize("NFKC").replace(/[\u064B-\u065F\u0670\u06D6-\u06ED]/g, "").replace(/\u0640/g, "");
  t = t.replace(/[٠-٩]/g, (d) => String(ARABIC_DIGITS.indexOf(d)));
  t = t.replace(/[০-৯]/g, (d) => String(BENGALI_DIGITS.indexOf(d)));
  return t.toLowerCase().replace(/[^\p{L}\p{M}\p{N}.]+/gu, " ").replace(/\s+/g, " ").trim();
}

export function tagLang(s: string): "ar" | "bn" | "latin" {
  if (/[\u0600-\u06FF]/.test(s)) return "ar";
  if (/[\u0980-\u09FF]/.test(s)) return "bn";
  return "latin";
}

export type ProductForTags = { name: string; brand?: string | null; unit?: string | null; barcode?: string | null };
export type CleanTag = { tag: string; key: string; lang: "ar" | "bn" | "latin" };

/**
 * Keeps only usable tags: drops empty / very long / duplicate (normalised) ones, one-letter words,
 * and long digit codes that are not this product's own barcode (the AI must never invent barcodes).
 */
export function cleanTags(raw: unknown[], p: ProductForTags): CleanTag[] {
  const seen = new Set<string>();
  const out: CleanTag[] = [];
  const barcode = (p.barcode ?? "").replace(/\D/g, "");
  for (const x of raw) {
    if (typeof x !== "string") continue;
    const tag = x.replace(/\s+/g, " ").trim();
    if (!tag || tag.length > 60) continue;
    const key = tagKey(tag);
    if (!key || key.length < 2 || seen.has(key)) continue;
    // a long pure-digit code must be this product's own barcode
    const digitsOnly = key.replace(/\s/g, "");
    if (/^\d{6,}$/.test(digitsOnly) && digitsOnly !== barcode) continue;
    seen.add(key);
    out.push({ tag, key, lang: tagLang(tag) });
    if (out.length >= MAX_TAGS) break;
  }
  return out;
}

/** Pulls the tags array out of an AI answer (plain JSON or fenced/cut-off text). */
export function parseTagList(text: string): unknown[] {
  const m = text.match(/\{[\s\S]*\}/);
  try {
    const j = JSON.parse(m ? m[0] : text);
    return Array.isArray(j?.tags) ? j.tags : [];
  } catch {
    // cut-off answer: keep the complete strings we can find
    return [...text.matchAll(/"((?:[^"\\]|\\.){1,120})"/g)].map((x) => x[1]).filter((s) => s !== "tags");
  }
}

export const TAG_SYSTEM_PROMPT = [
  "You create search aliases for a shop's product list. Answer ONLY JSON: {\"tags\":[\"...\"]}.",
  `Give ${MIN_GOOD_TAGS}–${MAX_TAGS} DIFFERENT short search phrases (1–4 words) a shop worker might type or say for this product.`,
  "Cover: English; Arabic script; Bangla script; Banglish (Bangla written in Latin letters); Arabic transliteration; common",
  "pronunciation and voice-recognition mistakes; common spelling mistakes; Saudi market names; words Bangladeshi shop workers use.",
  "Include brand, product type, flavour, size and quantity in several forms (e.g. 125ml, 125 ml, ١٢٥ مل, 125 ملي).",
  "Treat 1L = 1000ml and 1kg = 1000g as the same size, but never mix different sizes or flavours.",
  "Rules: use ONLY facts given in the product data. Never invent a brand, flavour, barcode or attribute.",
  "No generic words alone (like 'milk' or 'drink') unless they are part of a fuller phrase. No duplicates. No filler.",
].join(" ");

export function tagUserPrompt(p: ProductForTags & { category?: string | null; notes?: string | null }): string {
  return [
    `Product name: ${p.name}`,
    p.brand ? `Brand: ${p.brand}` : null,
    p.unit ? `Size / unit: ${p.unit}` : null,
    p.category ? `Category: ${p.category}` : null,
    p.barcode ? `Barcode: ${p.barcode}` : null,
    p.notes ? `Notes: ${p.notes}` : null,
  ].filter(Boolean).join("\n");
}

const STALE_MS = 10 * 60_000; // a 'processing' product older than this was interrupted → pending again
const RETRY_GAP_MS = 5 * 60_000; // a failed product waits this long before the next automatic try
const MAX_ATTEMPTS = 3;

/** One small batch of products (or one product by id). Each is claimed first, so two phones never pay for the same product. */
const tagBatch: Action = async (raw, ctx) => {
    const data = z.object({ limit: z.number().int().min(1).max(3).default(2), productId: z.string().uuid().optional() }).parse(raw);
    await needPage(ctx, "price-compare");
    if (!aiKey()) throw new Error("The Claude key is not added on the server yet.");
    const sb = ctx.supabase;
    const now = Date.now();

    await sb.from("price_compare_products").update({ tag_status: "pending", tag_started_at: null })
      .eq("tag_status", "processing").lt("tag_started_at", new Date(now - STALE_MS).toISOString());

    const wanted = data.productId
      ? (q: any) => q.eq("id", data.productId)
      : (q: any) => q.or(`tag_status.eq.pending,and(tag_status.eq.failed,tag_attempts.lt.${MAX_ATTEMPTS},tag_started_at.lt.${new Date(now - RETRY_GAP_MS).toISOString()})`);
    const { data: rows, error } = await wanted(sb.from("price_compare_products")
      .select("id,name,brand,unit,barcode,category,notes,tag_attempts,tag_status,tag_started_at"))
      .order("created_at", { ascending: false })
      .limit(data.limit);
    if (error) throw new Error(error.message);

    let done = 0, failed = 0;
    for (const p of rows ?? []) {
      const attempts = (p.tag_attempts ?? 0) + 1;
      const { data: claimed } = await sb.from("price_compare_products")
        .update({ tag_status: "processing", tag_started_at: new Date().toISOString(), tag_attempts: attempts })
        .eq("id", p.id).eq("tag_status", p.tag_status).select("id");
      if (!claimed?.length) continue;

      try {
        const text = await aiText(ctx, { system: TAG_SYSTEM_PROMPT, user: tagUserPrompt(p), maxTokens: 3000, feature: "Product tags" });
        const tags = cleanTags(parseTagList(text), p);
        if (tags.length < MIN_GOOD_TAGS) {
          // Not good enough: flag for review instead of filling the list with weak tags.
          await sb.from("price_compare_products").update({
            tag_status: "failed", tag_attempts: MAX_ATTEMPTS, tag_started_at: new Date().toISOString(),
            tag_error: `needs review: only ${tags.length} good tags`,
          }).eq("id", p.id);
          failed++;
          continue;
        }
        // Replace only the AI tags. Manual tags and voice / name rules are separate tables and are never touched.
        const { error: delErr } = await sb.from("price_compare_ai_tags").delete().eq("product_id", p.id).eq("source", "ai");
        if (delErr) throw new Error(delErr.message);
        const payload = tags.map((t) => ({ product_id: p.id, tag: t.tag, tag_key: t.key, lang: t.lang, source: "ai", enabled: true }));
        for (let i = 0; i < payload.length; i += 100) {
          const { error: insErr } = await sb.from("price_compare_ai_tags")
            .upsert(payload.slice(i, i + 100), { onConflict: "product_id,tag_key", ignoreDuplicates: true });
          if (insErr) throw new Error(insErr.message);
        }
        await sb.from("price_compare_products").update({
          tag_status: "completed", tag_error: null, tag_started_at: null, tags_done_at: new Date().toISOString(),
        }).eq("id", p.id);
        done++;
      } catch (e) {
        const msg = (e as Error)?.message ?? "unknown error";
        await sb.from("price_compare_products").update({
          tag_status: "failed", tag_error: String(msg).slice(0, 300), tag_started_at: new Date().toISOString(),
        }).eq("id", p.id);
        failed++;
      }
    }
    return { processed: done + failed, done, failed };
};

export const productActions: Record<string, Action> = {
  ai_tag_batch: tagBatch,
  ai_identify: async (raw, ctx) => {
    const d = z.object({ image: z.string().startsWith("data:image/").max(4_000_000) }).parse(raw);
    await needPage(ctx, "price-compare");
    const j = parseJson(await aiText(ctx, {
      system: "You look at a photo of a grocery / supermarket product (Saudi Arabia). Read the package. " +
        'Answer ONLY JSON: {"brand":"brand in English or null","name":"short product name in English as printed, e.g. Banana Milk","size":"size as printed e.g. 125ml, 1.5L, 400g or null","barcode":"digits if a barcode number is clearly readable, else null"}',
      user: "What product is this?", image: d.image, maxTokens: 200, feature: "Photo search",
    }));
    const clean = (v: any) => (typeof v === "string" && v.trim() && v.trim().toLowerCase() !== "null" ? v.trim().slice(0, 80) : null);
    return { brand: clean(j.brand), name: clean(j.name), size: clean(j.size), barcode: clean(j.barcode)?.replace(/\D/g, "") || null };
  },
};
