-- Captain accounts tests inside ROLLBACK (no data modified). Run after 06-captains.sql.
begin;
do $$
declare
  v_admin uuid := gen_random_uuid(); v_c1 uuid := gen_random_uuid(); v_c2 uuid := gen_random_uuid(); v_c3 uuid := gen_random_uuid();
  v_c4 uuid := gen_random_uuid();
  v_ev text; v_tour text; v_t1 uuid; v_r1 uuid; v_r2 uuid; v_r3 uuid; v_d jsonb; v_lock timestamptz; v_ok boolean;
  v_roster jsonb := '[{"ign":"Alpha1","uid":"81000001"},{"ign":"Alpha2","uid":"81000002"},{"ign":"Alpha3","uid":"81000003"},{"ign":"Alpha4","uid":"81000004"}]';
  v_roster2 jsonb := '[{"ign":"Bravo1","uid":"82000001"},{"ign":"Bravo2","uid":"82000002"},{"ign":"Bravo3","uid":"82000003"},{"ign":"Bravo4","uid":"82000004"},{"ign":"Bravo5","uid":"82000005"}]';
begin
  insert into auth.users (id, email) values (v_admin, 'adm@t.local'), (v_c1, 'c1@t.local'), (v_c2, 'c2@t.local'), (v_c3, 'c3@t.local') on conflict do nothing;
  insert into pmmc.staff (user_id, email, role) values (v_admin, 'adm@t.local', 'admin');

  -- 1. Only service_role can create captains / record logins
  set local role anon;
  begin perform public.svc_captain_create(v_c1, '91000001', 'CapOne', 'capone'); raise exception 'TEST_FAIL anon svc';
  exception when insufficient_privilege then null; end;
  set local role authenticated;
  perform set_config('request.jwt.claim.sub', v_c1::text, true);
  begin perform public.svc_login_record('91000001', false); raise exception 'TEST_FAIL auth svc';
  exception when insufficient_privilege then null; end;
  set local role service_role;
  perform public.svc_captain_create(v_c1, '91000001', 'CapOne', 'capone');
  perform public.svc_captain_create(v_c2, '92000002', 'CapTwo', 'captwo');
  assert public.svc_uid_taken('91000001'), 'uid should be taken';
  assert public.svc_captain_user('92000002') = v_c2, 'lookup by uid';

  -- 2. Lockout: 3 failures -> locked; success resets
  assert public.svc_login_record('91000001', false) is null, '1st failure no lock';
  assert public.svc_login_record('91000001', false) is null, '2nd failure no lock';
  v_lock := public.svc_login_record('91000001', false);
  assert v_lock is not null and v_lock > now() + interval '14 minutes', '3rd failure locks 15 min';
  assert public.svc_login_locked('91000001') is not null, 'locked now';
  perform public.svc_login_record('91000001', true);
  assert public.svc_login_locked('91000001') is null, 'success clears lock';
  -- signup rate limit: 5 per hour per IP
  for i in 1..5 loop assert public.svc_signup_allowed('1.2.3.4'), 'signup allowed'; end loop;
  assert not public.svc_signup_allowed('1.2.3.4'), '6th signup in an hour blocked';

  -- 3. Staff sets up a training with check-in window (opens in the past, closes in the future)
  set local role authenticated;
  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  v_ev := public.staff_create_event('training', 'Training Caps', 2);
  v_tour := public.staff_create_event('tournament', 'Cup Caps', 16);
  perform public.staff_set_event_schedule(v_ev, now() + interval '1 hour', now() - interval '10 minutes', now() + interval '30 minutes');
  begin perform public.staff_set_event_schedule(v_ev, now(), now() + interval '1 hour', now()); raise exception 'TEST_FAIL bad schedule';
  exception when others then assert sqlerrm like '%BAD_CHECKIN%', sqlerrm; end;

  -- 3b. New accounts are PENDING: no captain access until staff validates
  perform set_config('request.jwt.claim.sub', v_c1::text, true);
  begin perform public.captain_dashboard(); raise exception 'TEST_FAIL pending captain dashboard';
  exception when others then assert sqlerrm like '%NOT_CAPTAIN%', sqlerrm; end;
  begin perform public.captain_save_team('Alpha', 'ALP', v_roster, 'all_adults'); raise exception 'TEST_FAIL pending captain save';
  exception when others then assert sqlerrm like '%NOT_CAPTAIN%', sqlerrm; end;
  begin perform public.staff_approve_captain(v_c1); raise exception 'TEST_FAIL captain self-approve';
  exception when others then assert sqlerrm like '%NOT_STAFF%', sqlerrm; end;
  set local role anon;
  begin perform public.staff_list_pending_captains(); raise exception 'TEST_FAIL anon pending list';
  exception when insufficient_privilege then null; end;
  begin perform public.svc_captain_status('91000001'); raise exception 'TEST_FAIL anon status';
  exception when insufficient_privilege then null; end;
  set local role service_role;
  assert public.svc_captain_status('91000001') = 'pending', 'new account pending';
  assert public.svc_captain_status('99999999') is null, 'unknown uid has no status';
  set local role authenticated;
  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  assert (select count(*) from public.staff_list_pending_captains() where user_id in (v_c1, v_c2)) = 2, 'staff sees pending accounts';
  perform public.staff_approve_captain(v_c1);
  perform public.staff_approve_captain(v_c2);
  begin perform public.staff_approve_captain(v_c1); raise exception 'TEST_FAIL approve twice';
  exception when others then assert sqlerrm like '%NOT_PENDING%', sqlerrm; end;
  assert (select count(*) from public.staff_list_pending_captains() where user_id in (v_c1, v_c2)) = 0, 'approved accounts leave the pending list';
  assert (select approved_at is not null from public.staff_find_captains('capone')), 'staff search shows approval';
  set local role service_role;
  assert public.svc_captain_status('91000001') = 'active', 'approved account active';
  set local role authenticated;
  perform set_config('request.jwt.claim.sub', v_admin::text, true);

  -- 4. Non-captain (staff) cannot use captain functions; anon cannot either
  begin perform public.captain_dashboard(); raise exception 'TEST_FAIL staff as captain';
  exception when others then assert sqlerrm like '%NOT_CAPTAIN%', sqlerrm; end;
  set local role anon;
  begin perform public.captain_dashboard(); raise exception 'TEST_FAIL anon captain';
  exception when insufficient_privilege then null; end;

  -- 5. Captain 1 saves team and registers
  set local role authenticated;
  perform set_config('request.jwt.claim.sub', v_c1::text, true);
  begin perform public.captain_register(v_ev, 'n1'); raise exception 'TEST_FAIL register without team';
  exception when others then assert sqlerrm like '%NO_TEAM%', sqlerrm; end;
  begin perform public.captain_save_team('Alpha', 'ALP', v_roster, 'kids'); raise exception 'TEST_FAIL bad age';
  exception when others then assert sqlerrm like '%BAD_AGE%', sqlerrm; end;
  begin perform public.captain_save_team('Alpha', 'ALP', '[{"ign":"a","uid":"1"}]', 'all_adults'); raise exception 'TEST_FAIL bad roster';
  exception when others then assert sqlerrm like '%BAD_PLAYERS%', sqlerrm; end;
  v_t1 := public.captain_save_team('Alpha', 'ALP', v_roster, 'minors_with_guardian');
  v_r1 := public.captain_register(v_ev, 'n1');
  begin perform public.captain_register(v_ev, 'n1'); raise exception 'TEST_FAIL double register';
  exception when others then assert sqlerrm like '%ALREADY_REGISTERED%', sqlerrm; end;
  v_d := public.captain_dashboard();
  assert v_d #>> '{team,name}' = 'Alpha', 'dashboard team';
  assert jsonb_array_length(v_d #> '{team,players}') = 4, 'dashboard roster';

  -- 6. Captain 2 cannot reuse captain 1's player UID in the same event
  perform set_config('request.jwt.claim.sub', v_c2::text, true);
  perform public.captain_save_team('Bravo', 'BRV', jsonb_set(v_roster2, '{0,uid}', '"81000001"'), 'all_adults');
  begin perform public.captain_register(v_ev, 'n1'); raise exception 'TEST_FAIL uid reuse';
  exception when others then assert sqlerrm like '%UID_TAKEN%', sqlerrm; end;
  perform public.captain_save_team('Bravo', 'BRV', v_roster2, 'all_adults');
  v_r2 := public.captain_register(v_ev, 'n1');
  -- Captain 2 cannot see captain 1 data: dashboard only shows own registration
  v_d := public.captain_dashboard();
  assert (select count(*) from jsonb_array_elements(v_d->'events') e where jsonb_typeof(e->'registration') = 'object') = 1, 'own registration only';

  -- 7. Check-in only after approval; room only after check-in
  perform set_config('request.jwt.claim.sub', v_c1::text, true);
  begin perform public.captain_check_in(v_ev); raise exception 'TEST_FAIL checkin pending';
  exception when others then assert sqlerrm like '%NOT_APPROVED%', sqlerrm; end;
  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  perform public.staff_set_team_status(v_r1, 'approved');
  perform public.staff_set_team_status(v_r2, 'approved');
  perform public.staff_set_room(v_ev, '7829104', 'pmmc');
  perform set_config('request.jwt.claim.sub', v_c1::text, true);
  v_d := public.captain_dashboard();
  assert (select e->'room' from jsonb_array_elements(v_d->'events') e where e->>'id' = v_ev) = 'null'::jsonb, 'no room before check-in';
  perform public.captain_check_in(v_ev);
  v_d := public.captain_dashboard();
  assert (select e#>>'{room,room_id}' from jsonb_array_elements(v_d->'events') e where e->>'id' = v_ev) = '7829104', 'room after check-in';

  -- 8. Roster change after approval is flagged for staff; event full counts approved only
  perform public.captain_save_team('Alpha', 'ALP', jsonb_set(v_roster, '{3,ign}', '"Alpha4b"'), 'minors_with_guardian');
  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  assert (select roster_changed from public.staff_list_checkins(v_ev) where registration_id = v_r1), 'roster change flagged';
  assert (select guardian_consent from public.staff_list_checkins(v_ev) where registration_id = v_r1), 'guardian consent recorded';
  reset role;
  assert (select ign from pmmc.players where registration_id = v_r1 and slot = 4) = 'Alpha4b', 'roster synced into registration';
  set local role authenticated;
  perform public.staff_ack_roster(v_r1);
  assert not (select roster_changed from public.staff_list_checkins(v_ev) where registration_id = v_r1), 'ack clears flag';

  -- 9. Event with 2 slots now has 2 approved -> third captain gets EVENT_FULL
  set local role service_role;
  perform public.svc_captain_create(v_c3, '93000003', 'CapThree', 'capthree');
  set local role authenticated;
  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  perform public.staff_approve_captain(v_c3);
  perform set_config('request.jwt.claim.sub', v_c3::text, true);
  perform public.captain_save_team('Charlie', 'CHR', '[{"ign":"C1","uid":"83000001"},{"ign":"C2","uid":"83000002"},{"ign":"C3","uid":"83000003"},{"ign":"C4","uid":"83000004"}]', 'all_adults');
  begin perform public.captain_register(v_ev, 'n1'); raise exception 'TEST_FAIL full';
  exception when others then assert sqlerrm like '%EVENT_FULL%', sqlerrm; end;

  -- 10. Release slot of a team that did not check in, promote another
  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  perform public.staff_release_slot(v_r2);
  assert (select status from public.staff_list_checkins(v_ev) where registration_id = v_r2) = 'waitlist', 'released to waitlist';
  begin perform public.staff_release_slot(v_r1); raise exception 'TEST_FAIL release checked-in';
  exception when others then assert sqlerrm like '%NOT_RELEASABLE%', sqlerrm; end;
  perform public.staff_promote(v_r2);
  assert (select checked_in_at is not null from public.staff_list_checkins(v_ev) where registration_id = v_r2), 'promoted training team counts as checked in';

  -- 11. After check-in closes, roster is locked and check-in refused
  reset role;
  update pmmc.events set checkin_opens_at = now() - interval '2 hours', checkin_closes_at = now() - interval '1 minute', start_at = now() + interval '5 minutes' where id = v_ev;
  set local role authenticated;
  perform set_config('request.jwt.claim.sub', v_c1::text, true);
  perform public.captain_save_team('Alpha', 'ALP', jsonb_set(v_roster, '{3,ign}', '"Alpha4c"'), 'minors_with_guardian');
  begin perform public.captain_check_in(v_ev); exception when others then assert sqlerrm like '%CHECKIN_CLOSED%' or sqlerrm like '%NOT_APPROVED%', sqlerrm; end;
  reset role;
  assert (select ign from pmmc.players where registration_id = v_r1 and slot = 4) = 'Alpha4b', 'locked roster not changed after check-in close';
  set local role authenticated;

  -- 12. Staff find/list captains + unlock; anon cannot see captains
  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  assert (select count(*) from public.staff_find_captains('capone')) = 1, 'staff find captain';
  assert (select count(*) from public.staff_find_captains('')) >= 2, 'staff list all captains';
  set local role anon;
  begin perform public.staff_find_captains('cap'); raise exception 'TEST_FAIL anon find';
  exception when insufficient_privilege then null; end;
  begin perform public.staff_find_captains(''); raise exception 'TEST_FAIL anon list';
  exception when insufficient_privilege then null; end;

  -- 13. Withdraw = archive (row kept), and the team can register again
  set local role authenticated;
  perform set_config('request.jwt.claim.sub', v_c3::text, true);
  begin perform public.captain_withdraw(v_ev); raise exception 'TEST_FAIL withdraw unregistered';
  exception when others then assert sqlerrm like '%NOT_REGISTERED%', sqlerrm; end;
  v_r3 := public.captain_register(v_tour, 'n1');
  perform public.captain_withdraw(v_tour);
  reset role;
  assert (select withdrawn_at is not null and status = 'rejected' from pmmc.registrations where id = v_r3), 'withdrawn registration archived, not deleted';
  set local role authenticated;
  perform set_config('request.jwt.claim.sub', v_c3::text, true);
  assert public.captain_register(v_tour, 'n1') <> v_r3, 're-register after withdraw creates a new registration';

  -- 14. Archive captain: login data kept, captain functions refused, in-game ID freed for a new account
  set local role service_role;
  assert public.svc_captain_archive(v_c2, v_admin) = '92000002', 'archive returns uid';
  assert not public.svc_uid_taken('92000002'), 'archived uid is free';
  assert public.svc_captain_user('92000002') is null, 'archived captain not found for login';
  perform public.svc_captain_create(gen_random_uuid(), '92000002', 'RealOwner', 'realowner');
  begin perform public.svc_captain_restore(v_c2); raise exception 'TEST_FAIL restore over active uid';
  exception when others then assert sqlerrm like '%UID_TAKEN%', sqlerrm; end;
  set local role authenticated;
  perform set_config('request.jwt.claim.sub', v_c2::text, true);
  begin perform public.captain_dashboard(); raise exception 'TEST_FAIL archived captain';
  exception when others then assert sqlerrm like '%NOT_CAPTAIN%', sqlerrm; end;
  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  assert (select count(*) from public.staff_find_captains('captwo') where archived_at is not null) = 1, 'staff still sees archived captain';
  reset role;
  assert (select count(*) from pmmc.registrations where team_id = (select id from pmmc.teams where captain_id = v_c2)) >= 1, 'archived captain registrations kept';

  -- 15. Refuse a pending sign-up = archive with reason 'refused'; ID freed; restore brings it back as pending
  set local role service_role;
  perform public.svc_captain_create(v_c4, '94000004', 'CapFour', 'capfour');
  begin perform public.svc_captain_refuse(v_c1, v_admin); raise exception 'TEST_FAIL refuse approved';
  exception when others then assert sqlerrm like '%NOT_PENDING%', sqlerrm; end;
  assert public.svc_captain_refuse(v_c4, v_admin) = '94000004', 'refuse returns uid';
  assert not public.svc_uid_taken('94000004'), 'refused uid is free';
  assert public.svc_captain_status('94000004') is null, 'refused account cannot log in';
  begin perform public.svc_captain_refuse(v_c4, v_admin); raise exception 'TEST_FAIL refuse twice';
  exception when others then assert sqlerrm like '%NOT_PENDING%', sqlerrm; end;
  reset role;
  assert (select archive_reason = 'refused' and archived_at is not null from pmmc.captains where user_id = v_c4), 'refused row kept';
  set local role authenticated;
  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  assert (select archive_reason from public.staff_find_captains('capfour')) = 'refused', 'staff sees refused';
  set local role service_role;
  assert public.svc_captain_restore(v_c4) = '94000004', 'restore refused';
  assert public.svc_captain_status('94000004') = 'pending', 'restored refused account is pending again';

  raise notice 'ALL CAPTAIN TESTS PASSED';
end $$;
rollback;
