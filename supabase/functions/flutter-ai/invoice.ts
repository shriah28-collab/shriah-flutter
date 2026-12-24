// Reading supplier invoices with Claude (web ai.functions.ts: aiScanInvoiceItems, aiScanMemo, aiDraftInvoiceRules).
// The prompts are the web app's, word for word. Nothing is saved here; the app shows every value for checking.
import { z } from "npm:zod@3";
import type { Action, Ctx } from "./index.ts";
import { aiText, needPage, parseJson } from "./core.ts";
import { amount, checkInvoiceNo, validInvoiceDate, validVat } from "./checks.ts";

type Company = { k: string; n: string; a?: string; v?: string };
const photo = z.string().startsWith("data:image/").max(8_000_000);
const parseJsonLoose = parseJson;

const num = (v: unknown): number | null => {
  const n = typeof v === "number" ? v : Number(String(v ?? "").replace(/[^\d.-]/g, ""));
  return Number.isFinite(n) && n > 0 ? Math.round(n * 100) / 100 : null;
};
const digits = (v: unknown) => String(v ?? "").replace(/\D/g, "");
const coIndex = (v: unknown, len: number): number | null => {
  if (v === null || v === undefined || String(v).trim() === "") return null;
  const n = Number(v);
  return Number.isInteger(n) && n >= 0 && n < len ? n : null;
};
/** Reads the JSON answer; if it was cut off, pulls out the simple fields that are complete. */
function parseScan(t: string): any {
  try { return parseJsonLoose(t); } catch { /* cut-off answer */ }
  const o: any = {};
  for (const k of ["company", "vat_number", "invoice_no", "invoice_date"]) { const m = t.match(new RegExp(`"${k}"\\s*:\\s*"([^"]*)"`)); if (m) o[k] = m[1]; }
  for (const k of ["company_index", "total_before_tax", "vat_amount", "total_after_tax"]) { const m = t.match(new RegExp(`"${k}"\\s*:\\s*(-?[\\d.]+)`)); if (m) o[k] = Number(m[1]); }
  if (!Object.keys(o).length) throw new Error("AI returned an unreadable answer.");
  return o;
}
const txt = (v: unknown) => { const s = String(v ?? "").trim(); return s && s.toLowerCase() !== "null" ? s.slice(0, 200) : null; };

/** Complete item objects from an answer that was cut off mid-way (max tokens reached). */
function salvageItems(t: string): any[] {
  const at = t.indexOf('"items"');
  if (at < 0) return [];
  const out: any[] = [];
  let depth = 0, start = -1, inStr = false, esc = false;
  for (let i = t.indexOf("[", at) + 1; i > 0 && i < t.length; i++) {
    const ch = t[i];
    if (inStr) { if (esc) esc = false; else if (ch === "\\") esc = true; else if (ch === '"') inStr = false; continue; }
    if (ch === '"') { inStr = true; continue; }
    if (ch === "{") { if (depth === 0) start = i; depth++; }
    else if (ch === "}") { depth--; if (depth === 0 && start >= 0) { try { out.push(JSON.parse(t.slice(start, i + 1))); } catch { /* skip */ } start = -1; } }
    else if (ch === "]" && depth === 0) break;
  }
  return out;
}

function parseItems(t: string): any[] {
  let j: any;
  try { j = parseJsonLoose(t); } catch { j = { items: salvageItems(t) }; }
  const arr = Array.isArray(j?.items) ? j.items : null;
  if (!arr) return [];
  const out: any[] = [];
  for (const it of arr) {
    if (!it || typeof it !== "object") continue;
    const name = txt(it.name);
    if (!name || /^(total|sub-?total|vat|tax|discount|rounding|delivery|freight|payment|amount|cash|cheque|balance|advance|tender|net|gross)\b/i.test(name)) continue;
    out.push({ name, qty: num(it.qty), unit_price: num(it.unit_price) ?? num(it.unit_price_before_vat), line_total: num(it.line_total),
      unit: (() => { const u = String(it.unit ?? "").toLowerCase(); return /^(pc|pcs|piece|pieces|ea|each|unit|حبة|حبه)$/.test(u) ? "pc" as const : /^(ctn|carton|cartons|ctns|box|cs|case|كرتون)$/.test(u) ? "ctn" as const : null; })(),
      packing: (() => { const n = num(it.packing); return n && n >= 2 && n <= 500 ? Math.round(n) : null; })(),
      code: (() => { const c = txt(it.code); return c && c.replace(/\W/g, "").length >= 3 ? c.slice(0, 40) : null; })() });
  }
  return out;
}


