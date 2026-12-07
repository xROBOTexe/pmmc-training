-- Quick lobby + text results tests inside ROLLBACK (no data modified). Run after 08-quick-results.sql.
begin;
do $$
declare
  v_admin uuid := gen_random_uuid();
  v_ev text; v_ev2 text; v_a uuid; v_b uuid; v_c uuid; v_d uuid; v_lob jsonb; v_lob2 jsonb; v_g uuid; v_st uuid; v_m uuid; v_get jsonb;
  v_pb uuid[]; i int;
begin
  insert into auth.users (id, email) values (v_admin, 'qadm@t.local') on conflict do nothing;
  insert into pmmc.staff (user_id, email, role) values (v_admin, 'qadm@t.local', 'admin');
  set local role authenticated;
  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  v_ev := public.staff_create_event('training', 'Quick Lobby Test', 16);

  reset role;
  insert into pmmc.registrations (event_id, team_name, team_tag, status) values (v_ev, 'Alpha Team', 'ALP', 'approved') returning id into v_a;
  insert into pmmc.registrations (event_id, team_name, team_tag, status) values (v_ev, 'Bravo Team', 'BRV', 'approved') returning id into v_b;
  insert into pmmc.registrations (event_id, team_name, team_tag, status) values (v_ev, 'Charlie Team', 'CHL', 'approved') returning id into v_c;
  insert into pmmc.registrations (event_id, team_name, team_tag, status) values (v_ev, 'Delta Team', 'DLT', 'pending') returning id into v_d;
  for i in 1..4 loop
    insert into pmmc.players (registration_id, event_id, slot, ign, uid) values (v_a, v_ev, i, 'A' || i, '7100000' || i);
    insert into pmmc.players (registration_id, event_id, slot, ign, uid) values (v_b, v_ev, i, 'B' || i, '7200000' || i);
    insert into pmmc.players (registration_id, event_id, slot, ign, uid) values (v_c, v_ev, i, 'C' || i, '7300000' || i);
  end loop;
  update pmmc.registrations set checked_in_at = now() where id = v_c;   -- checked-in team gets the first slot

  -- 1. Only staff can prepare a lobby
  set local role anon;
  begin perform public.staff_prepare_lobby(v_ev, 3); raise exception 'TEST_FAIL anon lobby';
  exception when insufficient_privilege then null; end;

  -- 2. Lobby from approved teams, numbered from the first slot, checked-in first
  set local role authenticated;
  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  v_lob := public.staff_prepare_lobby(v_ev, 3);
  v_g := (v_lob ->> 'group_id')::uuid; v_st := (v_lob ->> 'stage_id')::uuid;
  assert jsonb_array_length(v_lob -> 'teams') = 3, 'lobby has the 3 approved teams';
  assert (v_lob -> 'teams' -> 0 ->> 'team_tag') = 'CHL' and (v_lob -> 'teams' -> 0 ->> 'slot')::int = 3, 'checked-in team first, slot 3';
  assert (select max((t ->> 'slot')::int) from jsonb_array_elements(v_lob -> 'teams') t) = 5, 'slots 3..5';

  -- 3. Re-running keeps slots; newly approved team gets the next slot; rejected team without results leaves
  v_lob2 := public.staff_prepare_lobby(v_ev, 3);
  assert (v_lob2 ->> 'group_id')::uuid = v_g, 'same group on re-run';
  assert v_lob2 -> 'teams' = v_lob -> 'teams', 'slots unchanged on re-run';
  reset role;
  update pmmc.registrations set status = 'approved' where id = v_d;
  update pmmc.registrations set status = 'rejected' where id = v_b;
  set local role authenticated;
  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  v_lob2 := public.staff_prepare_lobby(v_ev, 3);
  assert jsonb_array_length(v_lob2 -> 'teams') = 3, 'rejected team removed, new team added';
  assert exists (select 1 from jsonb_array_elements(v_lob2 -> 'teams') t where t ->> 'team_tag' = 'DLT'), 'Delta in lobby';
  assert not exists (select 1 from jsonb_array_elements(v_lob2 -> 'teams') t where t ->> 'team_tag' = 'BRV'), 'Bravo out';
  reset role;
  update pmmc.registrations set status = 'approved' where id = v_b;   -- Bravo back for the match
  set local role authenticated;
  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  v_lob2 := public.staff_prepare_lobby(v_ev, 3);
  assert jsonb_array_length(v_lob2 -> 'teams') = 4, 'four teams';

  -- 4. Slot edit swaps
  perform public.staff_set_slot(v_g, v_a, 3);
  reset role;
  assert (select slot from pmmc.group_teams where group_id = v_g and registration_id = v_a) = 3, 'Alpha now slot 3';
  assert (select slot from pmmc.group_teams where group_id = v_g and registration_id = v_c) is not null
     and (select slot from pmmc.group_teams where group_id = v_g and registration_id = v_c) <> 3, 'Charlie swapped away';
  set local role authenticated;
  perform set_config('request.jwt.claim.sub', v_admin::text, true);

  -- 5. Match with team kills (pasted text) + per-player kills + a no-show + a gap
  v_m := public.staff_create_match(v_st, v_g, 1, 'Erangel');
  reset role;
  select array_agg(id order by slot) into v_pb from pmmc.players where registration_id = v_b;
  set local role authenticated;
  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  perform public.results_save_draft(v_m, jsonb_build_array(
    jsonb_build_object('registration_id', v_a, 'placement', 1, 'team_kills', 9, 'players', '[]'::jsonb),
    jsonb_build_object('registration_id', v_b, 'placement', 3, 'team_kills', 50,
      'players', jsonb_build_array(jsonb_build_object('player_id', v_pb[1], 'kills', 2), jsonb_build_object('player_id', v_pb[2], 'kills', 1))),
    jsonb_build_object('registration_id', v_c, 'placement', 9, 'players', '[]'::jsonb),
    jsonb_build_object('registration_id', v_d, 'placement', null, 'players', '[]'::jsonb)));
  v_get := public.results_get(v_m);
  assert (v_get -> 'match' ->> 'event_type') = 'training', 'event type returned';
  assert (select (t ->> 'team_kills')::int from jsonb_array_elements(v_get -> 'teams') t where t ->> 'team_tag' = 'ALP') = 9, 'team kills kept';
  assert (select t ->> 'team_kills' from jsonb_array_elements(v_get -> 'teams') t where t ->> 'team_tag' = 'BRV') is null, 'team kills ignored when players have kills';
  assert (select (t ->> 'slot')::int from jsonb_array_elements(v_get -> 'teams') t where t ->> 'team_tag' = 'ALP') = 3, 'slot returned';

  -- 6. Training publish allows the no-show (Delta) and the gap (no rank 2, 4-8)
  perform public.results_publish(v_m);
  perform public.staff_set_event_public(v_ev, true);
  reset role;
  assert (select kills from pmmc.v_team_match where match_id = v_m and registration_id = v_a) = 9, 'Alpha 9 team kills';
  assert (select total_pts from pmmc.v_team_match where match_id = v_m and registration_id = v_a) = 19, 'Alpha 10 + 9';
  assert (select kills from pmmc.v_team_match where match_id = v_m and registration_id = v_b) = 3, 'Bravo player kills 2 + 1';
  assert (select total_pts from pmmc.v_team_match where match_id = v_m and registration_id = v_c) = 0, 'rank 9 = 0 pts';
  set local role anon;
  assert (select total_pts from public.pmmc_public_standings(v_st) where team_tag = 'ALP') = 19, 'public standings count team kills';
  assert (select (x ->> 'kills')::int from jsonb_array_elements(public.pmmc_public_match(v_m)) x where x ->> 'team_tag' = 'ALP') = 9, 'public match shows team kills';

  -- 7. Events with several stages must use groups
  set local role authenticated;
  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  v_ev2 := public.staff_create_event('tournament', 'Multi Stage Test', 32);
  perform public.staff_create_stage(v_ev2, 1, 'Week 1', 16, 4, null);
  perform public.staff_create_stage(v_ev2, 2, 'Week 2', 16, 4, null);
  begin perform public.staff_prepare_lobby(v_ev2, 1); raise exception 'TEST_FAIL multi stage lobby';
  exception when others then assert sqlerrm like '%USE_GROUPS%', sqlerrm; end;

  raise notice 'ALL QUICK RESULTS TESTS PASSED';
end $$;
rollback;
