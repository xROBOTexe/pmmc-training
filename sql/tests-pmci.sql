-- PMCI registration tests inside ROLLBACK (no data modified). Run after 14-pmci-registration.sql.
begin;
do $$
declare
  v_admin uuid := gen_random_uuid(); v_c1 uuid := gen_random_uuid(); v_c2 uuid := gen_random_uuid();
  v_pmci text; v_trn text; v_r1 uuid; v_r2 uuid; v_d jsonb; v_iss text[];
  v_bad jsonb := '[{"ign":"Pm1","uid":"71000001","nationality":"MA","device":"iPhone 13","account_level":60},
                   {"ign":"Pm2","uid":"71000002","nationality":"MA","device":"iPhone 14","account_level":45},
                   {"ign":"Pm3","uid":"71000003","nationality":"DZ","device":"Galaxy S23","account_level":70},
                   {"ign":"Pm4","uid":"71000004","nationality":"FR","device":"iPhone 12","account_level":55}]';
  v_ok jsonb := '[{"ign":"Pm1","uid":"71000001","nationality":"MA","device":"iPhone 13","account_level":60},
                  {"ign":"Pm2","uid":"71000002","nationality":"MA","device":"iPhone 14","account_level":52},
                  {"ign":"Pm3","uid":"71000003","nationality":"MA","device":"Galaxy S23","account_level":70},
                  {"ign":"Pm4","uid":"71000004","nationality":"FR","device":"iPhone 12","account_level":55},
                  {"ign":"Pm5","uid":"71000005","nationality":"MA","device":"iPhone 15","account_level":80}]';
