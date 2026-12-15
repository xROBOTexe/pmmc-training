-- PMCI registration (rules from "Rulebook PMCI Morocco" + the PMCI registration form):
--   per player: in-game name, ID, device, nationality, account level.
--   PMCI events (ruleset = 'pmci'): >= 3 Moroccan players, every player account level >= 50,
--   no company / country / PUBG trademark in team name or tag, no roster change after registration.
-- Safe & re-runnable. Run in Supabase SQL Editor after 13-team-logos.sql.

-- 1. Columns
alter table pmmc.events add column if not exists ruleset text not null default 'standard';
alter table pmmc.events drop constraint if exists events_ruleset_check;
alter table pmmc.events add constraint events_ruleset_check check (ruleset in ('standard', 'pmci'));
alter table pmmc.team_players add column if not exists nationality text null;
alter table pmmc.team_players add column if not exists device text null;
alter table pmmc.team_players add column if not exists account_level int null;
alter table pmmc.players add column if not exists nationality text null;
alter table pmmc.players add column if not exists device text null;
alter table pmmc.players add column if not exists account_level int null;

-- 2. Team validation: same as before + optional player details (nationality code, device, level 1-100)
create or replace function pmmc.validate_team(p_name text, p_tag text, p_players jsonb) returns void
language plpgsql security definer set search_path = '' immutable as $$
declare v_n int := coalesce(jsonb_array_length(p_players), 0); v_i int; v_ign text; v_uid text; v_uids text[] := '{}';
  v_nat text; v_dev text; v_lvl text;
begin
  if char_length(trim(coalesce(p_name, ''))) not between 2 and 30 then raise exception 'BAD_TEAM'; end if;
  if char_length(trim(coalesce(p_tag, ''))) not between 2 and 6 or trim(p_tag) ~ '[[:space:]<>]' then raise exception 'BAD_TEAM'; end if;
  if v_n not between 4 and 6 then raise exception 'BAD_PLAYERS'; end if;
  for v_i in 0..(v_n - 1) loop
    v_ign := trim(coalesce(p_players -> v_i ->> 'ign', ''));
    v_uid := trim(coalesce(p_players -> v_i ->> 'uid', ''));
    v_nat := trim(coalesce(p_players -> v_i ->> 'nationality', ''));
    v_dev := trim(coalesce(p_players -> v_i ->> 'device', ''));
    v_lvl := trim(coalesce(p_players -> v_i ->> 'account_level', ''));
    if char_length(v_ign) not between 2 and 20 or v_uid !~ '^[0-9]{5,12}$' then
      raise exception 'BAD_PLAYER:%', (v_i + 1);
    end if;
    if (v_nat <> '' and v_nat !~ '^[A-Z]{2}$') or char_length(v_dev) > 40 or v_dev ~ '[<>]'
       or (v_lvl <> '' and (v_lvl !~ '^[0-9]{1,3}$' or v_lvl::int not between 1 and 100)) then
      raise exception 'BAD_PLAYER:%', (v_i + 1);
    end if;
    if v_uid = any(v_uids) then raise exception 'DUP_UID_IN_FORM'; end if;
    v_uids := array_append(v_uids, v_uid);
  end loop;
end $$;

-- 3. PMCI checks for one team (empty array = OK). Used at registration and by staff.
create or replace function pmmc.pmci_issues(p_name text, p_tag text, p_players jsonb) returns text[]
language plpgsql security definer set search_path = '' immutable as $$
declare v_out text[] := '{}'; v_n int := coalesce(jsonb_array_length(p_players), 0); v_ma int := 0; v_i int; v_p jsonb;
  v_txt text := lower(coalesce(p_name, '') || ' ' || coalesce(p_tag, ''));
begin
  for v_i in 0..(v_n - 1) loop
    v_p := p_players -> v_i;
    if coalesce(v_p ->> 'nationality', '') = 'MA' then v_ma := v_ma + 1; end if;
    if coalesce(v_p ->> 'nationality', '') = '' or coalesce(v_p ->> 'device', '') = '' or coalesce(v_p ->> 'account_level', '') = '' then
      v_out := array_append(v_out, 'MISSING_DETAILS:' || (v_i + 1));
    elsif (v_p ->> 'account_level')::int < 50 then
      v_out := array_append(v_out, 'LEVEL_UNDER_50:' || (v_i + 1));
    end if;
  end loop;
  if v_ma < 3 then v_out := array_append(v_out, 'MOROCCANS_UNDER_3:' || v_ma); end if;
  if v_txt ~ '(pubg|tencent|krafton|proxima|level ?infinite|lightspeed|maroc|morocc|algeri|alger|tunis|egypt|iraq|saudi|sudan|libya|france|espan|spain)' then
    v_out := array_append(v_out, 'FORBIDDEN_NAME');
  end if;
  return v_out;
