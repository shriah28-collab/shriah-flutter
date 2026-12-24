-- DAT-01, FUN-16, MON-01, MON-20, MON-21, MON-25, FUN-13, FUN-14, FUN-20, UX-04, REL-01, FUN-01, DAT-02. Safe to run twice.
begin;

-- DAT-01: deleting a login never deletes business records.
do $$ declare r record; begin
  for r in select * from (values ('price_compare_products','user_id','price_compare_products_user_id_fkey'),('price_compare_records','user_id','price_compare_records_user_id_fkey'),
      ('overview_entries','created_by','overview_entries_created_by_fkey'),('invoice_v3_templates','owner_id','invoice_v3_templates_owner_id_fkey')) v(t,c,k) loop
    execute format('alter table public.%I alter column %I drop not null', r.t, r.c);
    execute format('alter table public.%I drop constraint if exists %I', r.t, r.k);
    execute format('alter table public.%I add constraint %I foreign key (%I) references auth.users(id) on delete set null', r.t, r.k, r.c);
  end loop;
end $$;
alter table public.profiles add column if not exists deleted_at timestamptz;
create or replace function public.retire_user(_user uuid, _by uuid) returns void language plpgsql security definer set search_path to 'public' as $$
declare p profiles;
begin
  select * into p from profiles where id = _user for update;
  if not found then raise exception 'User not found'; end if;
  if _user = _by then raise exception 'You cannot delete your own account'; end if;
  insert into rba_audit_logs (actor_user_id, target_user_id, action_type, old_value)
    values (_by, _user, 'user_deleted', jsonb_build_object('full_name', p.full_name, 'username', p.username, 'email', p.email, 'mobile', p.mobile,
      'roles', (select coalesce(jsonb_agg(role), '[]') from user_roles where user_id = _user)));
  update employees set user_id = null where user_id = _user;
  delete from rba_user_roles where user_id = _user;
  delete from user_shop_access where user_id = _user;
  delete from user_page_access where user_id = _user;
  delete from entry_rules where user_id = _user;
  delete from erp_user_credentials where user_id = _user;
  delete from user_roles where user_id = _user;
  update profiles set is_disabled = true, deleted_at = now(), username = null, mobile = null, email = 'deleted-' || _user || '@users.local' where id = _user;
end $$;
create or replace function public.set_account_level(_user uuid, _level text) returns void language plpgsql security definer set search_path to 'public' as $$
begin
  if _level not in ('staff', 'manager', 'super_admin') then raise exception 'Invalid level'; end if;
  if _level <> 'super_admin' and exists (select 1 from user_roles where user_id = _user and role = 'super_admin')
     and (select count(*) from user_roles where role = 'super_admin') < 2 then raise exception 'The last Super Admin cannot be changed'; end if;
  delete from user_roles where user_id = _user and role in ('super_admin', 'admin', 'manager');
  if _level = 'super_admin' then insert into user_roles (user_id, role) values (_user, 'super_admin'), (_user, 'admin');
  elsif _level = 'manager' then insert into user_roles (user_id, role) values (_user, 'admin');
  else perform rba_assign_basic(_user); end if;
end $$;
revoke all on function public.retire_user(uuid, uuid), public.set_account_level(uuid, text) from public, anon, authenticated;
do $$ declare s text; begin
  if exists (select 1 from pg_roles where rolname = 'service_role') then grant execute on function public.retire_user(uuid, uuid), public.set_account_level(uuid, text) to service_role; end if;
  s := pg_get_functiondef('public.settings_security_users()'::regprocedure);
  if position('p.deleted_at is null' in s) = 0 then
    if position('left join public.profiles p on p.id = u.id' in s) = 0 then raise exception 'settings_security_users changed, check by hand'; end if;
    execute replace(s, 'left join public.profiles p on p.id = u.id', 'left join public.profiles p on p.id = u.id where p.deleted_at is null');
  end if;
end $$;

