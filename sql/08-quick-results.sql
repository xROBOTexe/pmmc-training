-- PMMC: quick lobby + text results (like the old Tournament Command). Safe & re-runnable.
-- Run AFTER 05, 06 and 07. (Re-running 03 or 05 later undoes parts of this file: run 08 again after them.)
--
-- 1. staff_prepare_lobby(event): for an event with no stages/groups (Trainings), builds ONE "Lobby" stage and group
--    from the approved teams, numbered as a slot list (first slot chosen by staff). Re-running it adds newly approved
--    teams and removes teams that are no longer approved and have no result yet. Existing slots are kept.
-- 2. staff_set_slot(group, team, slot): change a slot number (swaps with the team holding that slot).
-- 3. Team kills: a result can carry team kills only (pasted text, old app style) when no per-player kills are entered.
--    Standings, match details and checks count them. Top fraggers still use per-player kills only.
-- 4. Publishing a TRAINING match allows no-shows and gaps (e.g. rank 9 missing, a slot that did not play).
--    Tournaments keep the strict rule: every team in the group placed exactly 1..N.

-- ============================================================ 1. Columns
alter table pmmc.group_teams add column if not exists slot int null;
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'group_teams_slot_check') then
    alter table pmmc.group_teams add constraint group_teams_slot_check check (slot is null or slot between 1 and 100);
  end if;
end $$;
create unique index if not exists group_teams_slot_unique on pmmc.group_teams (group_id, slot) where slot is not null;

alter table pmmc.match_results add column if not exists team_kills int null;
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'match_results_team_kills_check') then
    alter table pmmc.match_results add constraint match_results_team_kills_check check (team_kills is null or team_kills between 0 and 99);
  end if;
end $$;

-- ============================================================ 2. Kills = per-player kills, else team kills
create or replace view pmmc.v_team_match as
select
  m.id as match_id,
  m.stage_id,
  m.group_id,
  m.match_number,
  m.status as match_status,
  mr.registration_id,
  r.team_name,
  r.team_tag,
  mr.placement,
  pmmc.placement_points(mr.placement) as placement_pts,
  coalesce(nullif(pk.k, 0), pmmc.kill_points(mr.team_kills), 0)::int as kills,
  (pmmc.placement_points(mr.placement) + coalesce(nullif(pk.k, 0), pmmc.kill_points(mr.team_kills), 0))::int as total_pts
from pmmc.matches m
join pmmc.match_results mr on mr.match_id = m.id
join pmmc.registrations r on r.id = mr.registration_id
left join lateral (
  select sum(pmmc.kill_points(k.kills))::int as k
  from pmmc.player_kills k
  join pmmc.players pl on pl.id = k.player_id
  where k.match_id = m.id and pl.registration_id = mr.registration_id
) pk on true;

revoke all on pmmc.v_team_match from public, anon, authenticated;

