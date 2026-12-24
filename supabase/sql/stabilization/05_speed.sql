-- PERF-07: the signed-in user is looked up once per query, not once per row. The rules themselves stay the same.
-- Safe to run twice.
begin;
do $$ declare p record; q text; w text; n int := 0;
  fix constant text := '(?<![Ss][Ee][Ll][Ee][Cc][Tt] )\mauth\.(uid|role|jwt)\(\)';
begin
  for p in select * from pg_policies where schemaname = 'public' and (qual ~ fix or with_check ~ fix) loop
    q := regexp_replace(p.qual, fix, '(select auth.\1())', 'g');
    w := regexp_replace(p.with_check, fix, '(select auth.\1())', 'g');
    execute format('alter policy %I on public.%I', p.policyname, p.tablename)
      || case when q is not null then ' using (' || q || ')' else '' end || case when w is not null then ' with check (' || w || ')' else '' end;
    n := n + 1;
  end loop;
  raise notice '% rules changed', n;
end $$;
commit;