end $$;
revoke all on function pmmc.pmci_issues(text, text, jsonb) from public, anon, authenticated;

-- 4. PMCI rosters are locked once registered; other events unchanged
create or replace function pmmc.roster_editable(p_reg uuid) returns boolean
language sql security definer set search_path = '' stable as $$
  select exists (
    select 1 from pmmc.registrations r join pmmc.events e on e.id = r.event_id
    where r.id = p_reg and r.status <> 'rejected' and e.ruleset <> 'pmci'
      and not exists (select 1 from pmmc.match_results mr where mr.registration_id = r.id)
      and case when e.type = 'training'
               then e.checkin_closes_at is null or now() < e.checkin_closes_at
               else r.status in ('pending', 'waitlist') end
  );
$$;
revoke all on function pmmc.roster_editable(uuid) from public, anon, authenticated;

-- 5. Captain: dashboard returns the player details and the event ruleset
create or replace function public.captain_dashboard() returns jsonb
language plpgsql security definer set search_path = '' stable as $$
declare v_me pmmc.captains%rowtype; v_team pmmc.teams%rowtype; v_out jsonb;
begin
  if not pmmc.is_captain() then raise exception 'NOT_CAPTAIN'; end if;
  select * into v_me from pmmc.captains where user_id = auth.uid();
  select * into v_team from pmmc.teams where captain_id = v_me.user_id;

  v_out := jsonb_build_object(
    'captain', jsonb_build_object('game_uid', v_me.game_uid, 'ign', v_me.ign, 'discord', v_me.discord,
                                  'must_change_password', v_me.must_change_password),
    'team', case when v_team.id is null then null else jsonb_build_object(
      'id', v_team.id, 'name', v_team.name, 'tag', v_team.tag, 'age_status', v_team.age_status,
      'players', (select coalesce(jsonb_agg(jsonb_build_object('slot', tp.slot, 'ign', tp.ign, 'uid', tp.uid,
                    'nationality', tp.nationality, 'device', tp.device, 'account_level', tp.account_level) order by tp.slot), '[]'::jsonb)
                  from pmmc.team_players tp where tp.team_id = v_team.id)) end,
    'events', (
      select coalesce(jsonb_agg(x order by x->>'sort' desc), '[]'::jsonb) from (
        select jsonb_build_object(
          'sort', coalesce(e.start_at, e.created_at),
          'id', e.id, 'name', e.name, 'type', e.type, 'ruleset', e.ruleset,
          'registration_open', (e.is_open and e.registration_open),
          'start_at', e.start_at, 'checkin_opens_at', e.checkin_opens_at, 'checkin_closes_at', e.checkin_closes_at,
          'max_teams', e.max_teams,
          'registration', case when r.id is null then null else jsonb_build_object(
            'id', r.id, 'status', r.status, 'checked_in_at', r.checked_in_at,
            'roster_changed', r.roster_changed, 'roster_editable', pmmc.roster_editable(r.id)) end,
          'room', case when r.id is not null and pmmc.can_see_room(r.id) then (
            select jsonb_build_object('room_id', er.room_id, 'room_password', er.room_password, 'updated_at', er.updated_at)
            from pmmc.event_rooms er where er.event_id = e.id) else null end
        ) as x
        from pmmc.events e
        left join pmmc.registrations r on r.event_id = e.id and v_team.id is not null and r.team_id = v_team.id and r.withdrawn_at is null
        where (e.is_open and e.registration_open) or r.id is not null
      ) q
    )
  );
  return v_out;
end $$;

