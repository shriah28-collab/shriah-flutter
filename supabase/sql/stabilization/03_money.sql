-- MON-05, 06, 07, 08, 10, 13, 26, 27, 29, 30, SEC-15. Safe to run twice.
begin;

-- MON-05: a bill's due is always total − paid − goods that came back.
alter table public.shop_sales add column if not exists returned_amount numeric not null default 0;
update public.shop_sales s set returned_amount = r.cut from (select sale_id, sum(greatest(0, return_value - refund_amount)) cut from public.sales_returns group by 1) r where r.sale_id = s.id and r.cut > 0 and s.returned_amount = 0;

create or replace function public.pos_allocation_sale_guard() returns trigger language plpgsql security definer set search_path to 'public' as $$
declare allocated numeric; ret numeric; bad text;
begin
  select coalesce(sum(amount), 0) into allocated from pos_payment_allocations where sale_id = old.id and reversed_at is null;
  select coalesce(sum(return_value - refund_amount), 0) into ret from sales_returns where sale_id = old.id;
  if allocated > 0 then
    if tg_op = 'DELETE' then raise exception 'Reverse advance allocations before deleting this invoice.' using errcode = '23514'; end if;
    if new.customer_id is distinct from old.customer_id or coalesce(new.is_deleted, false) or new.status = 'cancelled' then raise exception 'Reverse advance allocations before deleting, cancelling or moving this invoice.' using errcode = '23514'; end if;
    if coalesce(new.paid_amount, 0) < allocated or coalesce(new.total, 0) < coalesce(new.paid_amount, 0) then raise exception 'Invoice payment must cover its advance allocations and cannot exceed invoice total.' using errcode = '23514'; end if;
  end if;
  if exists (select 1 from sales_returns where sale_id = old.id) then
    -- MON-26, MON-27: returned goods are already back in stock, so the sale can neither vanish nor shrink below them.
    if tg_op = 'DELETE' then raise exception 'This sale has a return, so it cannot be deleted.' using errcode = '23514'; end if;
    if (coalesce(new.is_deleted, false) and not coalesce(old.is_deleted, false)) or (new.status = 'cancelled' and old.status is distinct from 'cancelled') then raise exception 'This sale has a return, so it cannot be deleted or cancelled.' using errcode = '23514'; end if;
    if new.items is distinct from old.items then
      select r.name into bad from (select coalesce(i.product_id::text, i.name) k, max(i.name) name, sum(i.qty) q from sales_return_items i join sales_returns sr on sr.id = i.return_id where sr.sale_id = old.id group by 1) r
        left join (select coalesce(nullif(x->>'product_id', ''), x->>'name') k, sum(coalesce((x->>'qty')::numeric, 0)) q from jsonb_array_elements(new.items) x group by 1) n on n.k = r.k where coalesce(n.q, 0) < r.q limit 1;
      if bad is not null then raise exception 'Quantity of % cannot be less than what was already returned.', bad using errcode = '23514'; end if;
    end if;
    new.returned_amount := ret;
  end if;
  if tg_op = 'DELETE' then return old; end if;
  if allocated > 0 or coalesce(new.returned_amount, 0) > 0 then new.due_amount := greatest(0, coalesce(new.total, 0) - coalesce(new.paid_amount, 0) - coalesce(new.returned_amount, 0)); end if;
  return new;
end $$;
do $$ declare s text; begin
  s := pg_get_functiondef('public.pos_allocate_advance(uuid,uuid,numeric,uuid,text)'::regprocedure);
  if position('returned_amount' in s) = 0 then
    if position('greatest(0,s.total-s.paid_amount)' in s) = 0 or position('greatest(0,total-coalesce(paid_amount,0)-_amount)' in s) = 0 then raise exception 'pos_allocate_advance changed, check by hand'; end if;
    execute replace(replace(s, 'greatest(0,s.total-s.paid_amount)', 'greatest(0,s.total-s.paid_amount-s.returned_amount)'), 'greatest(0,total-coalesce(paid_amount,0)-_amount)', 'greatest(0,total-coalesce(paid_amount,0)-returned_amount-_amount)');
  end if;
  s := pg_get_functiondef('public.pos_reverse_advance(uuid,text)'::regprocedure);
  if position('returned_amount' in s) = 0 then
    if position('greatest(0,total-paid_amount+a.amount)' in s) = 0 then raise exception 'pos_reverse_advance changed, check by hand'; end if;
    execute replace(s, 'greatest(0,total-paid_amount+a.amount)', 'greatest(0,total-paid_amount-returned_amount+a.amount)');
  end if;
