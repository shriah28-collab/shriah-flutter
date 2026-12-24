// Run: SUPABASE_URL=http://x.test SUPABASE_SERVICE_ROLE_KEY=x ANTHROPIC_API_KEY=x deno test -A supabase/functions/flutter-ai/
import { deepStrictEqual as assertEquals, rejects as assertRejects } from "node:assert/strict";
import { askActions, sumRows, TABLES } from "./ask.ts";
import { pagesFor } from "./core.ts";
import { publicUrl } from "./images.ts";

const cashier = { roles: ["cashier"], grants: ["ai-insights"] };

Deno.test("pages follow the role, or only the assigned permissions", () => {
  assertEquals(pagesFor({ roles: ["admin"] }, {}).admin, true);
  const c = pagesFor(cashier, { controlled: false }).pages;
  assertEquals([c.has("shop"), c.has("store-admin")], [true, false]);
  const r = pagesFor({ roles: ["staff"] }, { controlled: true, assignments: [{ keys: ["shop.view", "price_compare.view"], shop_scope: "hide" }] }).pages;
  assertEquals([...r], ["price-compare"]);
});

Deno.test("money is added up in halalas", () => {
  assertEquals(sumRows(TABLES.shop_entries, [{ pos_sale: 0.1 }, { pos_sale: 0.2 }], ["pos_sale"]), [{ key: "all", rows: 2, pos_sale: 0.3 }]);
  assertEquals(sumRows(TABLES.pt_entries, [{ gross_halalas: 11500, entry_date: "2026-12-01" }], ["gross_halalas"], "month"), [{ key: "2026-12", rows: 1, gross_sar: 115 }]);
  assertEquals(sumRows(TABLES.sales_returns, [{ return_value: 5, created_at: "2026-12-23T22:30:00Z" }], ["return_value"], "day")[0].key, "2026-12-24");
});

Deno.test("only public picture addresses", () => {
  assertEquals(["https://a.com/x.jpg", "http://127.0.0.1/", "http://169.254.169.254/", "http://localhost/", "http://[::1]/", "https://a.com:8080/", "file:///etc/passwd"].map(publicUrl), [true, false, false, false, false, false, false]);
});

/** A stand-in for the database: remembers which tables were read. */
function fakeDb(basics: any, read: string[]) {
  const q = (rows: any[]): any => new Proxy({}, { get: (_t, k) => (k === "then" ? (ok: any) => ok({ data: rows, error: null, count: rows.length }) : k === "maybeSingle" ? () => ({ data: null }) : () => q(rows)) });
  return {
    rpc: (n: string) => Promise.resolve({ data: n === "my_access_basics" ? basics : { controlled: false }, error: null }),
    from: (t: string) => { read.push(t); return q(t === "shops" ? [{ id: "s1", name: "Azzouz" }] : t === "shop_entries" ? [{ id: "1", pos_sale: 100.5 }, { id: "2", pos_sale: 50 }] : []); },
  };
}
async function askWith(calls: any[], basics: any) {
  const read: string[] = [], sent: any[] = [], real = globalThis.fetch;
  let i = 0;
  globalThis.fetch = ((_u: any, o: any) => {
    sent.push(JSON.parse(o.body));
    const c = calls[i++];
    return Promise.resolve(Response.json(c ? { stop_reason: "tool_use", content: [{ type: "tool_use", id: "t" + i, ...c }] } : { stop_reason: "end_turn", content: [{ type: "text", text: "ok" }] }));
  }) as any;
  try {
    const supabase = fakeDb(basics, read), out: any = await askActions.ai_ask({ question: "q" }, { supabase, admin: fakeDb(basics, []), userId: "u" });
    return { out, read, results: sent.at(-1).messages.at(-1).content, sent };
  } finally { globalThis.fetch = real; }
}

Deno.test("totals reach Claude added up", async () => {
  const r = await askWith([{ name: "totals", input: { table: "shop_entries", sum: ["pos_sale"], filters: [{ column: "txn_date", op: "eq", value: "2026-12-24" }] } }], cashier);
  assertEquals(JSON.parse(r.results[0].content).total, { rows: 2, pos_sale: 150.5 });
});

Deno.test("a cashier gets nothing from wholesale, and no made-up table or column", async () => {
  for (const input of [{ table: "shop_sales" }, { table: "erp_user_credentials" }, { table: "constructor" }, { table: "shop_entries", columns: ["created_by"] }]) {
    const r = await askWith([{ name: "find_rows", input }], cashier);
    assertEquals(r.results[0].is_error, true);
    assertEquals(r.read.includes("shop_sales") || r.read.includes("erp_user_credentials"), false);
  }
  const dues = await askWith([{ name: "customer_dues", input: {} }], cashier);
  assertEquals(dues.results[0].is_error, true);
});

Deno.test("salaries are for admins", async () => {
  const x = { name: "totals", input: { table: "employees", sum: ["monthly_salary"] } };
  assertEquals((await askWith([x], { roles: ["manager"] })).results[0].is_error, true);
  assertEquals((await askWith([x], { roles: ["admin"] })).results[0].is_error, undefined);
});

Deno.test("an entry is only proposed", async () => {
  const r = await askWith([{ name: "propose_entry", input: { type: "expense", amount: 100, shop_id: "s1", note: "fuel" } }], cashier);
  assertEquals([r.out.entry.shop, r.out.entry.amount, r.out.entry.type], ["Azzouz", 100, "expense"]);
});

Deno.test("without the ShRiAh AI permission nobody can ask", async () => {
  await assertRejects(() => askWith([], { roles: ["sales_delivery"], grants: ["ai-insights"] }), /sales delivery/);
  await assertRejects(() => askWith([], { roles: ["cashier"] }), /permission/);
});