-- 6. Captain: save team with player details
create or replace function public.captain_save_team(p_name text, p_tag text, p_players jsonb, p_age text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_me uuid := auth.uid(); v_team uuid; v_name text := trim(coalesce(p_name, '')); v_tag text := trim(coalesce(p_tag, ''));
  v_n int; v_reg record; v_i int; v_uid text;
begin
  if not pmmc.is_captain() then raise exception 'NOT_CAPTAIN'; end if;
  if p_age not in ('all_adults', 'minors_with_guardian') then raise exception 'BAD_AGE'; end if;
  perform pmmc.validate_team(v_name, v_tag, p_players);
  v_n := jsonb_array_length(p_players);

  insert into pmmc.teams (captain_id, name, tag, age_status) values (v_me, v_name, v_tag, p_age)
  on conflict (captain_id) do update set name = excluded.name, tag = excluded.tag, age_status = excluded.age_status, updated_at = now()
  returning id into v_team;

  delete from pmmc.team_players where team_id = v_team;
  insert into pmmc.team_players (team_id, slot, ign, uid, nationality, device, account_level)
  select v_team, i + 1, trim(p_players -> i ->> 'ign'), trim(p_players -> i ->> 'uid'),
    nullif(trim(coalesce(p_players -> i ->> 'nationality', '')), ''),
    nullif(trim(coalesce(p_players -> i ->> 'device', '')), ''),
    nullif(trim(coalesce(p_players -> i ->> 'account_level', '')), '')::int
  from generate_series(0, v_n - 1) i;

  -- Push the new roster into every registration that can still be edited
  for v_reg in select r.id, r.event_id, r.status from pmmc.registrations r where r.team_id = v_team and r.withdrawn_at is null loop
    if not pmmc.roster_editable(v_reg.id) then continue; end if;
    for v_i in 0..(v_n - 1) loop
      v_uid := trim(p_players -> v_i ->> 'uid');
      if exists (select 1 from pmmc.players pl join pmmc.registrations r2 on r2.id = pl.registration_id
                 where r2.event_id = v_reg.event_id and r2.id <> v_reg.id and r2.status <> 'rejected' and pl.uid = v_uid) then
        raise exception 'UID_TAKEN:%', v_uid;
      end if;
    end loop;
    if exists (select 1 from pmmc.registrations r2 where r2.event_id = v_reg.event_id and r2.id <> v_reg.id and r2.status <> 'rejected'
               and (lower(r2.team_name) = lower(v_name) or upper(r2.team_tag) = upper(v_tag))) then
      raise exception 'TEAM_TAKEN';
    end if;
    delete from pmmc.players where registration_id = v_reg.id;
    insert into pmmc.players (registration_id, event_id, slot, ign, uid, nationality, device, account_level)
    select v_reg.id, v_reg.event_id, tp.slot, tp.ign, tp.uid, tp.nationality, tp.device, tp.account_level
    from pmmc.team_players tp where tp.team_id = v_team;
    update pmmc.registrations
      set team_name = v_name, team_tag = v_tag,
          roster_changed = roster_changed or v_reg.status = 'approved'
      where id = v_reg.id;
  end loop;
  perform pmmc.log_audit('captain.save_team', v_team::text, null, jsonb_build_object('name', v_name, 'tag', v_tag, 'players', v_n));
  return v_team;
end $$;

-- 7. Captain: register (PMCI events check the rules first)
create or replace function public.captain_register(p_event text, p_notice text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_team pmmc.teams%rowtype; v_open boolean; v_max int; v_cnt int; v_pend int; v_reg uuid; v_uid text; v_rules text; v_issues text[];
begin
  if not pmmc.is_captain() then raise exception 'NOT_CAPTAIN'; end if;
  select * into v_team from pmmc.teams where captain_id = auth.uid();
  if not found then raise exception 'NO_TEAM'; end if;
  perform pg_advisory_xact_lock(hashtext('pmmc_reg:' || coalesce(p_event, '')));

  select (is_open and registration_open), max_teams, ruleset into v_open, v_max, v_rules from pmmc.events where id = p_event;
  if v_open is null or not v_open then raise exception 'EVENT_CLOSED'; end if;
  if exists (select 1 from pmmc.registrations where event_id = p_event and team_id = v_team.id and withdrawn_at is null) then
    raise exception 'ALREADY_REGISTERED';
  end if;

  if v_rules = 'pmci' then
    select pmmc.pmci_issues(v_team.name, v_team.tag, coalesce(jsonb_agg(jsonb_build_object('nationality', tp.nationality, 'device', tp.device,
             'account_level', tp.account_level) order by tp.slot), '[]'::jsonb))
      into v_issues from pmmc.team_players tp where tp.team_id = v_team.id;
    if cardinality(v_issues) > 0 then raise exception 'PMCI_RULES:%', array_to_string(v_issues, ','); end if;
    if coalesce(p_notice, '') not like 'pmci-%' then raise exception 'PMCI_RULES:NOT_ACCEPTED'; end if;
  end if;

  select count(*) filter (where status = 'approved'), count(*) filter (where status in ('pending', 'waitlist'))
    into v_cnt, v_pend from pmmc.registrations where event_id = p_event;
  if v_cnt >= v_max or v_pend >= greatest(v_max * 2, 20) then raise exception 'EVENT_FULL'; end if;

  if exists (select 1 from pmmc.registrations where event_id = p_event and status <> 'rejected'
             and (lower(team_name) = lower(v_team.name) or upper(team_tag) = upper(v_team.tag))) then
    raise exception 'TEAM_TAKEN';
  end if;
  for v_uid in select uid from pmmc.team_players where team_id = v_team.id loop
    if exists (select 1 from pmmc.players pl join pmmc.registrations r on r.id = pl.registration_id
               where r.event_id = p_event and r.status <> 'rejected' and pl.uid = v_uid) then
      raise exception 'UID_TAKEN:%', v_uid;
    end if;
  end loop;

  insert into pmmc.registrations (event_id, team_name, team_tag, status, team_id)
  values (p_event, v_team.name, v_team.tag, 'pending', v_team.id) returning id into v_reg;
  insert into pmmc.players (registration_id, event_id, slot, ign, uid, nationality, device, account_level)
  select v_reg, p_event, slot, ign, uid, nationality, device, account_level from pmmc.team_players where team_id = v_team.id;
  insert into pmmc.consent_log (registration_id, notice_version, confirmed_adults, guardian_consent)
  values (v_reg, coalesce(p_notice, ''), v_team.age_status = 'all_adults', v_team.age_status = 'minors_with_guardian');

  perform pmmc.log_audit('captain.register', v_reg::text, null, jsonb_build_object('event', p_event, 'team', v_team.name));
  return v_reg;
end $$;

-- 8. Staff: set an event's ruleset, and check every PMCI registration of an event
create or replace function public.staff_set_event_ruleset(p_event text, p_ruleset text) returns void
language plpgsql security definer set search_path = '' as $$
declare v_old text;
begin
  if not pmmc.is_staff() then raise exception 'NOT_STAFF'; end if;
  if p_ruleset not in ('standard', 'pmci') then raise exception 'BAD_RULESET'; end if;
  select ruleset into v_old from pmmc.events where id = p_event;
  if not found then raise exception 'NO_SUCH_EVENT'; end if;
  update pmmc.events set ruleset = p_ruleset where id = p_event;
  perform pmmc.log_audit('event.ruleset', p_event, jsonb_build_object('ruleset', v_old), jsonb_build_object('ruleset', p_ruleset));
end $$;

create or replace function public.staff_pmci_check(p_event text)
returns table (registration_id uuid, team_name text, team_tag text, status text, players int, moroccans int, min_level int, issues text[], details jsonb)
language plpgsql security definer set search_path = '' stable as $$
begin
  if not pmmc.is_staff() then raise exception 'NOT_STAFF'; end if;
  return query
  select r.id, r.team_name, r.team_tag, r.status,
    count(p.id)::int, (count(p.id) filter (where p.nationality = 'MA'))::int, min(p.account_level)::int,
    pmmc.pmci_issues(r.team_name, r.team_tag, coalesce(jsonb_agg(jsonb_build_object('nationality', p.nationality, 'device', p.device,
      'account_level', p.account_level) order by p.slot) filter (where p.id is not null), '[]'::jsonb)),
    coalesce(jsonb_agg(jsonb_build_object('slot', p.slot, 'ign', p.ign, 'uid', p.uid, 'nationality', p.nationality,
      'device', p.device, 'account_level', p.account_level) order by p.slot) filter (where p.id is not null), '[]'::jsonb)
  from pmmc.registrations r
  left join pmmc.players p on p.registration_id = r.id and p.withdrawn_at is null
  where r.event_id = p_event and r.withdrawn_at is null
  group by r.id, r.team_name, r.team_tag, r.status, r.created_at
  order by r.created_at;
end $$;

-- staff_list_events also returns the ruleset
drop function if exists public.staff_list_events();
create or replace function public.staff_list_events()
returns table (
  id text, name text, type text, is_open boolean, is_public boolean, registration_open boolean,
  max_teams int, teams bigint, pending_teams bigint, approved_teams bigint, created_at timestamptz, ruleset text
)
language plpgsql security definer set search_path = '' stable as $$
begin
  if not pmmc.is_staff() then raise exception 'NOT_STAFF'; end if;
  return query
  select e.id, e.name, e.type, e.is_open, e.is_public, e.registration_open, e.max_teams,
    (select count(*) from pmmc.registrations r where r.event_id = e.id),
    (select count(*) from pmmc.registrations r where r.event_id = e.id and r.status = 'pending'),
    (select count(*) from pmmc.registrations r where r.event_id = e.id and r.status = 'approved'),
    e.created_at, e.ruleset
  from pmmc.events e order by e.created_at desc;
end $$;

-- 9. Grants
do $$ declare f text; begin
  foreach f in array array['public.staff_set_event_ruleset(text,text)', 'public.staff_pmci_check(text)', 'public.staff_list_events()',
                           'public.captain_dashboard()', 'public.captain_save_team(text,text,jsonb,text)', 'public.captain_register(text,text)'] loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;