-- ============================================================ 3. Lobby from the approved teams
create or replace function public.staff_prepare_lobby(p_event text, p_first_slot int default 1) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_type text; v_stage uuid; v_group uuid; v_n_st int; v_n_gr int; v_next int; r record; v_count int;
begin
  if not pmmc.is_staff() then raise exception 'NOT_STAFF'; end if;
  if p_first_slot is null or p_first_slot not between 1 and 50 then raise exception 'BAD_SLOT'; end if;
  select type into v_type from pmmc.events where id = p_event;
  if v_type is null then raise exception 'NO_SUCH_EVENT'; end if;

  perform pg_advisory_xact_lock(hashtext('pmmc_lobby:' || p_event));

  select count(*) into v_n_st from pmmc.stages where event_id = p_event;
  if v_n_st > 1 then raise exception 'USE_GROUPS'; end if;
  if v_n_st = 0 then
    insert into pmmc.stages (event_id, stage_order, name, teams_per_group, qualify_top_n)
    values (p_event, 1, 'Lobby', 25, 0) returning id into v_stage;
  else
    select id into v_stage from pmmc.stages where event_id = p_event;
  end if;
  if exists (select 1 from pmmc.stages where id = v_stage and closed_at is not null) then raise exception 'STAGE_CLOSED'; end if;

  select count(*) into v_n_gr from pmmc.groups where stage_id = v_stage;
  if v_n_gr > 1 then raise exception 'USE_GROUPS'; end if;
  if v_n_gr = 0 then
    insert into pmmc.groups (stage_id, name, published) values (v_stage, 'Lobby', true) returning id into v_group;
  else
    select id into v_group from pmmc.groups where stage_id = v_stage;
    update pmmc.groups set published = true where id = v_group;
  end if;

  -- teams no longer approved and without any result in this lobby leave it (registration itself is kept)
  delete from pmmc.group_teams gt
  using pmmc.registrations reg
  where gt.group_id = v_group and reg.id = gt.registration_id and reg.status <> 'approved'
    and not exists (select 1 from pmmc.match_results mr join pmmc.matches m on m.id = mr.match_id
                    where m.group_id = v_group and mr.registration_id = gt.registration_id);

  -- add approved teams not yet in the lobby
  insert into pmmc.group_teams (group_id, stage_id, registration_id)
  select v_group, v_stage, reg.id from pmmc.registrations reg
  where reg.event_id = p_event and reg.status = 'approved'
    and not exists (select 1 from pmmc.group_teams gt where gt.stage_id = v_stage and gt.registration_id = reg.id);

  select count(*) into v_count from pmmc.group_teams where group_id = v_group;
  if v_count > 25 then raise exception 'LOBBY_FULL'; end if;

  -- number teams that have no slot yet: checked-in first, then by approval/registration time
  for r in
    select gt.id from pmmc.group_teams gt join pmmc.registrations reg on reg.id = gt.registration_id
    where gt.group_id = v_group and gt.slot is null
    order by reg.checked_in_at nulls last, reg.reviewed_at nulls last, reg.created_at
  loop
    select min(s) into v_next from generate_series(p_first_slot, p_first_slot + 60) s
    where not exists (select 1 from pmmc.group_teams x where x.group_id = v_group and x.slot = s);
    update pmmc.group_teams set slot = v_next where id = r.id;
  end loop;

  perform pmmc.log_audit('lobby.prepare', p_event, null, jsonb_build_object('group_id', v_group, 'teams', v_count));
  return jsonb_build_object('stage_id', v_stage, 'group_id', v_group, 'teams', (
    select coalesce(jsonb_agg(jsonb_build_object('registration_id', reg.id, 'slot', gt.slot,
             'team_name', reg.team_name, 'team_tag', reg.team_tag) order by gt.slot), '[]'::jsonb)
    from pmmc.group_teams gt join pmmc.registrations reg on reg.id = gt.registration_id
    where gt.group_id = v_group));
end $$;

create or replace function public.staff_set_slot(p_group uuid, p_registration uuid, p_slot int) returns void
language plpgsql security definer set search_path = '' as $$
declare v_old int; v_other uuid;
begin
  if not pmmc.is_staff() then raise exception 'NOT_STAFF'; end if;
  if p_slot is null or p_slot not between 1 and 100 then raise exception 'BAD_SLOT'; end if;
  select slot into v_old from pmmc.group_teams where group_id = p_group and registration_id = p_registration;
  if not found then raise exception 'WRONG_TEAM'; end if;
  if v_old = p_slot then return; end if;
  select registration_id into v_other from pmmc.group_teams where group_id = p_group and slot = p_slot;
  update pmmc.group_teams set slot = null where group_id = p_group and registration_id = p_registration;
  if v_other is not null then
    update pmmc.group_teams set slot = v_old where group_id = p_group and registration_id = v_other;
  end if;
  update pmmc.group_teams set slot = p_slot where group_id = p_group and registration_id = p_registration;
  perform pmmc.log_audit('lobby.set_slot', p_registration::text, jsonb_build_object('slot', v_old), jsonb_build_object('slot', p_slot));
end $$;

-- ============================================================ 4. Results editor: slots + team kills
create or replace function public.results_get(p_match uuid) returns jsonb
language plpgsql security definer set search_path = '' stable as $$
declare
  v_m pmmc.matches%rowtype;
  v_teams jsonb;
  v_type text;