async function companiesOf(ctx: Ctx): Promise<Company[]> {
  const { data, error } = await ctx.supabase.rpc("company_directory", { _q: null, _field: null });
  if (error) throw new Error("Company list could not load. Try again.");
  return (data ?? []).filter((c: any) => c.is_active).map((c: any) => ({ k: c.id, n: String(c.name ?? "").slice(0, 200), a: c.arabic_name || undefined, v: c.vat_number || undefined }));
}
async function rulesOf(ctx: Ctx, id?: string): Promise<{ k: string; text: string }[]> {
  let q = ctx.supabase.from("price_compare_invoice_rules").select("company_id,instructions").limit(200);
  if (id) q = q.eq("company_id", id);
  const { data } = await q;
  return (data ?? []).map((r: any) => ({ k: r.company_id, text: String(r.instructions).slice(0, 8000) }));
}
/** The owner's latest corrections on this company's invoices. */
async function examplesOf(ctx: Ctx, id: string): Promise<string[]> {
  const { data } = await ctx.supabase.from("price_compare_import_corrections").select("field,ai_value,final_value,line_text").eq("company_id", id).order("created_at", { ascending: false }).limit(12);
  return (data ?? []).map((c: any) => (c.field === "price"
    ? `Line "${c.line_text}": you read unit price ${c.ai_value}, correct was ${c.final_value}.`
    : `You read name "${c.ai_value}", printed name is "${c.final_value}".`).slice(0, 300));
}
function sellerOf(x: any) {
  if (!x || typeof x !== "object") return null;
  const pc = digits(x.postal_code);
  return { short_name: txt(x.short_name), name_en: txt(x.name_en), name_ar: txt(x.name_ar), cr_number: digits(x.cr_number) || null, city: txt(x.city), district: txt(x.district), street: txt(x.street), building_number: digits(x.building_number) || null, postal_code: pc.length === 5 ? pc : null, phone: txt(x.phone) };
}
const sumOf = (items: any[]) => items.reduce((s, it) => s + (it.unit_price ?? 0) * (it.qty ?? 1), 0);

