-- Phase 1 verification tests inside ROLLBACK (no data modified).
-- Run in Supabase SQL Editor after sql/02-phase1.sql.
begin;

do $$
declare
  v_admin uuid := gen_random_uuid();
  v_org uuid := gen_random_uuid();
  v_ev text;
  v_trn text;
  v_st uuid;
  v_r1 uuid := gen_random_uuid();
  v_r2 uuid := gen_random_uuid();
  v_r3 uuid := gen_random_uuid();
  v_g1 uuid;
  v_g2 uuid;
  v_cnt int;
begin
  -- Seed fake auth users if running in an environment with auth.users
  insert into auth.users (id, email) values (v_admin, 'admin-test@pmmc.local'), (v_org, 'org-test@pmmc.local')
  on conflict (id) do nothing;

  insert into pmmc.staff (user_id, email, role) values (v_admin, 'admin-test@pmmc.local', 'admin'), (v_org, 'org-test@pmmc.local', 'organiser');

  -- 1. Anon cannot call staff functions
  perform set_config('request.jwt.claim.sub', '', true);
  set local role anon;
  begin
    perform public.staff_list_events();
    raise exception 'TEST_FAIL: anon accessed staff_list_events';
  exception when others then null;
  end;

  -- 2. Organiser cannot manage organisers (NOT_ADMIN)
  set local role authenticated;
  perform set_config('request.jwt.claim.sub', v_org::text, true);
  assert public.staff_whoami() = 'organiser', 'whoami should be organiser';
  begin
    perform public.staff_list_organisers();
    raise exception 'TEST_FAIL: organiser listed organisers';
  exception when others then
    assert sqlerrm like '%NOT_ADMIN%', 'expected NOT_ADMIN, got ' || sqlerrm;
  end;

  -- 3. Admin creates tournament + stage; seed teams as postgres then switch back to authenticated
  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  assert public.staff_whoami() = 'admin', 'whoami should be admin';
  v_trn := public.staff_create_event('tournament', 'Test Cup Phase1', 32);
  v_st := public.staff_create_stage(v_trn, 1, 'Week 1', 2, 1, null);

  reset role;
  insert into pmmc.registrations (id, event_id, team_name, team_tag, status) values
    (v_r1, v_trn, 'Alpha', 'ALP', 'approved'),
    (v_r2, v_trn, 'Bravo', 'BRV', 'approved'),
    (v_r3, v_trn, 'Charlie', 'CHR', 'pending');
  insert into pmmc.players (registration_id, event_id, slot, ign, uid) values
    (v_r1, v_trn, 1, 'Alpha1', '510000001');

  -- 4. Draw only uses approved teams (2 approved -> 1 group of 2, pending team excluded)
  set local role authenticated;
  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  v_cnt := public.staff_draw_groups(v_st);
  assert v_cnt = 1, 'expected 1 group';
  reset role;
  assert not exists (select 1 from pmmc.group_teams where registration_id = v_r3), 'pending team must not be drawn';

  -- 5. No team in two groups of one stage
  select id into v_g1 from pmmc.groups where stage_id = v_st limit 1;
  insert into pmmc.groups (stage_id, name, published) values (v_st, 'Groupe Extra', false) returning id into v_g2;
  begin
    insert into pmmc.group_teams (group_id, stage_id, registration_id) values (v_g2, v_st, v_r1);
    raise exception 'TEST_FAIL: duplicate registration in same stage allowed';
  exception when unique_violation then null;
  end;

  -- 6. Publish groups -> visible to anon without UIDs (once event is public)
  set local role authenticated;
  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  perform public.staff_publish_groups(v_st);
  perform public.staff_set_event_public(v_trn, true);
  perform set_config('request.jwt.claim.sub', '', true);
  set local role anon;
  assert (select count(*) from public.pmmc_public_groups(v_trn)) = 2, 'anon should see 2 published teams';

  -- 7. Last admin cannot be removed (isolate inside this ROLLBACK transaction)
  reset role;
  delete from pmmc.staff where user_id <> v_admin and role = 'admin';
  set local role authenticated;
  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  begin
    perform public.staff_remove_organiser(v_admin);
    raise exception 'TEST_FAIL: last admin removed';
  exception when others then
    assert sqlerrm like '%LAST_ADMIN%', 'expected LAST_ADMIN, got ' || sqlerrm;
  end;

  raise notice 'ALL PHASE 1 TESTS PASSED';
end $$;

rollback;
