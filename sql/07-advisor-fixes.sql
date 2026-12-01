-- PMMC: fixes for the Supabase Security / Performance Advisor warnings. Safe & re-runnable.
-- Run AFTER 06-captains.sql. Changes no data, no access rules for players or staff.
--
-- What it does:
--   1. "Function Search Path Mutable": pins search_path on the two scoring helpers (pure math, no table access).
--   2. "Public Can Execute SECURITY DEFINER Function" on public.rls_auto_enable(): this is Supabase's own
--      "auto-enable RLS on new tables" event-trigger function. It cannot be called through the API anyway;
--      removing the API roles' EXECUTE right only silences the warning. The trigger keeps working.
--   3. "Unindexed foreign keys": adds one index per pmmc foreign key that has none (speed only).
--   4. Retires the old anonymous Training form: register_training and pmmc_open_events can no longer be called
--      from the website. Teams now register only through captain accounts validated by staff.
--      Nothing is deleted: every team and player already registered stays in the database.
--      (Re-running 05-hardening.sql re-opens register_training: always run 07 after 05 and 06.)
--
-- Warnings that are EXPECTED and stay (see README-CAPTAINS.md, "Security Advisor"):
--   * "Signed-In Users Can Execute SECURITY DEFINER Function" on staff_*, captain_*, results_*, qualification_*:
--     the site calls them as RPCs; every one checks the caller's staff/captain role inside and refuses others.
--   * "Public Can Execute ..." on pmmc_public_*: public results pages (read-only, no player IDs).
--     After this file, they are the ONLY functions the public (anon) can call.
--   * "RLS Enabled No Policy" on pmmc tables: on purpose. Nobody reads tables directly; only the functions do.
--   * "Unused Index": the database is new; ignore.

-- 1. Scoring helpers
do $$
declare f regprocedure;
begin
  for f in
    select p.oid::regprocedure from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'pmmc' and p.proname in ('placement_points', 'kill_points')
  loop
    execute format('alter function %s set search_path = %L', f, '');
  end loop;
end $$;

-- 2. Supabase auto-RLS helper (only if it exists)
do $$
begin
  if to_regprocedure('public.rls_auto_enable()') is not null then
    revoke execute on function public.rls_auto_enable() from public, anon, authenticated;
  end if;
end $$;

-- 3. Index every pmmc foreign key that has no index starting with its columns
do $$
declare r record; v_name text;
begin
  for r in
    select c.conrelid::regclass as tbl, c.conrelid, c.conkey,
           (select string_agg(quote_ident(a.attname), ', ' order by k.ord)
              from unnest(c.conkey) with ordinality k(attnum, ord)
              join pg_attribute a on a.attrelid = c.conrelid and a.attnum = k.attnum) as cols,
           (select string_agg(a.attname, '_' order by k.ord)
              from unnest(c.conkey) with ordinality k(attnum, ord)
              join pg_attribute a on a.attrelid = c.conrelid and a.attnum = k.attnum) as colnames,
           (select relname from pg_class where oid = c.conrelid) as relname
    from pg_constraint c join pg_namespace n on n.oid = c.connamespace
    where c.contype = 'f' and n.nspname = 'pmmc'
      and not exists (
        select 1 from pg_index i
        where i.indrelid = c.conrelid
          and (i.indkey::int2[])[0:cardinality(c.conkey) - 1] = c.conkey)
  loop
    v_name := left(r.relname || '_' || r.colnames || '_fk_idx', 63);
    execute format('create index if not exists %I on %s (%s)', v_name, r.tbl, r.cols);
  end loop;
end $$;

-- 4. Retire the old anonymous registration form (function kept, access removed)
do $$
declare f regprocedure;
begin
  for f in
    select p.oid::regprocedure from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.proname in ('register_training', 'pmmc_open_events')
  loop
    execute format('revoke execute on function %s from public, anon, authenticated', f);
  end loop;
end $$;