async function readItems(ctx: Ctx, image: string, all: Company[], picked: Company | undefined, rules: { k: string; text: string }[], examples: string[]) {
    const data = { companies: picked ? [picked] : all.slice(0, 600), rules };
    const input = { examples };
    const list = data.companies.map((c, i) => `${i}|${c.n}${c.a ? ` / ${c.a}` : ""}${c.v ? ` | VAT ${c.v}` : ""}`).join("\n");
    const rulesBlock = data.rules.map((r) => {
      const i = data.companies.findIndex((c) => c.k === r.k);
      return i < 0 ? "" : `Company ${i} (${data.companies[i].n}${data.companies[i].v ? `, VAT ${data.companies[i].v}` : ""}) → ${r.text}`;
    }).filter(Boolean).join("\n").slice(0, 20_000);
    const system =
      "You read a photo of a supplier tax invoice / memo from Saudi Arabia (Arabic and/or English, amounts in SAR). The layout varies per company — read what is there, never assume positions. " +
      'Answer ONLY JSON, no text around it:\n' +
      '{"company":"seller name as printed","company_index":<number from COMPANIES or null>,"vat_number":"seller VAT no. (15 digits) or null",' +
      '"invoice_no":"value next to Invoice No / رقم الفاتورة (never a salesman name, phone, customer or paper serial) or null","invoice_date":"YYYY-MM-DD or null","total_after_tax":<number or null>,' +
      '"columns":["item-table column headers exactly as printed, left to right, English if both languages"],' +
      '"items":[<one object per REAL product line: {"name":"line as printed","qty":<number or null>,"unit_price":<VAT-inclusive price PER UNIT, follow the PRICE RULES, or null>,"code":"the supplier item code or barcode printed on this line (Item Code / Barcode / رقم الصنف) — NOT the line serial number 1,2,3… — or null","line_total":<the line\'s final printed amount after discount and VAT (e.g. Total Amount / Net / الإجمالي column) or null if the invoice has no such column>,"unit":"the unit that unit_price is for: the UOM / Unit printed on this line (e.g. CTN, PCS, BOX); if you divided by the packing to get a price per piece, write PCS; or null","packing":<pieces in one carton from a Packing / Pack / Pcs per Ctn column; if there is no such column, take it from the name: in 18*500ML or 500ML*18 the pack is 18 (the number that is not a size); or null>}>],' +
      '"seller":<same seller object as in COMPANIES style, null when company_index is set>}\n' +
      "Rules: the seller is the company that ISSUED the invoice (NOT the buyer, the buyer is ShRiAh / the shop). " +
      "IGNORE HANDWRITING: shop staff write on invoices — tick marks (✓, /, V, U/, 7 before a name), crossed-out lines, circles, handwritten dates or numbers, PAID/مدفوع stamps and signatures are NOT part of the invoice. Never put them in a name, quantity, price or date; read only the printed text (e.g. a line printed 'PEPSI-LIGHT ULBA' with a pen tick before it is 'PEPSI-LIGHT ULBA'). " +
      "items: only product/merchandise lines with a name and a price — skip discount, VAT, totals, delivery/fee, payment and blank lines; one object per line, keep duplicates if a line really repeats. " +
      "PRICE RULES — unit_price must be the VAT-INCLUSIVE price PER UNIT, i.e. what the buyer really pays for one unit after discount and after VAT. Work it out:\n" +
      "1. PER UNIT: divide by the line quantity (qty). Example: a line \"3 CS\" with a line net amount 82.48 → unit_price = 82.48/3 = 27.49, NOT 82.48.\n" +
      "2. DISCOUNT: if the invoice has a per-line Discount/Disc column, deduct it from the price first: (unit price − unit discount) × qty = net before VAT.\n" +
      "3. VAT: if the line shows a per-line VAT column or the invoice says VAT 15% is charged, multiply by 1.15: (price after discount) × 1.15 = VAT-inclusive. Example: price 26.09, discount 6.54 → (26.09−6.54)×1.15 = 22.43.\n" +
      "4. NET column: when the invoice already prints a per-line NET/tax-inclusive amount, use it directly: unit_price = Net ÷ qty (round to 2 decimals).\n" +
      "5. If only a single pre-VAT price is printed with no discount and no net column: unit_price = price × 1.15.\n" +
      "6. If a line prints BOTH pre-VAT and VAT-inclusive values, use the VAT-inclusive one. Never add VAT on top of an amount that is already VAT-inclusive.\n" +
      "Always round unit_price to 2 decimals. " +
      "Dates: convert Hijri to Gregorian, use the invoice issue date. Numbers: plain digits (convert Arabic-Indic digits ٠١٢٣٤٥٦٧٨٩), no commas. " +
      "company_index: pick the COMPANIES line that is the same seller (English or Arabic name, or same VAT number); null if none clearly matches. " +
      "Never guess: null for anything you cannot read. Keep it compact — no explanations.\n" +
      (rulesBlock ? "COMPANY RULES (owner-taught; numbers match the COMPANIES list; when the seller is one of these companies its rule takes priority over the generic PRICE RULES):\n" + rulesBlock + "\n" : "") +
      (input.examples?.length ? "PAST CORRECTIONS by the owner on this company's invoices — avoid repeating these mistakes:\n" + input.examples.join("\n") + "\n" : "") +
      "COMPANIES:\n" + (list || "(none)");
    const req = { system, image, maxTokens: 8000, feature: "Invoice bulk scan" };
    const text = await aiText(ctx, { ...req, user: "Read the invoice and list every product line." });
    let j: any;
    try { j = parseJsonLoose(text); } catch { j = { items: salvageItems(text) }; } // cut-off answer: keep the readable lines
    const vat = validVat(j?.vat_number) ?? "";
    let key: string | null = null;
    if (vat) key = data.companies.find((c) => digits(c.v) === vat)?.k ?? null;
    const idx = coIndex(j?.company_index, data.companies.length);
    if (!key && idx !== null) { const c = data.companies[idx]; if (!(vat.length === 15 && digits(c.v).length === 15 && digits(c.v) !== vat)) key = c.k; }
    if (picked) key = picked.k;
    let items = parseItems(text);
    if (!items.length) throw new Error("No product lines could be read from this invoice. Try a clearer photo, straight and in good light.");


    // The lines must add up to the invoice total (within 5 %). If not, ask once for a corrected reading.
    const total = num(j?.total_after_tax);
    const off = (l: any[]) => (total ? Math.abs(sumOf(l) - total) / total : 0);
    if (total && off(items) > 0.05) {
      try {
        const t2 = await aiText(ctx, { ...req, user: `Read the invoice again. Your previous lines summed to ${sumOf(items).toFixed(2)} but the invoice total is ${total.toFixed(2)} — at most one reading is wrong (a discount, VAT or quantity). Re-read carefully and return the CORRECTED JSON.` });
        const items2 = parseItems(t2);
        if (items2.length && off(items2) <= 0.05) items = items2;
      } catch { /* keep the first reading; the app shows the mismatch */ }
    }
    return {
      company_text: txt(j?.company), company_key: key, vat_number: vat || null, invoice_no: txt(j?.invoice_no), invoice_date: validInvoiceDate(txt(j?.invoice_date)), total_after_tax: total, items,
      seller: key ? null : sellerOf(j?.seller), by_rule: !!(key && data.rules.some((r) => r.k === key)),
      columns: Array.isArray(j?.columns) ? j.columns.map((c: any) => txt(c)).filter(Boolean).slice(0, 20) as string[] : [],
      totals_match: off(items) <= 0.05,
    };
}

