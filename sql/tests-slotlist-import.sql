-- Slot-list import tests inside ROLLBACK (no data modified). Run after 09-slotlist-import.sql.
begin;
do $$
declare
  v_admin uuid := gen_random_uuid();
  v_non   uuid := gen_random_uuid();
  v_res   jsonb;
  v_res2  jsonb;
  v_ev    text;
  v_st    uuid;
  v_g     uuid;
  v_m     uuid;
  v_trn   text;
  v_reg_a uuid;
  v_reg_b uuid;
  v_cnt   int;
begin
  insert into auth.users (id, email) values (v_admin, 'sladm@t.local') on conflict do nothing;
  insert into auth.users (id, email) values (v_non, 'slnon@t.local') on conflict do nothing;
  insert into pmmc.staff (user_id, email, role) values (v_admin, 'sladm@t.local', 'admin');

  -- 1. Only staff can import slot-lists
  set local role anon;
  begin
    perform public.staff_import_slotlist(null, 'Anon Training', null, '[{"slot":3,"team_name":"TEAM A","team_tag":"TA","explicit_tag":true}]'::jsonb);
    raise exception 'TEST_FAIL anon import';
  exception when insufficient_privilege then null; end;

  set local role authenticated;
  perform set_config('request.jwt.claim.sub', v_non::text, true);
  begin
    perform public.staff_import_slotlist(null, 'NonStaff Training', null, '[{"slot":3,"team_name":"TEAM A","team_tag":"TA","explicit_tag":true}]'::jsonb);
    raise exception 'TEST_FAIL non-staff import';
  exception when others then assert sqlerrm like '%NOT_STAFF%', sqlerrm; end;

  -- 2. Create new Training event + Lobby + slots in 1 call, visible in staff_list_registrations (0 players)
  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  v_res := public.staff_import_slotlist(
    null,
    'Slotlist Import Test #1',
    '2026-12-10T20:00:00Z'::timestamptz,
    jsonb_build_array(
      jsonb_build_object('slot', 3, 'team_name', 'JAW BREAKERS', 'team_tag', 'JAW', 'explicit_tag', true),
      jsonb_build_object('slot', 4, 'team_name', 'ONE BAND LADIES', 'team_tag', '1B', 'explicit_tag', true),
      jsonb_build_object('slot', 5, 'team_name', 'FEAR ESPORTS', 'team_tag', 'FEAR', 'explicit_tag', false)
    )
  );
  assert (v_res ->> 'created_event')::boolean = true, 'created_event true';
  assert (v_res ->> 'imported')::int = 3 and (v_res ->> 'matched')::int = 0, '3 imported, 0 matched';
  assert jsonb_array_length(v_res -> 'teams') = 3, '3 teams in lobby';
  v_ev := v_res ->> 'event_id';
  v_st := (v_res ->> 'stage_id')::uuid;
  v_g  := (v_res ->> 'group_id')::uuid;

  reset role;
  assert (select start_at from pmmc.events where id = v_ev) = '2026-12-10T20:00:00Z'::timestamptz, 'start_at saved';
  set local role authenticated;
  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  select count(*) into v_cnt from public.staff_list_registrations(v_ev, 'approved');
  assert v_cnt = 3, 'staff_list_registrations returns 0-player imported teams';

  -- 3. Re-import into existing Training: move 1B to slot 3 (bumping JAW) + add two teams sharing fallback tag TR
  v_res2 := public.staff_import_slotlist(
    v_ev,
    null,
    null,
    jsonb_build_array(
      jsonb_build_object('slot', 3, 'team_name', 'ONE BAND LADIES', 'team_tag', '1B', 'explicit_tag', true),
      jsonb_build_object('slot', 6, 'team_name', 'TEAM RED', 'team_tag', 'TR', 'explicit_tag', false),
      jsonb_build_object('slot', 7, 'team_name', 'TEAM ROYALS', 'team_tag', 'TR', 'explicit_tag', false)
    )
  );
  assert (v_res2 ->> 'created_event')::boolean = false, 'reused existing event';
  assert (v_res2 ->> 'matched')::int = 1 and (v_res2 ->> 'imported')::int = 2, '1 matched, 2 imported';
  assert jsonb_array_length(v_res2 -> 'teams') = 5, '5 total teams in lobby';
  assert (select (t ->> 'slot')::int from jsonb_array_elements(v_res2 -> 'teams') t where t ->> 'team_name' = 'ONE BAND LADIES') = 3, 'ONE BAND LADIES moved to slot 3';
  assert (select (t ->> 'slot')::int from jsonb_array_elements(v_res2 -> 'teams') t where t ->> 'team_name' = 'JAW BREAKERS') is not null
     and (select (t ->> 'slot')::int from jsonb_array_elements(v_res2 -> 'teams') t where t ->> 'team_name' = 'JAW BREAKERS') <> 3, 'JAW BREAKERS safely bumped';
  assert exists (select 1 from jsonb_array_elements(v_res2 -> 'teams') t where t ->> 'team_name' = 'TEAM RED'), 'TEAM RED present';
  assert exists (select 1 from jsonb_array_elements(v_res2 -> 'teams') t where t ->> 'team_name' = 'TEAM ROYALS'), 'TEAM ROYALS present';

  -- 4. Results flow works immediately with team_kills (players: [])
  v_reg_a := (select (t ->> 'registration_id')::uuid from jsonb_array_elements(v_res2 -> 'teams') t where t ->> 'team_name' = 'ONE BAND LADIES');
  v_reg_b := (select (t ->> 'registration_id')::uuid from jsonb_array_elements(v_res2 -> 'teams') t where t ->> 'team_name' = 'JAW BREAKERS');
  v_m := public.staff_create_match(v_st, v_g, 1, 'Erangel');
  perform public.results_save_draft(v_m, jsonb_build_array(
    jsonb_build_object('registration_id', v_reg_a, 'placement', 1, 'team_kills', 9, 'players', '[]'::jsonb),
    jsonb_build_object('registration_id', v_reg_b, 'placement', 2, 'team_kills', 4, 'players', '[]'::jsonb)
  ));
  perform public.results_publish(v_m);
  perform public.staff_set_event_public(v_ev, true);

  set local role anon;
  assert (select total_pts from public.pmmc_public_standings(v_st) where team_name = 'ONE BAND LADIES') = 19, 'standings 10 + 9';
  assert (select total_pts from public.pmmc_public_standings(v_st) where team_name = 'JAW BREAKERS') = 10, 'standings 6 + 4';
  assert (select (x ->> 'kills')::int from jsonb_array_elements(public.pmmc_public_match(v_m)) x where x ->> 'team_name' = 'ONE BAND LADIES') = 9, 'public match shows 9 kills';

  -- 4b. Sister teams sharing the same explicit clan tag (e.g. X7 on slots 10 & 14) both import cleanly
  set local role authenticated;
  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  declare
    v_res_x7 jsonb;
    v_tag1 text;
    v_tag2 text;
  begin
    v_res_x7 := public.staff_import_slotlist(
      v_ev,
      null,
      null,
      jsonb_build_array(
        jsonb_build_object('slot', 10, 'team_name', 'X7 SISTERS T NINA', 'team_tag', 'X7', 'explicit_tag', true),
        jsonb_build_object('slot', 14, 'team_name', 'X7 TEAM MIRA', 'team_tag', 'X7', 'explicit_tag', true)
      )
    );
    assert (v_res_x7 ->> 'imported')::int = 2, 'sister teams both imported';
    select t ->> 'team_tag' into v_tag1 from jsonb_array_elements(v_res_x7 -> 'teams') t where t ->> 'team_name' = 'X7 SISTERS T NINA';
    select t ->> 'team_tag' into v_tag2 from jsonb_array_elements(v_res_x7 -> 'teams') t where t ->> 'team_name' = 'X7 TEAM MIRA';
    assert v_tag1 = 'X7' and v_tag2 = 'X714', 'distinct disambiguated tags X7 and X714';
  end;

  -- 5. Guardrails: tournament rejected, duplicate slot rejected, empty array rejected
  v_trn := public.staff_create_event('tournament', 'Slotlist Tournament Reject Test', 32);
  begin
    perform public.staff_import_slotlist(v_trn, null, null, '[{"slot":3,"team_name":"ALPHA","team_tag":"ALP"}]'::jsonb);
    raise exception 'TEST_FAIL tournament allowed';
  exception when others then assert sqlerrm like '%NOT_TRAINING%', sqlerrm; end;

  begin
    perform public.staff_import_slotlist(v_ev, null, null, '[{"slot":3,"team_name":"X1","team_tag":"X1"},{"slot":3,"team_name":"X2","team_tag":"X2"}]'::jsonb);
    raise exception 'TEST_FAIL dup slot';
  exception when others then assert sqlerrm like '%DUP_SLOT%', sqlerrm; end;

  begin
    perform public.staff_import_slotlist(v_ev, null, null, '[]'::jsonb);
    raise exception 'TEST_FAIL empty slots';
  exception when others then assert sqlerrm like '%BAD_SLOTS%', sqlerrm; end;

  raise notice 'ALL SLOTLIST IMPORT TESTS PASSED';
end $$;
rollback;
