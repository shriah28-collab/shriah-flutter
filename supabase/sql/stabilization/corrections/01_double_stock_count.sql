-- MON-01: a stock count that was applied at End and again with Apply. Check Q01. Put the approved session ids in the list.
-- The second application is taken off today's stock; sales made since then stay as they are.
select p.name, r.* from (
  select a.product_id, sum(a.diff_qty) extra from stock_count_adjustments a join stock_count_sessions s on s.id = a.session_id
  where s.id = any (:sessions) and s.status = 'approved' and s.stock_applied and a.reason = 'Stock Count End' group by 1) x
join shop_products p on p.id = x.product_id
cross join lateral correct_row('MON-01 double stock count', 'shop_products', p.id, jsonb_build_object('stock', p.stock - x.extra), :dry) r where x.extra <> 0;
