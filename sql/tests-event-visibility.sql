-- Event visibility tests inside ROLLBACK (no data modified). Run after 10-event-visibility.sql.
begin;
do $$
declare
  v_admin uuid := gen_random_uuid();
  v_non   uuid := gen_random_uuid();
  v_ev    text;
  v_fin   text;
  v_st    uuid;
  v_g     uuid;
  v_m     uuid;
  v_r1    uuid;
  v_r2    uuid;
  v_p1    uuid;
  v_p2    uuid;
begin
  insert into auth.users (id, email) values (v_admin, 'visadm@t.local'), (v_non, 'visnon@t.local') on conflict do nothing;
  insert into pmmc.staff (user_id, email, role) values (v_admin, 'visadm@t.local', 'admin');

  -- 1. Anon and non-staff cannot toggle visibility
  set local role anon;
  begin
    perform public.staff_set_event_public('nonexistent', true);
    raise exception 'TEST_FAIL anon set public';
  exception when insufficient_privilege then null; end;

  set local role authenticated;
  perform set_config('request.jwt.claim.sub', v_non::text, true);
  begin
    perform public.staff_set_event_public('nonexistent', true);
    raise exception 'TEST_FAIL non-staff set public';
  exception when others then assert sqlerrm like '%NOT_STAFF%', sqlerrm; end;

  -- 2. Admin creates events (is_public defaults to false)
  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  begin
    perform public.staff_set_event_public('does-not-exist', true);
    raise exception 'TEST_FAIL missing event';
  exception when others then assert sqlerrm like '%NO_SUCH_EVENT%', sqlerrm; end;

  v_fin := public.staff_create_event('training', 'Vis Final', 16);
  v_ev  := public.staff_create_event('tournament', 'Vis Cup', 16);
  v_st  := public.staff_create_stage(v_ev, 1, 'Week 1', 16, 1, v_fin);

  assert not (select is_public from public.staff_list_events() where id = v_ev), 'new event defaults to private';

  reset role;
  insert into pmmc.registrations (event_id, team_name, team_tag, status) values (v_ev, 'Alpha Vis', 'ALV', 'approved') returning id into v_r1;
  insert into pmmc.registrations (event_id, team_name, team_tag, status) values (v_ev, 'Bravo Vis', 'BRV', 'approved') returning id into v_r2;
  insert into pmmc.players (registration_id, event_id, slot, ign, uid) values (v_r1, v_ev, 1, 'VisA1', '88000001') returning id into v_p1;
  insert into pmmc.players (registration_id, event_id, slot, ign, uid) values (v_r2, v_ev, 1, 'VisB1', '88000002') returning id into v_p2;

  set local role authenticated;
  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  perform public.staff_draw_groups(v_st);
  perform public.staff_publish_groups(v_st);
  select group_id into v_g from public.staff_list_groups(v_st) limit 1;
  v_m := public.staff_create_match(v_st, v_g, 1, 'Erangel');
  perform public.results_save_draft(v_m, jsonb_build_array(
    jsonb_build_object('registration_id', v_r1, 'placement', 1, 'players', jsonb_build_array(jsonb_build_object('player_id', v_p1, 'kills', 1))),
    jsonb_build_object('registration_id', v_r2, 'placement', 2, 'players', jsonb_build_array(jsonb_build_object('player_id', v_p2, 'kills', 0)))
  ));
  perform public.results_publish(v_m);
  perform public.staff_close_stage(v_st);

  -- 3. While is_public = false, all 7 pmmc_public_* RPCs hide v_ev and v_fin from anon
  perform set_config('request.jwt.claim.sub', '', true);
  set local role anon;
  assert not exists (select 1 from public.pmmc_public_events() where id in (v_ev, v_fin)), 'private events hidden from pmmc_public_events';
  assert (select count(*) from public.pmmc_public_groups(v_ev)) = 0, 'private event hidden from pmmc_public_groups';
  assert (select count(*) from public.pmmc_public_standings(v_st)) = 0, 'private event hidden from pmmc_public_standings';
  assert (select count(*) from public.pmmc_public_matches(v_st)) = 0, 'private event hidden from pmmc_public_matches';
  assert public.pmmc_public_match(v_m) = '[]'::jsonb, 'private event hidden from pmmc_public_match';
  assert (select count(*) from public.pmmc_public_top_fraggers(v_ev)) = 0, 'private event hidden from pmmc_public_top_fraggers';
  assert (select count(*) from public.pmmc_public_qualified(v_fin)) = 0, 'private event hidden from pmmc_public_qualified';

  -- 4. Toggle both public -> all 7 pmmc_public_* RPCs return data
  set local role authenticated;
  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  perform public.staff_set_event_public(v_ev, true);
  perform public.staff_set_event_public(v_fin, true);
  assert (select is_public from public.staff_list_events() where id = v_ev), 'staff_list_events shows is_public = true';

  perform set_config('request.jwt.claim.sub', '', true);
  set local role anon;
  assert exists (select 1 from public.pmmc_public_events() where id = v_ev), 'public event visible in pmmc_public_events';
  assert (select count(*) from public.pmmc_public_groups(v_ev)) = 2, 'public event visible in pmmc_public_groups';
  assert (select count(*) from public.pmmc_public_standings(v_st)) = 2, 'public event visible in pmmc_public_standings';
  assert (select count(*) from public.pmmc_public_matches(v_st)) = 1, 'public event visible in pmmc_public_matches';
  assert jsonb_array_length(public.pmmc_public_match(v_m)) = 2, 'public event visible in pmmc_public_match';
  assert (select count(*) from public.pmmc_public_top_fraggers(v_ev)) = 2, 'public event visible in pmmc_public_top_fraggers';
  assert (select count(*) from public.pmmc_public_qualified(v_fin)) = 1, 'public event visible in pmmc_public_qualified';

  -- 5. Toggle back to private -> hidden again
  set local role authenticated;
  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  perform public.staff_set_event_public(v_ev, false);
  perform set_config('request.jwt.claim.sub', '', true);
  set local role anon;
  assert not exists (select 1 from public.pmmc_public_events() where id = v_ev), 'event hidden again after setting private';
  assert (select count(*) from public.pmmc_public_standings(v_st)) = 0, 'standings hidden again';

  raise notice 'ALL EVENT VISIBILITY TESTS PASSED';
end $$;
rollback;