-- DAT-02: stock moves by a difference, never by writing an old number back. Runs with the caller's own permissions.
create or replace function public.adjust_product_stock(_product uuid, _delta numeric, _reason text default null) returns numeric
language plpgsql security invoker set search_path to 'public' as $$
declare s numeric;
begin
  if _delta is null or _delta = 0 then select stock into s from shop_products where id = _product; return s; end if;
  update shop_products set stock = coalesce(stock, 0) + _delta where id = _product returning stock into s;
  if not found then raise exception 'You cannot change the stock of this product' using errcode = '42501'; end if;
  return s;
end $$;
revoke all on function public.adjust_product_stock(uuid, numeric, text) from public, anon;
grant execute on function public.adjust_product_stock(uuid, numeric, text) to authenticated;

-- MON-01: End applies the count, so it must also say so.
do $$ declare s text := pg_get_functiondef('public.end_stock_count_session(uuid)'::regprocedure); a text := E'approved_at = now(),\n         diff_qty'; begin
  if position('stock_applied = true' in s) = 0 then
    if position(a in s) = 0 then raise exception 'end_stock_count_session changed, check by hand'; end if;
    execute replace(s, a, E'approved_at = now(),\n         stock_applied = true, stock_applied_at = now(), stock_applied_by = v_uid,\n         diff_qty');
  end if;
  s := pg_get_functiondef('public.reapply_stock_count(uuid)'::regprocedure);
  if position('already applied when the count was ended' in s) = 0 then
    if position('IF NOT public.user_can_access_shop(v_uid, v_shop)' in s) = 0 then raise exception 'reapply_stock_count changed, check by hand'; end if;
    execute replace(s, 'IF NOT public.user_can_access_shop(v_uid, v_shop)', E'IF EXISTS (SELECT 1 FROM public.stock_count_adjustments WHERE session_id = _session_id AND reason = ''Stock Count End'') THEN RAISE EXCEPTION ''Stock was already applied when the count was ended''; END IF;\n  IF NOT public.user_can_access_shop(v_uid, v_shop)');
  end if;
end $$;

-- MON-21, FUN-13: a closed month is closed everywhere; no entry is dated in the future.
-- Only a shop purchase may be for tomorrow: Daily Closing hands out the money for it the evening before.
-- Arguments: date column, then the columns that may not change in a closed month (empty = none may change).
create or replace function public.money_date_guard() returns trigger language plpgsql security definer set search_path to 'public' as $$
declare o jsonb := case when tg_op <> 'INSERT' then to_jsonb(old) end; n jsonb := case when tg_op <> 'DELETE' then to_jsonb(new) end;
  od date := nullif(o->>tg_argv[0], '')::date; nd date := nullif(n->>tg_argv[0], '')::date; c text; hit boolean := tg_op <> 'UPDATE';
begin
  if tg_op = 'UPDATE' then
    foreach c in array string_to_array(tg_argv[1], ',') loop if (o->c) is distinct from (n->c) then hit := true; end if; end loop;
    if od is distinct from nd then hit := true; end if;
    if not hit then return new; end if;
  end if;
  if od is not null and is_month_closed(od) then raise exception 'MONTH_CLOSED: % is inside a closed month (%). Reopen the month to make changes.', tg_table_name, to_char(od, 'YYYY-MM'); end if;
  if nd is not null and is_month_closed(nd) then raise exception 'MONTH_CLOSED: cannot save into a closed month (%).', to_char(nd, 'YYYY-MM'); end if;
  if nd is not null and nd is distinct from od and nd > (timezone('Asia/Riyadh', now()))::date + coalesce((tg_table_name = 'shop_entries' and n->>'entry_type' = 'purchase')::int, 0) then raise exception 'FUTURE_DATE: the date (%) is in the future.', nd; end if;
  return coalesce(new, old);
