-- PMMC security check. READ-ONLY: changes nothing. Paste in Supabase SQL Editor and run.
-- Expected safe result:
--   * every pmmc table: rls_on = true
--   * anon_can_read = false on registrations, players, consent_log, staff, audit_log, ai_read_log
--     (if it says true, RLS must be on AND there must be no policy letting anon read)
--   * anon_schema_usage = false is best (the pmmc schema is not reachable from the public API at all)

select c.relname as table_name,
       c.relrowsecurity as rls_on,
       (select count(*) from pg_policies p where p.schemaname = 'pmmc' and p.tablename = c.relname) as policies,
       has_table_privilege('anon', c.oid, 'select') as anon_can_read,
       has_table_privilege('anon', c.oid, 'insert') as anon_can_insert,
       has_table_privilege('authenticated', c.oid, 'select') as logged_in_can_read
from pg_class c
join pg_namespace n on n.oid = c.relnamespace
where n.nspname = 'pmmc' and c.relkind in ('r', 'v', 'm')
order by 1;

select has_schema_privilege('anon', 'pmmc', 'usage') as anon_schema_usage,
       has_schema_privilege('authenticated', 'pmmc', 'usage') as logged_in_schema_usage;

-- Every policy on pmmc tables (should be empty or staff-only):
select tablename, policyname, roles, cmd, qual from pg_policies where schemaname = 'pmmc' order by 1, 2;

-- Functions anyone (anon) can call. Expected: only the pmmc_public_* functions (register_training too if 07 is not applied yet).
select p.oid::regprocedure as function_anyone_can_call
from pg_proc p join pg_namespace n on n.oid = p.pronamespace
where n.nspname in ('public', 'pmmc') and has_function_privilege('anon', p.oid, 'execute')
  and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')  -- skip extension functions
order by 1;

-- WHICH VERSIONS ARE LIVE? (true = that file is already applied)
select
  exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
          where n.nspname = 'public' and p.proname = 'register_training'
            and p.prosrc like '%insert into pmmc.players (registration_id, event_id%')          as file_02_latest,
  exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
          where n.nspname = 'pmmc' and p.proname = 'enroll_qualified_team'
            and p.prosrc like '%insert into pmmc.players (registration_id, event_id%')                                                    as file_03_latest,
  exists (select 1 from information_schema.tables
          where table_schema = 'pmmc' and table_name = 'ai_read_log')                          as file_04_applied,
  exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
          where n.nspname = 'public' and p.proname = 'register_training'
            and p.prosrc like '%pg_advisory_xact_lock%')                                       as file_05_applied,
  exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
          where n.nspname = 'public' and p.proname = 'svc_captain_status')                     as file_06_latest,
  exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
          where n.nspname = 'pmmc' and p.proname = 'placement_points' and p.proconfig is not null) as file_07_applied,
  exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
          where n.nspname = 'public' and p.proname = 'staff_prepare_lobby')                    as file_08_applied,
  exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
          where n.nspname = 'public' and p.proname = 'staff_import_slotlist')                  as file_09_applied,
  exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
          where n.nspname = 'public' and p.proname = 'staff_set_event_public')                 as file_10_applied,
  exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
          where n.nspname = 'public' and p.proname = 'staff_find_captains'
            and p.prosrc not like '%QUERY_TOO_SHORT%')                                         as file_11_applied,
  exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
          where n.nspname = 'public' and p.proname = 'staff_import_slotlist'
            and p.prosrc like '%not (id = any(v_reg_ids))%')                                   as file_12_applied,
  exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
          where n.nspname = 'public' and p.proname = 'staff_set_team_logo')                    as file_13_applied,
  exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
          where n.nspname = 'public' and p.proname = 'staff_pmci_check')                       as file_14_applied;
