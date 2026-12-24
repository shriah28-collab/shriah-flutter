-- ARC-01, PERF-02, MON-03, 04, 11, 13, 14, 15, 17: totals are added up once, in the database, with the caller's own permissions. Safe to run twice.
begin;

-- What the wholesale business is worth: stock + what customers owe − advances we owe them.
create or replace function public.wholesale_totals() returns jsonb language sql stable security invoker set search_path to 'public' as $$
  with bal as (
    select c, sum(v) v from (
      select id c, coalesce(opening_due, 0) v from pos_customers where coalesce(is_active, true) and not coalesce(is_deleted, false)
      union all select customer_id, coalesce(due_amount, 0) from shop_sales where not coalesce(is_deleted, false) and coalesce(status, '') <> 'cancelled'
      union all select customer_id, -(amount - coalesce(allocated_amount, 0)) from pos_payments where kind = 'payment_in') x group by c)
  select jsonb_build_object(
    'stock', (select round(coalesce(sum(greatest(0, coalesce(stock, 0)) * greatest(0, coalesce(purchase_price, 0))), 0), 2) from shop_products_safe where not coalesce(is_deleted, false)),
    'receivable', (select round(coalesce(sum(greatest(0, v)), 0), 2) from bal), 'customer_advance', (select round(coalesce(sum(greatest(0, -v)), 0), 2) from bal),
    'opening_due', (select round(coalesce(sum(opening_due), 0), 2) from pos_customers where coalesce(is_active, true) and not coalesce(is_deleted, false)),
    'sales_due', (select round(coalesce(sum(due_amount), 0), 2) from shop_sales where not coalesce(is_deleted, false) and coalesce(status, '') <> 'cancelled'),
    'paid_in', (select round(coalesce(sum(amount - coalesce(allocated_amount, 0)), 0), 2) from pos_payments where kind = 'payment_in'),
    'expenses', (select round(coalesce(sum(amount), 0), 2) from wholesale_expenses where not coalesce(is_deleted, false)))
$$;

-- Wholesale profit, one row per day. Revenue is what the customer was charged (after discount, free pieces not counted).
-- Cost of a line: the first-in-first-out cost of that sale, else the cost saved with the line, else today's purchase price,
-- else the sale price (an unknown cost never shows as profit). Goods that came back are taken off on the day they came back.
create or replace function public.wholesale_profit_days(_from date, _to date) returns table (day date, revenue numeric, cost numeric, qty numeric) language sql stable security invoker set search_path to 'public' as $$
  with s as (select id, txn_date, total, items from shop_sales where not coalesce(is_deleted, false) and coalesce(status, '') <> 'cancelled'),
  l as (
    select s.id, s.txn_date, coalesce(nullif(i.x->>'product_id', ''), i.x->>'name') k, coalesce((i.x->>'qty')::numeric, 0) q,
      coalesce(nullif(f.fifo_cost, 0), nullif((i.x->>'cost')::numeric, 0) * (i.x->>'qty')::numeric, nullif(p.purchase_price, 0) * (i.x->>'qty')::numeric, (i.x->>'price')::numeric * (i.x->>'qty')::numeric, 0) c
    from s cross join lateral jsonb_array_elements(case when jsonb_typeof(s.items) = 'array' then s.items else '[]' end) with ordinality i(x, n)
    left join sale_line_costs f on f.sale_table = 'shop_sales' and f.sale_id = s.id and f.line_key = i.n::text || ':' || coalesce(nullif(i.x->>'product_id', ''), i.x->>'name', '')
    left join shop_products_safe p on p.id::text = nullif(i.x->>'product_id', '')
    where s.txn_date <= _to),
  unit as (select id, k, sum(c) / nullif(sum(q), 0) u from l group by 1, 2),
  z as (
    select txn_date d, coalesce(total, 0) r, 0::numeric c, 0::numeric q from s where txn_date between _from and _to
    union all select txn_date, 0, c, q from l where txn_date between _from and _to
    union all select (timezone('Asia/Riyadh', r.created_at))::date, -coalesce(i.line_value, 0), -coalesce(unit.u, 0) * i.qty, -i.qty
      from sales_returns r join sales_return_items i on i.return_id = r.id join s on s.id = r.sale_id left join unit on unit.id = r.sale_id and unit.k = coalesce(i.product_id::text, i.name)
      where (timezone('Asia/Riyadh', r.created_at))::date between _from and _to)
  select d, round(sum(r), 2), round(sum(c), 2), sum(q) from z group by d order by d
$$;

-- Shop entries added up per shop. No dates = everything.
create or replace function public.shop_entry_sums(_from date default null, _to date default null) returns table (shop_id uuid, pos_sale numeric, cash_sale numeric, bank_sale numeric, credit_sale numeric, due_receivable numeric,
  purchase_amount numeric, expense_amount numeric, withdraw_amount numeric, difference numeric, simple_in numeric, simple_out numeric, entries bigint) language sql stable security invoker set search_path to 'public' as $$
  select e.shop_id, coalesce(sum(e.pos_sale), 0), coalesce(sum(e.cash_sale), 0), coalesce(sum(e.bank_sale), 0), coalesce(sum(e.credit_sale), 0), coalesce(sum(e.due_receivable), 0), coalesce(sum(e.purchase_amount), 0),
    coalesce(sum(e.expense_amount), 0), coalesce(sum(e.withdraw_amount), 0), coalesce(sum(e.difference), 0), coalesce(sum(e.cash_sale) filter (where e.entry_type = 'sale'), 0), coalesce(sum(e.expense_amount) filter (where e.entry_type = 'expense'), 0), count(*)
  from shop_entries e where not coalesce(e.is_deleted, false) and (_from is null or e.txn_date >= _from) and (_to is null or e.txn_date <= _to) group by e.shop_id
