-- MON-05: the due of a bill after returns and used advances. Check Q03. due = total - paid - returned - advance used (never below 0).
select s.invoice_number, r.* from shop_sales s
left join lateral (select coalesce(sum(return_value - refund_amount), 0) v from sales_returns where sale_id = s.id) t on true
left join lateral (select coalesce(sum(amount), 0) v from pos_payment_allocations where sale_id = s.id and reversed_at is null) a on true
cross join lateral correct_row('MON-05 bill due', 'shop_sales', s.id, jsonb_build_object('returned_amount', t.v, 'due_amount', greatest(0, s.total - s.paid_amount - t.v - a.v)), :dry) r
where s.id = any (:sales) and not coalesce(s.is_deleted, false);