end $$;
revoke all on function public.money_date_guard() from public, anon, authenticated;
do $$ declare r record; begin
  for r in select * from (values
    ('shop_entries','txn_date','entry_type,shop_id,pos_sale,cash_sale,bank_sale,credit_sale,purchase_amount,withdraw_amount,expense_amount,due_receivable,is_deleted'),
    ('company_transactions','txn_date','txn_type,category,amount,is_deleted'),
    ('shop_sales','txn_date','customer_id,items,subtotal,discount,tax,total,is_deleted'),
    ('shop_purchases','txn_date','supplier_name,items,subtotal,tax,total,is_deleted'),
    ('pos_payments','txn_date','customer_id,amount,kind,method'),
    ('employee_entries','txn_date','employee_id,entry_type,amount,kind,is_deleted'),
    ('employee_expenses','txn_date','employee_id,amount,kind,is_deleted'),
    ('wholesale_expenses','expense_date','amount,category,is_deleted'),
    ('daily_closings','closing_date','cash_sale,withdraw,purchase,expense,expected_cash,counted_cash,is_deleted')) v(t,d,cols) loop
    execute format('drop trigger if exists a1_money_date on public.%I', r.t);
    execute format('create trigger a1_money_date before insert or update or delete on public.%I for each row execute function public.money_date_guard(%L, %L)', r.t, r.d, r.cols);
  end loop;
end $$;

-- MON-25: a month can be closed on its last day or later.
create or replace function public.guard_month_close() returns trigger language plpgsql set search_path to 'public' as $$
begin
  if new.status = 'closed' and (tg_op = 'INSERT' or old.status is distinct from 'closed')
     and (timezone('Asia/Riyadh', now()))::date < (date_trunc('month', new.month) + interval '1 month - 1 day')::date then
    raise exception 'This month is not over yet. It can be closed on its last day.';
  end if;
  return new;
end $$;
revoke all on function public.guard_month_close() from public, anon, authenticated;
drop trigger if exists a1_month_close on public.monthly_closings;
create trigger a1_month_close before insert or update on public.monthly_closings for each row execute function public.guard_month_close();

-- MON-20: numbers that can never be right are refused by the database too (old rows are left as they are).
do $$ declare r record; begin
  for r in select * from (values ('shop_products','price_not_negative','coalesce(price,0) >= 0 and coalesce(purchase_price,0) >= 0'),
    ('shop_sales','discount_in_range','coalesce(discount,0) >= 0 and coalesce(discount,0) <= coalesce(subtotal,0) + 0.01'),
    ('wholesale_expenses','amount_not_negative','amount >= 0'),('employee_entries','amount_not_negative','coalesce(amount,0) >= 0'),('company_transactions','amount_not_negative','coalesce(amount,0) >= 0')) v(t,k,x) loop
    if not exists (select 1 from pg_constraint where conname = r.t || '_' || r.k) then
      execute format('alter table public.%I add constraint %I check (%s) not valid', r.t, r.t || '_' || r.k, r.x);
    end if;
  end loop;
end $$;

-- FUN-14, FUN-20: hard deletes of prices and deliveries go through a recycle bin (works for the web app too).
create table if not exists public.deleted_records (
  id bigint generated by default as identity primary key, table_name text not null, record_id uuid not null, parent_id uuid, data jsonb not null,
  deleted_by uuid default auth.uid(), deleted_at timestamptz not null default now(), restored_at timestamptz, restored_by uuid);
create index if not exists deleted_records_open on public.deleted_records (table_name, deleted_at desc) where restored_at is null;
create index if not exists deleted_records_parent on public.deleted_records (parent_id);
alter table public.deleted_records enable row level security;
revoke all on public.deleted_records from public, anon, authenticated;
grant select on public.deleted_records to authenticated;
drop policy if exists "admins read deleted records" on public.deleted_records;
create policy "admins read deleted records" on public.deleted_records for select to authenticated using (public.rba_can_manage());
create or replace function public.keep_deleted_record() returns trigger language plpgsql security definer set search_path to 'public' as $$
begin
  insert into deleted_records (table_name, record_id, parent_id, data) values (tg_table_name, old.id, nullif(to_jsonb(old)->>coalesce(tg_argv[0], '-'), '')::uuid, to_jsonb(old));
  return old;