end $$;

-- MON-06: one customer balance, used everywhere.
create or replace function public.wh_customer_due(_customer uuid, _exclude_expense uuid default null) returns numeric language sql stable security definer set search_path to 'public' as $$
  select coalesce((select current_due from pos_customer_balance(_customer)), 0)
       + coalesce((select sum(amount - coalesce(allocated_amount, 0)) from pos_payments where customer_id = _customer and kind = 'payment_in' and _exclude_expense is not null and wh_expense_id = _exclude_expense), 0)
$$;

-- MON-13: what customers owe and what we owe them are two numbers.
do $do$ declare s text := pg_get_functiondef('public.wholesale_value_asof(date)'::regprocedure); a int; b int; begin
  if position('advance' in s) = 0 or position('customer_advance' in s) = 0 then
    a := position('SELECT coalesce(sum(opening_due),0) INTO opening' in s); b := position('RETURN jsonb_build_object(''current_stock''' in s);
    if a = 0 or b = 0 then raise exception 'wholesale_value_asof changed, check by hand'; end if;
    s := left(s, a - 1) || $q$WITH o AS (SELECT id c, coalesce(opening_due,0) v FROM public.pos_customers WHERE coalesce(is_active,true) AND coalesce(is_deleted,false)=false),
    d AS (SELECT s.customer_id c, sum(s.due_amount
        + coalesce((SELECT sum(a.amount) FROM public.pos_payment_allocations a WHERE a.sale_id=s.id AND a.reversed_at IS NULL AND a.created_at >= cutoff),0)
        - coalesce((SELECT sum(a.amount) FROM public.pos_payment_allocations a WHERE a.sale_id=s.id AND a.reversed_at IS NOT NULL AND a.reversed_at >= cutoff AND a.created_at < cutoff),0)) v
      FROM public.shop_sales s WHERE coalesce(s.is_deleted,false)=false AND coalesce(s.status,'')<>'cancelled' AND s.txn_date <= _to GROUP BY 1),
    y AS (SELECT pp.customer_id c, -sum(greatest(0, pp.amount - coalesce((SELECT sum(a.amount) FROM public.pos_payment_allocations a WHERE a.payment_id=pp.id AND a.created_at < cutoff AND (a.reversed_at IS NULL OR a.reversed_at >= cutoff)),0))) v
      FROM public.pos_payments pp WHERE pp.kind='payment_in' AND pp.txn_date <= _to GROUP BY 1),
    bal AS (SELECT c, sum(v) v FROM (SELECT * FROM o UNION ALL SELECT * FROM d UNION ALL SELECT * FROM y) z GROUP BY c)
    SELECT coalesce(sum(greatest(0,v)),0), coalesce(sum(greatest(0,-v)),0) INTO dues, pays FROM bal;
  RETURN jsonb_build_object('current_stock', st, 'receivable', dues, 'customer_advance', pays, 'as_of', _to);
END $function$$q$;
    execute s;
  end if;
end $do$;

-- MON-05, MON-07, MON-27, SEC-15: returns.
alter table public.sales_returns add column if not exists request_id uuid;
create unique index if not exists sales_returns_request on public.sales_returns (request_id) where request_id is not null;
-- While a permitted return is being written, the sale, stock and credit it touches are part of that return.
do $$ declare s text := pg_get_functiondef('public.rba_gate_trg()'::regprocedure); i int := position(E'\nBEGIN\n' in s); begin
  if position('app.sale_return' in s) = 0 then
    if i = 0 then raise exception 'rba_gate_trg changed, check by hand'; end if;
    execute left(s, i) || E'BEGIN\n  IF current_setting(''app.sale_return'', true) = ''on'' THEN RETURN COALESCE(NEW, OLD); END IF;\n' || substr(s, i + 7);
  end if;