begin
  if not pmmc.is_staff() then raise exception 'NOT_STAFF'; end if;
  select * into v_m from pmmc.matches where id = p_match;
  if not found then raise exception 'NO_SUCH_MATCH'; end if;
  select e.type into v_type from pmmc.stages s join pmmc.events e on e.id = s.event_id where s.id = v_m.stage_id;

  select coalesce(jsonb_agg(jsonb_build_object(
    'registration_id', r.id,
    'team_name', r.team_name,
    'team_tag', r.team_tag,
    'slot', gt.slot,
    'placement', mr.placement,
    'team_kills', mr.team_kills,
    'players', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'player_id', pl.id,
        'slot', pl.slot,
        'ign', pl.ign,
        'kills', coalesce(pk.kills, 0)
      ) order by pl.slot), '[]'::jsonb)
      from pmmc.players pl
      left join pmmc.player_kills pk on pk.match_id = v_m.id and pk.player_id = pl.id
      where pl.registration_id = r.id
    )
  ) order by gt.slot nulls last, r.team_name), '[]'::jsonb)
  into v_teams
  from pmmc.group_teams gt
  join pmmc.registrations r on r.id = gt.registration_id
  left join pmmc.match_results mr on mr.match_id = v_m.id and mr.registration_id = r.id
  where gt.group_id = v_m.group_id;

  return jsonb_build_object(
    'match', jsonb_build_object(
      'id', v_m.id, 'stage_id', v_m.stage_id, 'group_id', v_m.group_id,
      'match_number', v_m.match_number, 'map_name', v_m.map_name, 'status', v_m.status,
      'event_type', v_type
    ),
    'teams', v_teams
  );
end $$;

