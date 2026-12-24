-- MON-23: VAT saved without the discount. Check Q19. Totals and dues do not change, only the VAT inside them.
-- Sales in a closed month are left out; reopen the month first if they must be corrected.
select s.invoice_number, r.* from shop_sales s
cross join lateral correct_row('MON-23 VAT after discount', 'shop_sales', s.id, jsonb_build_object('tax', round(s.total - s.total / 1.15, 2)), :dry) r
where s.id = any (:sales) and not coalesce(s.is_deleted, false) and coalesce(s.discount, 0) > 0 and not is_month_closed(s.txn_date);
