// Checks for values read from an invoice (QR or AI) before they go into a form.
// Shared by the phone (scan button) and the server (AI answer).

/** Saudi VAT number: 15 digits, starts and ends with 3. */
export function validVat(v: unknown): string | null {
  const d = String(v ?? "").replace(/\D/g, "");
  return /^3\d{13}3$/.test(d) ? d : null;
}

/** Today in Saudi time (UTC+3) as YYYY-MM-DD. */
export function riyadhTodayStr(now = new Date()): string {
  return new Date(now.getTime() + 3 * 3600e3).toISOString().slice(0, 10);
}

/** A real calendar date, not in the future (Saudi time) and not older than 2 years. */
export function validInvoiceDate(v: unknown, today = riyadhTodayStr()): string | null {
  const m = String(v ?? "").match(/(\d{4})-(\d{2})-(\d{2})/);
  if (!m) return null;
  const [y, mo, d] = [Number(m[1]), Number(m[2]), Number(m[3])];
  const dt = new Date(Date.UTC(y, mo - 1, d));
  if (dt.getUTCFullYear() !== y || dt.getUTCMonth() !== mo - 1 || dt.getUTCDate() !== d) return null; // e.g. 2026-13-45
  const s = `${m[1]}-${m[2]}-${m[3]}`;
  const ty = Number(today.slice(0, 4));
  const oldest = `${ty - 2}${today.slice(4)}`;
  return s > today || s < oldest ? null : s;
}

/** Money amount ≥ 0 (0 is a real value, e.g. zero VAT); null when missing or unreadable. */
export function amount(v: unknown): number | null {
  if (v === null || v === undefined || v === "") return null;
  const n = typeof v === "number" ? v : Number(String(v).replace(/[^\d.-]/g, ""));
  return Number.isFinite(n) && n >= 0 ? Math.round(n * 100) / 100 : null;
}

export type VatKind = "standard" | "zero" | "mismatch" | "unknown";

/** What the VAT on the invoice says: 15 % (standard), 0 (zero-rated / exempt), or something that does not add up. */
export function vatKind(total: number | null, vat: number | null): VatKind {
  if (total == null || total <= 0 || vat == null) return "unknown";
  if (vat === 0) return "zero";
  const expected = Math.round((total * 15 / 115) * 100) / 100;
  return Math.abs(vat - expected) <= Math.max(1, total * 0.005) ? "standard" : "mismatch";
}

/** Before tax + VAT must equal the total (1 SAR allowed for rounding). Returns a warning or null. */
export function totalsWarning(total: number | null, before: number | null, vat: number | null): string | null {
  if (total == null || before == null || vat == null) return null;
  return Math.abs(before + vat - total) > 1 ? `Amounts do not add up: ${before.toFixed(2)} + VAT ${vat.toFixed(2)} ≠ ${total.toFixed(2)} — check the total` : null;
}

const INV_LABEL = /invoice|\binv\b|\binv\.|bill\s*no|فاتور/i;
const NOT_INV_LABEL = /customer|client|account|a\/c|mobile|phone|\btel\b|fax|order|delivery|\bpo\b|salesman|sales\s*rep|cashier|عميل|حساب|جوال|هاتف|تليفون|طلب|توصيل|مندوب|كاشير|بائع/i;
/**
 * Invoice number checks: the label printed next to it must say invoice number,
 * and the value must not look like a phone, VAT or other number we already know.
 * Returns the cleaned number, or null with the reason.
 */
export function checkInvoiceNo(value: unknown, label: unknown, avoid: string[] = []): { no: string | null; why: string | null } {
  const v = String(value ?? "").trim().replace(/^#\s*/, "").replace(/\s+/g, " ");
  if (!v || v.toLowerCase() === "null") return { no: null, why: "missing invoice_no" };
  const l = String(label ?? "").trim();
  if (!l || l.toLowerCase() === "null") return { no: null, why: "no label" };
  if (!INV_LABEL.test(l) || NOT_INV_LABEL.test(l)) return { no: null, why: `label "${l.slice(0, 40)}"` };
  if (v.length > 30 || !/\d/.test(v)) return { no: null, why: `bad value "${v.slice(0, 30)}"` };
  const d = v.replace(/\D/g, "");
  const mostlyDigits = d.length >= v.replace(/[\s\-/]/g, "").length - 1;
  if (mostlyDigits && /^(00966|966|0)?5\d{8}$/.test(d)) return { no: null, why: "looks like a mobile number" };
  if (mostlyDigits && /^3\d{13}3$/.test(d)) return { no: null, why: "looks like a VAT number" };
  if (avoid.some((a) => { const x = String(a ?? "").replace(/\D/g, ""); return x.length >= 6 && x === d; })) return { no: null, why: "same as a known number (VAT/CR)" };
  return { no: v, why: null };
}