begin
  insert into auth.users (id, email) values (v_admin, 'pmadm@t.local'), (v_c1, 'pmc1@t.local'), (v_c2, 'pmc2@t.local') on conflict do nothing;
  insert into pmmc.staff (user_id, email, role) values (v_admin, 'pmadm@t.local', 'admin');
  set local role service_role;
  perform public.svc_captain_create(v_c1, '79000001', 'PmCap1', 'pmcap1');
  perform public.svc_captain_create(v_c2, '79000002', 'PmCap2', 'pmcap2');

  set local role authenticated;
  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  perform public.staff_approve_captain(v_c1); perform public.staff_approve_captain(v_c2);
  v_pmci := public.staff_create_event('tournament', 'PMCI Weekly Test', 16);
  v_trn  := public.staff_create_event('training', 'Training Test PMCI', 16);
  perform public.staff_set_event_open(v_pmci, true); perform public.staff_set_event_open(v_trn, true);

  -- 1. Ruleset: staff only, valid values only
  begin perform public.staff_set_event_ruleset(v_pmci, 'bogus'); raise exception 'TEST_FAIL bad ruleset';
  exception when others then assert sqlerrm like '%BAD_RULESET%', sqlerrm; end;
  perform public.staff_set_event_ruleset(v_pmci, 'pmci');
  assert (select ruleset from public.staff_list_events() where id = v_pmci) = 'pmci', 'ruleset set';
  perform set_config('request.jwt.claim.sub', v_c1::text, true);
  begin perform public.staff_set_event_ruleset(v_trn, 'pmci'); raise exception 'TEST_FAIL captain sets ruleset';
  exception when others then assert sqlerrm like '%NOT_STAFF%', sqlerrm; end;
  set local role anon;
  begin perform public.staff_pmci_check(v_pmci); raise exception 'TEST_FAIL anon pmci check';
  exception when insufficient_privilege then null; end;
  set local role authenticated;

  -- 2. Validation of the new fields
  begin perform public.captain_save_team('Pm Team', 'PMT', jsonb_set(v_ok, '{0,account_level}', '150'), 'all_adults'); raise exception 'TEST_FAIL level 150';
  exception when others then assert sqlerrm like '%BAD_PLAYER:1%', sqlerrm; end;
  begin perform public.captain_save_team('Pm Team', 'PMT', jsonb_set(v_ok, '{1,nationality}', '"maroc"'), 'all_adults'); raise exception 'TEST_FAIL bad nationality';
  exception when others then assert sqlerrm like '%BAD_PLAYER:2%', sqlerrm; end;

  -- 3. Team that breaks the rules: saving works, PMCI registration is refused with the reasons; training is fine
  perform public.captain_save_team('Pm Team', 'PMT', v_bad, 'all_adults');
  v_d := public.captain_dashboard();
  assert (v_d #>> '{team,players,0,device}') = 'iPhone 13' and (v_d #>> '{team,players,1,account_level}')::int = 45, 'dashboard returns details';
  assert exists (select 1 from jsonb_array_elements(v_d -> 'events') e where e ->> 'id' = v_pmci and e ->> 'ruleset' = 'pmci'), 'dashboard returns ruleset';
  begin perform public.captain_register(v_pmci, 'pmci-rules-v1'); raise exception 'TEST_FAIL pmci bad team registered';
  exception when others then assert sqlerrm like '%PMCI_RULES:%LEVEL_UNDER_50:2%' and sqlerrm like '%MOROCCANS_UNDER_3:2%', sqlerrm; end;
  v_r1 := public.captain_register(v_trn, 'v1');
  reset role;
  assert (select count(*) from pmmc.players where registration_id = v_r1 and device is not null) = 4, 'details copied to training registration';
  set local role authenticated; perform set_config('request.jwt.claim.sub', v_c1::text, true);

  -- 4. Fixed roster + rules accepted -> registered; without accepting -> refused
  perform public.captain_save_team('Pm Team', 'PMT', v_ok, 'all_adults');
  begin perform public.captain_register(v_pmci, 'v1'); raise exception 'TEST_FAIL rules not accepted';
  exception when others then assert sqlerrm like '%NOT_ACCEPTED%', sqlerrm; end;
  v_r2 := public.captain_register(v_pmci, 'pmci-rules-v1');
  reset role;
  assert (select count(*) from pmmc.players where registration_id = v_r2 and nationality = 'MA') = 4, 'pmci roster stored';
  set local role authenticated; perform set_config('request.jwt.claim.sub', v_c1::text, true);
  -- PMCI roster is locked after registration (training roster still editable)
  assert not (select (e -> 'registration' ->> 'roster_editable')::boolean from jsonb_array_elements(public.captain_dashboard() -> 'events') e where e ->> 'id' = v_pmci), 'pmci locked';
  assert (select (e -> 'registration' ->> 'roster_editable')::boolean from jsonb_array_elements(public.captain_dashboard() -> 'events') e where e ->> 'id' = v_trn), 'training editable';
  perform public.captain_save_team('Pm Team', 'PMT', jsonb_set(v_ok, '{0,device}', '"iPhone 16"'), 'all_adults');
  reset role;
  assert (select device from pmmc.players where registration_id = v_r2 and slot = 1) = 'iPhone 13', 'pmci registration not changed';
  assert (select device from pmmc.players where registration_id = v_r1 and slot = 1) = 'iPhone 16', 'training registration updated';

  -- 5. Forbidden names
  v_iss := pmmc.pmci_issues('Morocco Kings', 'MRK', v_ok);
  assert 'FORBIDDEN_NAME' = any(v_iss), 'country name flagged';
  assert cardinality(pmmc.pmci_issues('Pm Team', 'PMT', v_ok)) = 0, 'clean team has no issues';

  -- 6. Staff check lists the team with counts
  set local role authenticated;
  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  assert (select moroccans from public.staff_pmci_check(v_pmci) where registration_id = v_r2) = 4, 'staff check moroccans';
  assert (select min_level from public.staff_pmci_check(v_pmci) where registration_id = v_r2) = 52, 'staff check min level';
  assert (select cardinality(issues) from public.staff_pmci_check(v_pmci) where registration_id = v_r2) = 0, 'staff check no issues';
  reset role;

  raise notice 'tests-pmci: ALL PASSED';
end $$;
rollback;
