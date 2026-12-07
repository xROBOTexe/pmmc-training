-- Phase 2 verification tests inside ROLLBACK (no data modified).
-- Run in Supabase SQL Editor after sql/03-phase2.sql and sql/05-hardening.sql.
begin;

do $$
declare
  v_admin uuid := gen_random_uuid();
  v_trn text;
  v_fin text;
  v_w1 uuid;
  v_w2 uuid;
  v_g1 uuid;
  v_g2 uuid;
  v_m uuid;
  v_regs uuid[] := '{}';
  v_pids uuid[] := '{}';
  v_r uuid;
  v_p uuid;
  v_i int;
  v_j int;
  v_rows jsonb;
  v_top text[];
  v_q_tags text[];
  v_r_clone uuid;
begin
  insert into auth.users (id, email) values (v_admin, 'p2-admin@pmmc.local') on conflict (id) do nothing;
  insert into pmmc.staff (user_id, email, role) values (v_admin, 'p2-admin@pmmc.local', 'admin')
  on conflict (user_id) do update set role = 'admin';

  set local role authenticated;
  perform set_config('request.jwt.claim.sub', v_admin::text, true);

  v_fin := public.staff_create_event('training', 'Monthly Final P2', 16);
  v_trn := public.staff_create_event('tournament', 'Qualifiers P2', 32);
  perform public.staff_set_event_public(v_fin, true);
  perform public.staff_set_event_public(v_trn, true);
  v_w1 := public.staff_create_stage(v_trn, 1, 'Week 1', 16, 4, v_fin);
  v_w2 := public.staff_create_stage(v_trn, 2, 'Week 2', 16, 4, v_fin);

  -- Seed 16 approved teams x 4 players (64 players total -> max 63 lobby kills)
  reset role;
  for v_i in 1..16 loop
    insert into pmmc.registrations (event_id, team_name, team_tag, status)
    values (v_trn, 'Team ' || v_i, 'T' || lpad(v_i::text, 2, '0'), 'approved')
    returning id into v_r;
    v_regs := array_append(v_regs, v_r);
    for v_j in 1..4 loop
      insert into pmmc.players (registration_id, event_id, slot, ign, uid)
      values (v_r, v_trn, v_j, 'P_' || v_i || '_' || v_j, '700' || lpad(v_i::text, 2, '0') || v_j)
      returning id into v_p;
      if v_j = 1 then v_pids := array_append(v_pids, v_p); end if;
    end loop;
  end loop;

  set local role authenticated;
  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  perform public.staff_draw_groups(v_w1);
  select group_id into v_g1 from public.staff_list_groups(v_w1) limit 1;

  -- Test publish refusals: duplicate placement / gap / too many kills
  v_m := public.staff_create_match(v_w1, v_g1, 1, 'Erangel');
  -- Gap: placements 2..17
  v_rows := (
    select jsonb_agg(jsonb_build_object(
      'registration_id', v_regs[idx], 'placement', idx + 1,
      'players', jsonb_build_array(jsonb_build_object('player_id', v_pids[idx], 'kills', 1))
    )) from generate_series(1, 16) idx
  );
  perform public.results_save_draft(v_m, v_rows);
  begin
    perform public.results_publish(v_m);
    raise exception 'TEST_FAIL: gap placement published';
  exception when others then assert sqlerrm like '%BAD_PLACEMENTS%'; end;

  -- Too many kills: 4*16=64 players -> 64 kills (> 63) fails
  v_rows := (
    select jsonb_agg(jsonb_build_object(
      'registration_id', v_regs[idx], 'placement', idx,
      'players', jsonb_build_array(jsonb_build_object('player_id', v_pids[idx], 'kills', 4))
    )) from generate_series(1, 16) idx
  );
  perform public.results_save_draft(v_m, v_rows);
  begin
    perform public.results_publish(v_m);
    raise exception 'TEST_FAIL: >63 kills published';
  exception when others then assert sqlerrm like '%TOO_MANY_KILLS%'; end;

  -- 3 matches x 16 teams with known tie-break:
  -- Match 1: T01 1st (10+5=15), T02 2nd (6+9=15 -> tied 15 pts, T01 wins on WWCD!), T03 3rd (5+4=9), T04 4th (4+4=8), T05 5th (3+4=7)
  v_rows := (
    select jsonb_agg(jsonb_build_object(
      'registration_id', v_regs[idx], 'placement', idx,
      'players', jsonb_build_array(jsonb_build_object('player_id', v_pids[idx], 'kills',
        case idx when 1 then 5 when 2 then 9 when 3 then 4 when 4 then 4 when 5 then 4 else 1 end))
    )) from generate_series(1, 16) idx
  );
  perform public.results_save_draft(v_m, v_rows);
  perform public.results_publish(v_m);

  -- Check anon sees no draft data and no UIDs
  -- Create draft match 2
  v_m := public.staff_create_match(v_w1, v_g1, 2, 'Miramar');
  v_rows := (
    select jsonb_agg(jsonb_build_object(
      'registration_id', v_regs[idx], 'placement', idx,
      'players', jsonb_build_array(jsonb_build_object('player_id', v_pids[idx], 'kills', 2))
    )) from generate_series(1, 16) idx
  );
  perform public.results_save_draft(v_m, v_rows);

  -- Anon still sees only match 1 (match 2 is draft)
  perform set_config('request.jwt.claim.sub', '', true);
  set local role anon;
  assert (select count(*) from public.pmmc_public_matches(v_w1)) = 1, 'anon must not see draft matches';
  assert (select team_tag from public.pmmc_public_standings(v_w1) limit 1) = 'T01', 'T01 must lead on WWCD tiebreak';

  -- Publish match 2 & match 3 -> triggers PMCI advancement (top 4: T01, T02, T03, T04)
  set local role authenticated;
  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  perform public.results_publish(v_m);

  v_m := public.staff_create_match(v_w1, v_g1, 3, 'Sanhok');
  v_rows := (
    select jsonb_agg(jsonb_build_object(
      'registration_id', v_regs[idx], 'placement', idx,
      'players', jsonb_build_array(jsonb_build_object('player_id', v_pids[idx], 'kills', 1))
    )) from generate_series(1, 16) idx
  );
  perform public.results_save_draft(v_m, v_rows);
  perform public.results_publish(v_m);

  -- Nothing qualifies before the stage is closed
  assert (select count(*) from public.pmmc_public_qualified(v_fin)) = 0, 'no team may qualify before stage close';
  perform public.staff_close_stage(v_w1);
  perform public.staff_close_stage(v_w1); -- closing twice must not add more teams
  select array_agg(team_tag order by team_tag) into v_q_tags from public.pmmc_public_qualified(v_fin);
  assert v_q_tags = array['T01','T02','T03','T04'], 'expected T01..T04 qualified from Week 1, got ' || array_to_string(v_q_tags, ',');
  begin
    perform public.results_publish(v_m);
    raise exception 'TEST_FAIL: publish allowed in closed stage';
  exception when others then
    assert sqlerrm like '%STAGE_CLOSED%', 'expected STAGE_CLOSED, got ' || sqlerrm;
  end;

  -- Week 2 (separate qualifier event feeding same final): test 3-of-4 UID rule on renamed team cloning T01's first 3 UIDs
  v_trn := public.staff_create_event('tournament', 'Qualifiers W2 P2', 32);
  perform public.staff_set_event_public(v_trn, true);
  v_w2 := public.staff_create_stage(v_trn, 1, 'Week 2', 16, 4, v_fin);

  reset role;
  insert into pmmc.registrations (event_id, team_name, team_tag, status)
  values (v_trn, 'T01 Renamed', 'CLN', 'approved') returning id into v_r_clone;
  insert into pmmc.players (registration_id, event_id, slot, ign, uid) values
    (v_r_clone, v_trn, 1, 'Clone1', '700011'),
    (v_r_clone, v_trn, 2, 'Clone2', '700012'),
    (v_r_clone, v_trn, 3, 'Clone3', '700013'),
    (v_r_clone, v_trn, 4, 'Clone4', '799999');

  v_regs := '{}';
  for v_i in 5..19 loop
    insert into pmmc.registrations (event_id, team_name, team_tag, status)
    values (v_trn, 'W2 Team ' || v_i, 'T' || lpad(v_i::text, 2, '0'), 'approved')
    returning id into v_r;
    v_regs := array_append(v_regs, v_r);
    insert into pmmc.players (registration_id, event_id, slot, ign, uid)
    values (v_r, v_trn, 1, 'W2P_' || v_i, '800' || lpad(v_i::text, 2, '0') || '1');
  end loop;

  set local role authenticated;
  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  perform public.staff_draw_groups(v_w2);
  select group_id into v_g2 from public.staff_list_groups(v_w2) limit 1;
  v_m := public.staff_create_match(v_w2, v_g2, 1, 'Erangel');

  -- Place CLN=1st, T05=2nd, T06=3rd, T07=4th, T08=5th ...
  -- 3-of-4-UID CLN must be skipped -> T05, T06, T07, T08 qualify!
  reset role;
  insert into pmmc.match_results (match_id, registration_id, placement) values (v_m, v_r_clone, 1);
  for v_i in 1..15 loop
    insert into pmmc.match_results (match_id, registration_id, placement) values (v_m, v_regs[v_i], v_i + 1);
  end loop;

  set local role authenticated;
  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  perform public.results_publish(v_m);
  perform public.staff_close_stage(v_w2);

  select array_agg(team_tag order by team_tag) into v_q_tags from public.pmmc_public_qualified(v_fin);
  assert v_q_tags = array['T01','T02','T03','T04','T05','T06','T07','T08'],
    'expected T01..T08 (CLN skipped by 3-of-4 UID rule), got ' || array_to_string(v_q_tags, ',');

  raise notice 'ALL PHASE 2 TESTS PASSED';
end $$;

rollback;