end $$;
drop function if exists public.process_sales_return(uuid, jsonb, text, text, text);
create or replace function public.process_sales_return(_sale_id uuid, _items jsonb, _refund_type text default 'due_reduction', _notes text default null, _reason text default null, _request uuid default null) returns uuid
language plpgsql security definer set search_path to 'public' as $$
declare s shop_sales; v_id uuid; today date := (timezone('Asia/Riyadh', now()))::date; no text; l record; lines jsonb := '[]'; q_total numeric := 0; gross numeric := 0; net numeric; prev_net numeric; prev_qty numeric; sold_qty numeric;
  factor numeric; due_cut numeric; refund numeric; cash boolean; run numeric := 0; i int := 0; n int; v numeric; why text; allowed boolean;
begin
  if auth.uid() is null then raise exception 'Not signed in' using errcode = '42501'; end if;
  if _request is not null then select id into v_id from sales_returns where request_id = _request; if found then return v_id; end if; end if;
  -- New rules decide for people who have roles (checked again by the table's own trigger); the old page list only for the rest.
  allowed := has_role(auth.uid(), 'admin') or has_role(auth.uid(), 'manager') or case when rba_controlled(auth.uid()) then rba_has(auth.uid(), 'wholesale.sale_return.create') or rba_has(auth.uid(), 'sales_return.create')
    else exists (select 1 from user_page_access where user_id = auth.uid() and page_key = 'sales-return') end;
  if not allowed then raise exception 'Not authorised to process returns' using errcode = '42501'; end if;
  select * into s from shop_sales where id = _sale_id for update;
  if not found then raise exception 'Sale not found'; end if;
  if s.is_deleted then raise exception 'Sale is deleted'; end if;
  if s.status = 'cancelled' then raise exception 'Sale is cancelled, nothing can be returned'; end if;
  if jsonb_typeof(_items) <> 'array' then raise exception 'Nothing to return'; end if;

  select coalesce(sum(return_value), 0), coalesce(sum(total_qty), 0) into prev_net, prev_qty from sales_returns where sale_id = _sale_id;
  select coalesce(sum(coalesce((x->>'qty')::numeric, 0)), 0) into sold_qty from jsonb_array_elements(s.items) x;
  -- One row per product, however many lines were sent.
  for l in
    with want as (select coalesce(nullif(x->>'product_id', ''), x->>'name') k, max(nullif(x->>'product_id', '')) pid, max(x->>'name') name, sum(coalesce((x->>'qty')::numeric, 0)) qty, max(nullif(trim(x->>'reason'), '')) reason from jsonb_array_elements(_items) x where coalesce((x->>'qty')::numeric, 0) > 0 group by 1),
    sold as (select coalesce(nullif(x->>'product_id', ''), x->>'name') k, sum(coalesce((x->>'qty')::numeric, 0)) qty, sum(coalesce((x->>'free_qty')::numeric, 0)) free,
        sum((coalesce((x->>'qty')::numeric, 0) - coalesce((x->>'free_qty')::numeric, 0)) * coalesce((x->>'price')::numeric, 0)) / nullif(sum(coalesce((x->>'qty')::numeric, 0) - coalesce((x->>'free_qty')::numeric, 0)), 0) price from jsonb_array_elements(s.items) x group by 1),
    back as (select coalesce(i.product_id::text, i.name) k, sum(i.qty) qty from sales_return_items i join sales_returns r on r.id = i.return_id where r.sale_id = _sale_id group by 1)
    select w.*, coalesce(sold.qty, 0) sold, coalesce(sold.free, 0) free, coalesce(sold.price, 0) price, coalesce(back.qty, 0) back from want w left join sold on sold.k = w.k left join back on back.k = w.k order by w.name
  loop
    if l.qty > l.sold - l.back then raise exception 'Return qty for % exceeds remaining (max %)', coalesce(l.name, l.k), l.sold - l.back; end if;
    -- Units that were paid for come back first; free units carry no money.
    v := least(l.qty, greatest(0, l.sold - l.free - l.back)) * l.price;
    lines := lines || jsonb_build_object('pid', l.pid, 'name', l.name, 'qty', l.qty, 'price', l.price, 'value', v, 'reason', l.reason);
    q_total := q_total + l.qty; gross := gross + v;
  end loop;
  n := jsonb_array_length(lines);
  if n = 0 then raise exception 'Nothing to return'; end if;

  -- The customer gets back his share of what he was really charged (discount and tax included), never more than the bill.
  factor := case when coalesce(s.subtotal, 0) > 0 then coalesce(s.total, 0) / s.subtotal else 1 end;
  net := case when prev_qty + q_total >= sold_qty then greatest(0, coalesce(s.total, 0) - prev_net) else least(round(gross * factor, 2), greatest(0, coalesce(s.total, 0) - prev_net)) end;
  due_cut := least(greatest(0, coalesce(s.due_amount, 0)), net);
  refund := net - due_cut;
  cash := _refund_type = 'cash' or s.customer_id is null; -- without a customer account there is nowhere to keep a credit
  select reason into why from (select x->>'reason' reason, sum((x->>'qty')::numeric) q from jsonb_array_elements(lines) x where x->>'reason' is not null group by 1 order by 2 desc limit 1) z;

  perform pg_advisory_xact_lock(hashtext('sales_returns_seq:' || to_char(today, 'YYYYMMDD')));
  select 'SR-' || to_char(today, 'YYYYMMDD') || '-' || lpad((coalesce(max((regexp_replace(return_number, '^SR-\d{8}-', ''))::int), 0) + 1)::text, 4, '0') into no from sales_returns where return_number like 'SR-' || to_char(today, 'YYYYMMDD') || '-%';
  insert into sales_returns (sale_id, invoice_number, customer_id, customer_name, customer_mobile, total_qty, return_value, refund_type, refund_amount, notes, created_by, return_number, reason, processed_by_name, request_id)
    values (_sale_id, s.invoice_number, s.customer_id, s.customer_name, s.customer_mobile, q_total, net, case when cash and refund > 0 then 'cash' else _refund_type end, refund, _notes, auth.uid(), no, coalesce(nullif(trim(_reason), ''), why),
      (select coalesce(full_name, email) from profiles where id = auth.uid()), _request) returning id into v_id;
  perform set_config('app.sale_return', 'on', true);
  for l in select * from jsonb_to_recordset(lines) as x(pid text, name text, qty numeric, price numeric, value numeric, reason text) loop
    i := i + 1;
    v := case when i = n then net - run when gross > 0 then round(net * l.value / gross, 2) else 0 end;
    run := run + v;
    insert into sales_return_items (return_id, product_id, name, qty, price, line_value, reason) values (v_id, l.pid::uuid, l.name, l.qty, l.price, v, l.reason);
    if l.pid is not null then update shop_products set stock = coalesce(stock, 0) + l.qty, updated_at = now() where id = l.pid::uuid; end if;
  end loop;
  update shop_sales set returned_amount = returned_amount + due_cut, due_amount = greatest(0, coalesce(due_amount, 0) - due_cut), status = case when prev_qty + q_total >= sold_qty then 'fully_returned' else 'partially_returned' end where id = _sale_id;
  if refund > 0 and cash then
    insert into transactions (type, amount, payment_method, notes, created_by, txn_date) values ('cash_out', refund, 'cash', 'Cash refund — Sales Return INV#' || s.invoice_number, auth.uid(), today);
  elsif refund > 0 then
    insert into pos_payments (customer_id, amount, kind, method, notes, created_by, txn_date) values (s.customer_id, refund, 'payment_in', 'return_credit', 'Sales Return credit for INV#' || s.invoice_number, auth.uid(), today);
  end if;
  perform set_config('app.sale_return', 'off', true);
  return v_id;
end $$;
revoke all on function public.process_sales_return(uuid, jsonb, text, text, text, uuid) from public, anon;
grant execute on function public.process_sales_return(uuid, jsonb, text, text, text, uuid) to authenticated;

-- MON-29: a credit limit is a limit. Administrators may go over it.
create or replace function public.guard_credit_limit() returns trigger language plpgsql security definer set search_path to 'public' as $$
declare lim numeric; bal numeric; add_due numeric;
begin
  if new.customer_id is null or coalesce(new.is_deleted, false) or new.status = 'cancelled' or auth.uid() is null or rba_can_manage() then return new; end if;
  add_due := coalesce(new.due_amount, 0) - case when tg_op = 'UPDATE' and old.customer_id is not distinct from new.customer_id and not coalesce(old.is_deleted, false) and old.status is distinct from 'cancelled' then coalesce(old.due_amount, 0) else 0 end;
  if add_due <= 0 then return new; end if;
  select coalesce(credit_limit, 0) into lim from pos_customers where id = new.customer_id;
  if coalesce(lim, 0) <= 0 then return new; end if;
  select current_due into bal from pos_customer_balance(new.customer_id);
  if coalesce(bal, 0) + add_due > lim + 0.005 then raise exception 'CREDIT_LIMIT: this customer already owes %, the limit is %.', round(coalesce(bal, 0), 2), round(lim, 2) using errcode = '23514'; end if;
  return new;
end $$;
revoke all on function public.guard_credit_limit() from public, anon, authenticated;
drop trigger if exists a3_credit_limit on public.shop_sales;
create trigger a3_credit_limit before insert or update of due_amount, customer_id, is_deleted, status on public.shop_sales for each row execute function public.guard_credit_limit();

-- MON-08, MON-10, MON-30: salary.
create table if not exists public.payroll_settings (id int primary key default 1 check (id = 1), expense_from date not null default '2027-01-01', updated_at timestamptz not null default now(), updated_by uuid);
insert into public.payroll_settings (id) values (1) on conflict do nothing;
alter table public.payroll_settings enable row level security;
revoke all on public.payroll_settings from public, anon, authenticated;
grant select on public.payroll_settings to authenticated;
drop policy if exists "admins read payroll settings" on public.payroll_settings;
create policy "admins read payroll settings" on public.payroll_settings for select to authenticated using (public.rba_can_manage());
alter table public.payslips add column if not exists expense_table text, add column if not exists expense_id uuid;

create or replace function public._employee_owes(_employee uuid) returns numeric language sql stable security definer set search_path to 'public' as $$
  select greatest(0, coalesce(sum(case when entry_type = 'given' then amount else -amount end), 0)) from employee_entries where employee_id = _employee and not is_deleted $$;
revoke all on function public._employee_owes(uuid) from public, anon, authenticated;
-- A deduction is never more than what the employee still owes, nor more than what he earned.
create or replace function public._check_payslip(p payslips) returns void language plpgsql stable security definer set search_path to 'public' as $$
declare owed numeric := _employee_owes(p.employee_id); earned numeric := p.net + p.advance_deduction;
begin
  if p.advance_deduction < 0 or p.penalty < 0 or p.overtime_amount < 0 or p.bonus < 0 or p.absent_days < 0 then raise exception '%: amounts cannot be negative', p.employee_name; end if;
  if p.advance_deduction > owed + 0.005 then raise exception '%: the deduction (%) is more than the advance still owed (%)', p.employee_name, round(p.advance_deduction, 2), round(owed, 2); end if;
  if p.net < -0.005 then raise exception '%: the deduction (%) is more than the salary earned (%). The rest stays as advance for next month.', p.employee_name, round(p.advance_deduction, 2), round(earned, 2); end if;
end $$;
revoke all on function public._check_payslip(payslips) from public, anon, authenticated;
do $$ declare s text; begin
  s := pg_get_functiondef('public.payroll_generate(date)'::regprocedure);
  if position('_employee_owes' in s) = 0 then
    if position('SELECT coalesce(sum(amount),0) INTO adv FROM employee_entries' in s) = 0 or position('AND entry_type = ''given'' AND txn_date >= m' in s) = 0 then raise exception 'payroll_generate changed, check by hand'; end if;
    s := replace(s, 'SELECT coalesce(sum(amount),0) INTO adv FROM employee_entries', 'SELECT coalesce(sum(case when entry_type = ''given'' then amount else -amount end),0) INTO adv FROM employee_entries');
    s := replace(s, 'AND entry_type = ''given'' AND txn_date >= m', 'AND txn_date >= m');
    execute replace(s, 'p := NULL;', 'adv := greatest(0, least(adv, _employee_owes(e.id), e.monthly_salary)); p := NULL;');
  end if;
  s := pg_get_functiondef('public.payroll_update(uuid,numeric,numeric,numeric,numeric,numeric,numeric,text)'::regprocedure);
  if position('_check_payslip' in s) = 0 then
    if position('p := public._payslip_calc(p);' in s) = 0 then raise exception 'payroll_update changed, check by hand'; end if;
    execute replace(s, 'p := public._payslip_calc(p);', 'p := public._payslip_calc(p); PERFORM public._check_payslip(p);');
  end if;
end $$;
create or replace function public.payroll_mark_paid(_ids uuid[], _method text default 'cash') returns integer language plpgsql security definer set search_path to 'public' as $$
declare p payslips; n int := 0; eid uuid; xid uuid; xt text; today date := (timezone('Asia/Riyadh', now()))::date; note text; earned numeric; from_day date;
begin
  if not has_role(auth.uid(), 'admin'::app_role) then raise exception 'Admin only'; end if;
  select expense_from into from_day from payroll_settings where id = 1;
  for p in select * from payslips where id = any(_ids) and status = 'pending' order by id for update loop
    perform _check_payslip(p);
    eid := null; xid := null; xt := null; earned := p.net + p.advance_deduction; note := 'Salary ' || to_char(p.month, 'Mon YYYY') || ' — ' || p.employee_name;
    if p.advance_deduction > 0 then
      insert into employee_entries (employee_id, entry_type, amount, txn_date, notes, created_by, kind) values (p.employee_id, 'received', p.advance_deduction, today, 'Salary deduction ' || to_char(p.month, 'Mon YYYY'), auth.uid(), 'cash') returning id into eid;
    end if;
    -- The whole salary earned is the cost. The advance kept back came out of the cash earlier, so with the entry above cash falls by exactly what is handed over.
    if earned > 0 and today >= coalesce(from_day, today) then
      if p.shop_id is not null and exists (select 1 from shops where id = p.shop_id and not coalesce(is_deleted, false)) then
        insert into shop_entries (shop_id, entry_type, expense_amount, txn_date, notes, created_by) values (p.shop_id, 'expense', earned, today, note, auth.uid()) returning id into xid; xt := 'shop_entries';
      else
        insert into company_transactions (txn_date, txn_type, category, amount, notes, created_by) values (today, 'expense', 'Salary', earned, note, auth.uid()) returning id into xid; xt := 'company_transactions';
      end if;
    end if;
    update payslips set status = 'paid', paid_at = now(), paid_by = auth.uid(), pay_method = coalesce(_method, 'cash'), wallet_entry_id = eid, advance_due_after = _employee_owes(p.employee_id), expense_table = xt, expense_id = xid where id = p.id;
    n := n + 1;
  end loop;
  return n;
end $$;
create or replace function public.payroll_undo_paid(_id uuid) returns void language plpgsql security definer set search_path to 'public' as $$
declare p payslips;
begin
  if not has_role(auth.uid(), 'admin'::app_role) then raise exception 'Admin only'; end if;
  select * into p from payslips where id = _id and status = 'paid' for update;
  if not found then raise exception 'Not paid'; end if;
  if p.wallet_entry_id is not null then update employee_entries set is_deleted = true, deleted_at = now(), deleted_by = auth.uid() where id = p.wallet_entry_id; end if;
  if p.expense_table = 'shop_entries' then update shop_entries set is_deleted = true, deleted_at = now(), deleted_by = auth.uid() where id = p.expense_id;
  elsif p.expense_table = 'company_transactions' then update company_transactions set is_deleted = true, deleted_at = now(), deleted_by = auth.uid() where id = p.expense_id; end if;
  update payslips set status = 'pending', paid_at = null, paid_by = null, pay_method = null, wallet_entry_id = null, advance_due_after = null, expense_table = null, expense_id = null where id = _id;
end $$;
do $$ declare s text := pg_get_functiondef('public.sync_employee_to_transactions()'::regprocedure); begin
  if position('(kept from salary)' in s) = 0 then
    if position(''' (Received)''' in s) = 0 then raise exception 'sync_employee_to_transactions changed, check by hand'; end if;
    execute replace(s, ''' (Received)''', 'case when NEW.notes like ''Salary deduction%'' then '' (kept from salary)'' else '' (Received)'' end');
  end if;
end $$;
commit;