$$;

-- What each employee took and gave back. No dates = everything.
create or replace function public.employee_entry_sums(_from date default null, _to date default null) returns table (employee_id uuid, given numeric, received numeric, last_activity date, entries bigint) language sql stable security invoker set search_path to 'public' as $$
  select e.employee_id, coalesce(sum(e.amount) filter (where e.entry_type = 'given'), 0), coalesce(sum(e.amount) filter (where e.entry_type <> 'given'), 0), max(e.txn_date), count(*)
  from employee_entries e where not coalesce(e.is_deleted, false) and (_from is null or e.txn_date >= _from) and (_to is null or e.txn_date <= _to) group by e.employee_id
$$;

-- All customers' balances in one answer (same rule as pos_customer_balance).
create or replace function public.customer_balances() returns table (customer_id uuid, opening numeric, total_sales numeric, total_paid numeric, current_due numeric, oldest_due date) language sql stable security invoker set search_path to 'public' as $$
  with s as (select customer_id c, sum(total) t, sum(paid_amount) p, sum(due_amount) d, min(txn_date) filter (where due_amount > 0.005) o from shop_sales where not coalesce(is_deleted, false) and coalesce(status, '') <> 'cancelled' group by 1),
  p as (select pp.customer_id c, sum(pp.amount - coalesce(pp.allocated_amount, 0)) v from pos_payments pp where pp.kind = 'payment_in' and (pp.sale_id is null or not exists (select 1 from shop_sales x where x.id = pp.sale_id and coalesce(x.is_deleted, false))) group by 1)
  select k.id, coalesce(k.opening_due, 0), coalesce(s.t, 0), coalesce(s.p, 0) + coalesce(p.v, 0), coalesce(k.opening_due, 0) + coalesce(s.d, 0) - coalesce(p.v, 0), s.o
  from pos_customers k left join s on s.c = k.id left join p on p.c = k.id where not coalesce(k.is_deleted, false)
$$;
revoke all on function public.wholesale_totals(), public.wholesale_profit_days(date, date), public.shop_entry_sums(date, date), public.employee_entry_sums(date, date), public.customer_balances() from public, anon;
grant execute on function public.wholesale_totals(), public.wholesale_profit_days(date, date), public.shop_entry_sums(date, date), public.employee_entry_sums(date, date), public.customer_balances() to authenticated;
create index if not exists shop_entries_shop_date_live on public.shop_entries (shop_id, txn_date) where not coalesce(is_deleted, false);
create index if not exists employee_entries_emp_live on public.employee_entries (employee_id, txn_date) where not coalesce(is_deleted, false);

-- FUN-12: a settings page writes only what it changed, so two people can save at the same time.
create or replace function public.patch_app_settings(_column text, _patch jsonb) returns jsonb language plpgsql security invoker set search_path to 'public' as $$
declare out jsonb;
begin
  if not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'app_settings' and column_name = _column and data_type = 'jsonb') then raise exception 'Unknown setting'; end if;
  if jsonb_typeof(_patch) <> 'object' then raise exception 'Nothing to save'; end if;
  execute format('update app_settings set %1$I = jsonb_strip_nulls(coalesce(%1$I, ''{}'') || $1) where id = 1 returning %1$I', _column) into out using _patch;
  if out is null then raise exception 'You cannot change this setting' using errcode = '42501'; end if;
  return out;
end $$;
revoke all on function public.patch_app_settings(text, jsonb) from public, anon;
grant execute on function public.patch_app_settings(text, jsonb) to authenticated;

-- FUN-16: a role's permissions and a person's shops change in one step or not at all.
create or replace function public.set_role_permissions(_role uuid, _keys text[]) returns void language plpgsql security invoker set search_path to 'public' as $$
begin
  if not rba_can_manage() then raise exception 'Only administrators can change roles' using errcode = '42501'; end if;
  delete from rba_role_permissions where role_id = _role and permission_key <> all (coalesce(_keys, '{}'));
  insert into rba_role_permissions (role_id, permission_key) select _role, k from unnest(coalesce(_keys, '{}')) k where not exists (select 1 from rba_role_permissions p where p.role_id = _role and p.permission_key = k);
end $$;
create or replace function public.set_role_scope(_user_role uuid, _shops uuid[], _cashiers uuid[]) returns void language plpgsql security invoker set search_path to 'public' as $$
begin
  if not rba_can_manage() then raise exception 'Only administrators can change roles' using errcode = '42501'; end if;
  delete from rba_role_shop_scope where user_role_id = _user_role;
  delete from rba_role_cashier_scope where user_role_id = _user_role;
  insert into rba_role_shop_scope (user_role_id, shop_id) select _user_role, x from unnest(coalesce(_shops, '{}')) x;
  insert into rba_role_cashier_scope (user_role_id, cashier_id) select _user_role, x from unnest(coalesce(_cashiers, '{}')) x;
end $$;
create or replace function public.set_category_order(_ids uuid[]) returns void language sql security invoker set search_path to 'public' as $$
  update shop_categories c set sort_order = x.n from unnest(_ids) with ordinality x(id, n) where c.id = x.id and c.sort_order is distinct from x.n
$$;
revoke all on function public.set_role_permissions(uuid, text[]), public.set_role_scope(uuid, uuid[], uuid[]), public.set_category_order(uuid[]) from public, anon;
grant execute on function public.set_role_permissions(uuid, text[]), public.set_role_scope(uuid, uuid[], uuid[]), public.set_category_order(uuid[]) to authenticated;
commit;
