-- Team logo tests inside ROLLBACK (no data modified). Run after 13-team-logos.sql.
begin;
do $$
declare
  v_admin uuid := gen_random_uuid();
  v_non   uuid := gen_random_uuid();
  v_fin   text;
  v_ev    text;
  v_st    uuid;
  v_g     uuid;
  v_m     uuid;
  v_r1    uuid;
  v_r2    uuid;
  v_p1    uuid;
  v_p2    uuid;
  v_j     jsonb;
begin
  insert into auth.users (id, email) values (v_admin, 'logoadm@t.local'), (v_non, 'logonon@t.local') on conflict do nothing;
  insert into pmmc.staff (user_id, email, role) values (v_admin, 'logoadm@t.local', 'admin');

  -- 1. Key normalisation
  assert pmmc.team_key('Z1'' GIRLS') = 'z1girls', pmmc.team_key('Z1'' GIRLS');
  assert pmmc.team_key('  One-Band  Esport ') = 'onebandesport', 'spaces and dashes removed';

  -- 2. Anon and non-staff cannot set logos; anon cannot read the table
  set local role anon;
  begin
    perform public.staff_set_team_logo('Alpha Logo', 'alpha');
    raise exception 'TEST_FAIL anon set logo';
  exception when insufficient_privilege then null; end;
  begin
    perform 1 from pmmc.team_logos limit 1;
    raise exception 'TEST_FAIL anon read team_logos';
  exception when insufficient_privilege then null; end;

  set local role authenticated;
  perform set_config('request.jwt.claim.sub', v_non::text, true);
  begin
    perform public.staff_set_team_logo('Alpha Logo', 'alpha');
    raise exception 'TEST_FAIL non-staff set logo';
  exception when others then assert sqlerrm like '%NOT_STAFF%', sqlerrm; end;

  -- 3. Staff: bad key and empty name rejected
  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  begin
    perform public.staff_set_team_logo('Alpha Logo', '../etc/passwd');
    raise exception 'TEST_FAIL bad key accepted';
  exception when others then assert sqlerrm like '%BAD_LOGO_KEY%', sqlerrm; end;
  begin
    perform public.staff_set_team_logo('  ', 'alpha');
    raise exception 'TEST_FAIL empty name accepted';
  exception when others then assert sqlerrm like '%NO_TEAM_NAME%', sqlerrm; end;

  -- 4. Build a public event with one published match
  v_fin := public.staff_create_event('training', 'Logo Final', 16);
  v_ev  := public.staff_create_event('tournament', 'Logo Cup', 16);
  v_st  := public.staff_create_stage(v_ev, 1, 'Week 1', 16, 1, v_fin);
  reset role;
  insert into pmmc.registrations (event_id, team_name, team_tag, status) values (v_ev, 'Alpha Logo', 'ALG', 'approved') returning id into v_r1;
  insert into pmmc.registrations (event_id, team_name, team_tag, status) values (v_ev, 'Bravo Logo', 'BLG', 'approved') returning id into v_r2;
  insert into pmmc.players (registration_id, event_id, slot, ign, uid) values (v_r1, v_ev, 1, 'LogoA1', '87000001') returning id into v_p1;
  insert into pmmc.players (registration_id, event_id, slot, ign, uid) values (v_r2, v_ev, 1, 'LogoB1', '87000002') returning id into v_p2;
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
  perform public.staff_set_event_public(v_ev, true);

  -- 5. Set a logo using a differently written name: it matches by key
  perform public.staff_set_team_logo('alpha-logo', 'alpha_logo');
  perform set_config('request.jwt.claim.sub', '', true);
  set local role anon;
  assert (select logo_key from public.pmmc_public_standings(v_st) where team_name = 'Alpha Logo') = 'alpha_logo', 'standings returns logo_key';
  assert (select logo_key from public.pmmc_public_standings(v_st) where team_name = 'Bravo Logo') is null, 'no logo -> null';
  v_j := public.pmmc_public_match(v_m);
  assert (select e->>'logo_key' from jsonb_array_elements(v_j) e where e->>'team_name' = 'Alpha Logo') = 'alpha_logo', 'match returns logo_key';

  -- 6. Update, then clear
  set local role authenticated;
  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  perform public.staff_set_team_logo('ALPHA LOGO', 'alpha_v2');
  reset role;
  assert (select count(*) from pmmc.team_logos where name_key = 'alphalogo') = 1, 'upsert keeps one row';
  assert (select logo_key from pmmc.team_logos where name_key = 'alphalogo') = 'alpha_v2', 'upsert updates';
  assert exists (select 1 from pmmc.audit_log where action = 'team.logo' and target = 'alphalogo'), 'audit written';
  set local role authenticated;
  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  perform public.staff_set_team_logo('Alpha Logo', '');
  reset role;
  assert not exists (select 1 from pmmc.team_logos where name_key = 'alphalogo'), 'empty key clears';

  -- 7. Private event still hidden
  update pmmc.events set is_public = false where id = v_ev;
  set local role anon;
  assert (select count(*) from public.pmmc_public_standings(v_st)) = 0, 'private event hidden';
  reset role;

  raise notice 'tests-team-logos: ALL PASSED';
end $$;
rollback;