/** Every product line of an invoice photo. When a taught company is recognised, it is read again with only that company's rules. */
const scanItems: Action = async (raw, ctx) => {
  const d = z.object({ image: photo, companyId: z.string().uuid().optional(), rule: z.string().max(8000).optional() }).parse(raw);
  await needPage(ctx, "price-compare");
  const all = await companiesOf(ctx);
  const focused = async (co: Company, rule?: string) =>
    readItems(ctx, d.image, all, co, rule ? [{ k: co.k, text: rule }] : await rulesOf(ctx, co.k), await examplesOf(ctx, co.k));
  if (d.companyId) {
    const co = all.find((c) => c.k === d.companyId);
    if (!co) throw new Error("Company not found — pick it again.");
    return await focused(co, d.rule);
  }
  const rules = await rulesOf(ctx);
  const first = await readItems(ctx, d.image, all, undefined, rules, []);
  const co = all.find((c) => c.k === first.company_key);
  if (!co || !rules.some((r) => r.k === co.k)) return first;
  try { return await focused(co); } catch (e) { console.error("focused read", (e as Error).message); return first; }
};

/** A sample invoice → the written rules of that company's layout (the owner checks and edits them). */
const draftRules: Action = async (raw, ctx) => {
    const data = z.object({ image: photo, company: z.string().min(1).max(200) }).parse(raw);
    await needPage(ctx, "price-compare");
    const system =
      "You study ONE supplier's tax-invoice sample and write an instruction sheet for a price-scanning bot. The shop owner reads and edits it, so WRITE THE SHEET IN SIMPLE BENGALI (বাংলা). " +
      "Keep column names, labels and units EXACTLY as printed (English/Arabic, e.g. 'U.Price', 'الإجمالي', 'CTN') inside the Bengali text. Use plain digits. Max 300 words, short numbered lines, no markdown.\n" +
      "Cover:\n" +
      "১. বিক্রেতা: printed company name and VAT number (15 digits).\n" +
      "২. কলাম: item-table columns left to right, one short Bengali phrase each (e.g. 'U.Price = VAT ছাড়া প্রতি ইউনিটের দাম').\n" +
      "৩. একক: is the price per carton (CTN), piece (PCS), tin etc. — say which column shows it.\n" +
      "৪. দামের হিসাব: exact arithmetic for the VAT-inclusive price per ONE unit the buyer pays, with ONE worked example from this sample (show the numbers). Say whether the line total already includes VAT and discount.\n" +
      "৫. কোথায় পাবে: invoice date label + format, invoice number label, grand-total label (Arabic text as printed).\n" +
      "৬. সতর্কতা: anything in this layout a bot could misread (stamps over numbers, multi-page, discount block at bottom, handwritten marks to ignore, etc.).\n" +
      "Never invent columns; say 'এই স্যাম্পলে নেই' when not visible. Do not copy full product names.\n" +
      'Answer ONLY JSON: {"rules":"<the Bengali sheet, lines separated by \\n>","seller_name":"as printed or null","vat_number":"15 digits or null","columns":["column headers exactly as printed, left to right"]}\n' +
      `The shop calls this seller "${data.company}".`;
    const out = await aiText(ctx, { system, user: "Draft the instruction sheet for this invoice layout.", image: data.image, maxTokens: 7000, tier: "smart", feature: "Invoice rules draft" });
    let j: any = null;
    try { j = parseJsonLoose(out); } catch { /* plain text answer */ }
    // Bengali is token-heavy: if the JSON was cut off, still keep the rules text (never the raw JSON).
    let rulesText: string | null = typeof j?.rules === "string" && j.rules.trim() ? j.rules : null; // not txt(): that cuts at 200 chars
    if (!rulesText) {
      const m = out.match(/"rules"\s*:\s*"([\s\S]*?)(?:"\s*,\s*"(?:seller_name|vat_number|columns)"|"\s*}\s*$|$)/);
      rulesText = m ? m[1] : out;
    }
    const text = rulesText.replace(/\\n/g, "\n").replace(/\\"/g, '"').replace(/^\s*\{?\s*"rules"\s*:\s*"/, "").trim().slice(0, 8000);
    return {
      text,
      fingerprint: { vat_number: validVat(j?.vat_number), seller_name: txt(j?.seller_name), columns: Array.isArray(j?.columns) ? j.columns.map((c: any) => txt(c)).filter(Boolean).slice(0, 20) : [] },
    };
};

/** Head of one supplier invoice (company, number, date, totals) for a Purchase Tax entry. */
const scanMemo: Action = async (raw, ctx) => {
    const d = z.object({ image: photo, product: z.string().max(200).optional() }).parse(raw);
    await needPage(ctx, "purchase-tax", "price-compare");
    const data = { companies: (await companiesOf(ctx)).slice(0, 600) };
    const list = data.companies.map((c, i) => `${i}|${c.n}${c.a ? ` / ${c.a}` : ""}${c.v ? ` | VAT ${c.v}` : ""}`).join("\n");
    const system =
      "You read a photo of a supplier memo / tax invoice from Saudi Arabia (Arabic and/or English, SAR). Answer ONLY JSON, no text around it:\n" +
      '{"company":"seller name as printed","company_index":<number from COMPANIES or null>,"vat_number":"seller VAT no. (15 digits) or null",' +
      '"invoice_no_label":"exact label printed next to the invoice number (e.g. Invoice No / رقم الفاتورة) or null","invoice_no":"value next to that label — never a phone/mobile, VAT, CR, customer, order, salesman/cashier code or the pre-printed paper serial; null if not sure","invoice_date":"YYYY-MM-DD or null","total_before_tax":<number or null>,"vat_amount":<number or null>,"total_after_tax":<number or null>,' +
      '"item":{"name":"line as printed","qty":<number or null>,"unit_price_before_vat":<number or null>,"unit_price_after_vat":<number or null>} or null,' +
      '"seller":{"short_name":"1-2 word brand","name_en":"English legal name","name_ar":"Arabic legal name","cr_number":"CR no.","city":"","district":"","street":"","building_number":"","postal_code":"5 digits","phone":""} or null}\n' +
      "Rules: the seller is the company that issued the memo, NOT the buyer (the buyer is ShRiAh / the shop). " +
      "company_index: pick the COMPANIES line that is the same seller (English or Arabic name, or same VAT number); null if none is clearly the same. " +
      "Dates: convert Hijri to Gregorian; use the invoice issue date. Numbers: plain digits (convert Arabic-Indic digits), no commas. " +
      "item: only when PRODUCT is given — the memo line for that product; null if it is not on the memo. " +
      "seller: ONLY when company_index is null, the seller details printed on the memo (null for any you cannot read); when company_index is set, seller is null. " +
      "Keep the answer short: one JSON object, no lists, no extra keys, no explanations. Never guess: use null for anything you cannot read.\nCOMPANIES:\n" + (list || "(none)");
    const j = parseScan(await aiText(ctx, { system, user: d.product ? `PRODUCT: ${d.product}` : "PRODUCT: (none)", image: d.image, maxTokens: 1500, feature: "Invoice scan" }));
    const vat = validVat(j?.vat_number) ?? "";
    let key: string | null = vat ? data.companies.find((c) => digits(c.v) === vat)?.k ?? null : null;
    const idx = coIndex(j?.company_index, data.companies.length);
    // A name match counts only if the VAT number on the invoice does not belong to a different company.
    if (!key && idx !== null) { const c = data.companies[idx]; if (!(vat.length === 15 && digits(c.v).length === 15 && digits(c.v) !== vat)) key = c.k; }
    return {
      company_text: txt(j?.company), company_key: key, vat_number: vat || null,
      invoice_no: checkInvoiceNo(j?.invoice_no, j?.invoice_no_label, [j?.vat_number, j?.seller?.cr_number]).no,
      invoice_date: validInvoiceDate(txt(j?.invoice_date)), total_before_tax: num(j?.total_before_tax), vat_amount: amount(j?.vat_amount), total_after_tax: num(j?.total_after_tax),
      seller: key ? null : sellerOf(j?.seller),
    };
};

export const invoiceActions: Record<string, Action> = { ai_scan_items: scanItems, ai_draft_rules: draftRules, ai_scan_memo: scanMemo };