end $$;
revoke all on function public.keep_deleted_record() from public, anon, authenticated;
do $$ begin
  drop trigger if exists z_keep_deleted on public.price_compare_products; create trigger z_keep_deleted before delete on public.price_compare_products for each row execute function public.keep_deleted_record();
  drop trigger if exists z_keep_deleted on public.price_compare_records; create trigger z_keep_deleted before delete on public.price_compare_records for each row execute function public.keep_deleted_record('product_id');
  drop trigger if exists z_keep_deleted on public.shop_deliveries; create trigger z_keep_deleted before delete on public.shop_deliveries for each row execute function public.keep_deleted_record('shop_id');
end $$;
create or replace function public.restore_deleted_record(_id bigint) returns uuid language plpgsql security definer set search_path to 'public' as $$
declare d deleted_records; cols text; k record;
begin
  if not rba_can_manage() then raise exception 'Only administrators can restore' using errcode = '42501'; end if;
  select * into d from deleted_records where id = _id and restored_at is null for update;
  if not found then raise exception 'Nothing to restore'; end if;
  for k in select x.* from deleted_records x where x.id = _id or (d.table_name = 'price_compare_products' and x.table_name = 'price_compare_records' and x.parent_id = d.record_id and x.restored_at is null and x.deleted_at = d.deleted_at)
      order by (x.id = _id) desc loop
    select string_agg(quote_ident(attname), ',') into cols from pg_attribute where attrelid = ('public.' || quote_ident(k.table_name))::regclass and attnum > 0 and not attisdropped and attgenerated = '';
    execute format('insert into public.%I (%s) select %s from jsonb_populate_record(null::public.%I, $1) on conflict (id) do nothing', k.table_name, cols, cols, k.table_name) using k.data;
    update deleted_records set restored_at = now(), restored_by = auth.uid() where id = k.id;
  end loop;
  return d.record_id;
end $$;
revoke all on function public.restore_deleted_record(bigint) from public, anon;
grant execute on function public.restore_deleted_record(bigint) to authenticated;

-- REL-01: crashes reach the owner. No business data is stored, only the error and the screen.
create table if not exists public.app_errors (
  id bigint generated by default as identity primary key, at timestamptz not null default now(), user_id uuid default auth.uid(), build int, live boolean, device text,
  place text, message text not null check (length(message) <= 2000), stack text check (stack is null or length(stack) <= 8000), seen boolean not null default false);
create index if not exists app_errors_at on public.app_errors (at desc);
alter table public.app_errors enable row level security;
revoke all on public.app_errors from public, anon, authenticated;
grant select on public.app_errors to authenticated;
drop policy if exists "admins read app errors" on public.app_errors;
create policy "admins read app errors" on public.app_errors for select to authenticated using (public.rba_can_manage());
create or replace function public.report_app_error(_message text, _stack text default null, _place text default null, _build int default 0, _live boolean default false, _device text default null) returns void
language plpgsql security definer set search_path to 'public' as $$
begin
  if auth.uid() is null or coalesce(trim(_message), '') = '' then return; end if;
  if (select count(*) from app_errors where user_id = auth.uid() and at > now() - interval '1 hour') >= 30 then return; end if;
  delete from app_errors where at < now() - interval '90 days';
  insert into app_errors (message, stack, place, build, live, device) values (left(_message, 2000), left(_stack, 8000), left(_place, 120), _build, _live, left(_device, 120));
end $$;
revoke all on function public.report_app_error(text, text, text, int, boolean, text) from public, anon;
grant execute on function public.report_app_error(text, text, text, int, boolean, text) to authenticated;

-- FUN-01: named places for Live Tracking (missing on LIVE).
create table if not exists public.track_places (
  id uuid primary key default gen_random_uuid(), name text not null check (length(trim(name)) between 1 and 80), lat double precision not null check (lat between -90 and 90),
  lng double precision not null check (lng between -180 and 180), radius_m integer not null default 80 check (radius_m between 20 and 1000), created_by uuid default auth.uid(),
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(), kind text not null default 'shop' check (kind in ('shop','warehouse','customer','fuel','other')));
alter table public.track_places enable row level security;
drop policy if exists "track_places admin all" on public.track_places;
create policy "track_places admin all" on public.track_places for all using (public.emp_is_admin()) with check (public.emp_is_admin());
revoke all on public.track_places from anon;
grant select, insert, update, delete on public.track_places to authenticated;
commit;
