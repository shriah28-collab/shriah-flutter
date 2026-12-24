-- One line per table (rows and checksum) and per kind of rule. Compared after a restore.
set timezone to 'UTC'; set extra_float_digits to 1; set intervalstyle to 'postgres';
select format($$select 'table %1$s '||count(*)||' '||coalesce(md5(string_agg(h, '' order by h)), '-') from (select md5(t::text) h from public.%1$I t) x$$, tablename) from pg_tables where schemaname = 'public' order by 1 \gexec
select 'functions '||count(*)||' '||md5(string_agg(pg_get_functiondef(oid), '' order by proname, pg_get_function_identity_arguments(oid))) from pg_proc p where pronamespace = 'public'::regnamespace and prokind = 'f'
  and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e');
select 'policies '||count(*)||' '||md5(string_agg(concat_ws('|', tablename, policyname, permissive, roles, cmd, qual, with_check), '' order by tablename, policyname)) from pg_policies where schemaname = 'public';
select 'storage policies '||count(*)||' '||coalesce(md5(string_agg(concat_ws('|', tablename, policyname, permissive, roles, cmd, qual, with_check), '' order by tablename, policyname)), '-') from pg_policies where schemaname in ('storage', 'auth');
select 'login triggers '||count(*)||' '||coalesce(md5(string_agg(pg_get_triggerdef(t.oid), '' order by t.tgname)), '-') from pg_trigger t join pg_class c on c.oid = t.tgrelid where c.relnamespace in (select oid from pg_namespace where nspname in ('auth', 'storage')) and not tgisinternal;
select 'triggers '||count(*)||' '||md5(string_agg(pg_get_triggerdef(t.oid)||t.tgenabled::text, '' order by t.tgrelid::regclass::text, t.tgname)) from pg_trigger t join pg_class c on c.oid = t.tgrelid where c.relnamespace = 'public'::regnamespace and not tgisinternal;
select 'rights '||count(*)||' '||md5(string_agg(concat_ws('|', table_name, grantee, privilege_type), '' order by table_name, grantee, privilege_type)) from information_schema.role_table_grants where table_schema = 'public' and grantee in ('anon', 'authenticated', 'service_role');
select 'constraints '||count(*) from pg_constraint where connamespace = 'public'::regnamespace and contype in ('p', 'u', 'f', 'c');
select 'indexes '||count(*) from pg_indexes where schemaname = 'public';