create or replace function public.results_save_draft(p_match uuid, p_rows jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_m pmmc.matches%rowtype;
  v_row jsonb;
  v_pl jsonb;
  v_reg uuid;
  v_place int;
  v_pid uuid;
  v_kills int;
  v_tk int;
  v_sum int;
begin
  if not pmmc.is_staff() then raise exception 'NOT_STAFF'; end if;
  select * into v_m from pmmc.matches where id = p_match;
  if not found then raise exception 'NO_SUCH_MATCH'; end if;
  if v_m.status = 'published' then raise exception 'MATCH_PUBLISHED'; end if;
  if p_rows is null or jsonb_typeof(p_rows) <> 'array' then raise exception 'BAD_ROWS'; end if;

  delete from pmmc.player_kills where match_id = p_match;
  delete from pmmc.match_results where match_id = p_match;

  for v_row in select * from jsonb_array_elements(p_rows) loop
    v_reg := (v_row ->> 'registration_id')::uuid;
    v_place := (v_row ->> 'placement')::int;
    v_tk := (v_row ->> 'team_kills')::int;
    if not exists (select 1 from pmmc.group_teams where group_id = v_m.group_id and registration_id = v_reg) then
      raise exception 'WRONG_TEAM';
    end if;
    v_sum := 0;
    if jsonb_typeof(v_row -> 'players') = 'array' then
      for v_pl in select * from jsonb_array_elements(v_row -> 'players') loop
        v_pid := (v_pl ->> 'player_id')::uuid;
        v_kills := coalesce((v_pl ->> 'kills')::int, 0);
        if v_kills not between 0 and 30 then raise exception 'BAD_KILLS'; end if;
        if not exists (select 1 from pmmc.players where id = v_pid and registration_id = v_reg) then
          raise exception 'WRONG_PLAYER';
        end if;
        insert into pmmc.player_kills (match_id, player_id, kills) values (p_match, v_pid, v_kills);
        v_sum := v_sum + v_kills;
      end loop;
    end if;
    if v_tk is not null and v_tk not between 0 and 99 then raise exception 'BAD_KILLS'; end if;
    if v_place is not null then
      -- team kills are kept only when no per-player kills were entered
      insert into pmmc.match_results (match_id, registration_id, placement, team_kills)
      values (p_match, v_reg, v_place, case when v_sum = 0 and coalesce(v_tk, 0) > 0 then v_tk end);
    end if;
  end loop;

  perform pmmc.log_audit('results.save_draft', p_match::text, null, jsonb_build_object('teams', jsonb_array_length(p_rows)));
exception
  when unique_violation then raise exception 'DUP_PLACEMENT_OR_TEAM';
  when check_violation then raise exception 'BAD_KILLS';
end $$;

-- ============================================================ 5. Publish: Trainings allow no-shows and gaps
create or replace function public.results_publish(p_match uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_m pmmc.matches%rowtype;
  v_n int;
  v_res_cnt int;
  v_min_p int;
  v_max_p int;
  v_dist_p int;
  v_tot_kills int;
  v_lobby_players int;
  v_type text;
begin
  if not pmmc.is_staff() then raise exception 'NOT_STAFF'; end if;
  if exists (select 1 from pmmc.matches m join pmmc.stages s on s.id = m.stage_id
             where m.id = p_match and s.closed_at is not null) then
    raise exception 'STAGE_CLOSED';
  end if;
  select * into v_m from pmmc.matches where id = p_match;
  if not found then raise exception 'NO_SUCH_MATCH'; end if;
  select e.type into v_type from pmmc.stages s join pmmc.events e on e.id = s.event_id where s.id = v_m.stage_id;

  select count(*) into v_n from pmmc.group_teams where group_id = v_m.group_id;
  if v_n = 0 then raise exception 'EMPTY_GROUP'; end if;

  if exists (
    select 1 from pmmc.match_results mr
    where mr.match_id = p_match
      and not exists (select 1 from pmmc.group_teams gt where gt.group_id = v_m.group_id and gt.registration_id = mr.registration_id)
  ) then
    raise exception 'WRONG_TEAM';
  end if;

  select count(*), min(placement), max(placement), count(distinct placement)
  into v_res_cnt, v_min_p, v_max_p, v_dist_p
  from pmmc.match_results where match_id = p_match;

  if v_type = 'training' then
    -- no-shows and gaps allowed (teams outside the platform can take a rank); each rank used once
    if v_res_cnt = 0 or v_dist_p <> v_res_cnt or v_min_p < 1 or v_max_p > 25 then
      raise exception 'BAD_PLACEMENTS';
    end if;
  elsif v_res_cnt <> v_n or v_dist_p <> v_n or v_min_p <> 1 or v_max_p <> v_n then
    raise exception 'BAD_PLACEMENTS';
  end if;

  if exists (
    select 1 from pmmc.player_kills pk
    join pmmc.players pl on pl.id = pk.player_id
    where pk.match_id = p_match
      and (pk.kills not between 0 and 30
           or not exists (select 1 from pmmc.group_teams gt where gt.group_id = v_m.group_id and gt.registration_id = pl.registration_id))
  ) then
    raise exception 'BAD_KILLS';
  end if;

  select coalesce(sum(v.kills), 0) into v_tot_kills from pmmc.v_team_match v where v.match_id = p_match;
  select count(*) into v_lobby_players
  from pmmc.players pl
  join pmmc.group_teams gt on gt.registration_id = pl.registration_id
  where gt.group_id = v_m.group_id;

  -- a training lobby can hold teams from outside the platform: allow up to a full 100-player lobby there
  if v_tot_kills > greatest(case when v_type = 'training' then 99 else v_lobby_players - 1 end, 0) then
    raise exception 'TOO_MANY_KILLS';
  end if;

  update pmmc.matches set status = 'published', published_by = auth.uid(), published_at = now()
  where id = p_match;

  perform pmmc.log_audit('results.publish', p_match::text, null, jsonb_build_object('teams', v_res_cnt, 'kills', v_tot_kills));
end $$;

-- ============================================================ 6. Grants (staff functions check the role inside)
do $$ declare f text; begin
  foreach f in array array['public.staff_prepare_lobby(text,integer)', 'public.staff_set_slot(uuid,uuid,integer)',
                           'public.results_get(uuid)', 'public.results_save_draft(uuid,jsonb)', 'public.results_publish(uuid)'] loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;
