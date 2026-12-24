-- DAT-03, DAT-04, DAT-06: the same entry saved twice. Checks Q10, Q11, Q12. Put the ids of the COPIES in the list (the first one stays).
-- The copy goes to the Recycle Bin, nothing is erased.
select i.id, r.* from unnest(:copies) i(id)
cross join lateral correct_row('duplicate entry', :table, i.id, jsonb_build_object('is_deleted', true) || case when :table <> 'pt_entries' then jsonb_build_object('deleted_at', now()) else '{}' end, :dry) r;
