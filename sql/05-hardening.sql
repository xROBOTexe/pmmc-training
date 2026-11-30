-- PMMC 05: hardening for public registration. Safe & re-runnable. Run in Supabase SQL Editor AFTER 02, 03, 04.
-- Part A changes register_training. Part B fixes PMCI qualification (see below).
--   1. EVENT_FULL now counts APPROVED teams, not pending ones, so fake pending registrations can no longer
--      fill an event and block real squads. Pending + waitlist requests are capped at max(2 x slots, 20).
--   2. Registrations for the same event are processed one at a time (no double-booking of the last slot).
-- Everything else in register_training (validation, duplicate UID checks, consent log) is unchanged.

drop function if exists public.register_training(text, text, text, jsonb, boolean, text);
create or replace function public.register_training(
  p_event text, p_team text, p_tag text, p_players jsonb, p_adults boolean, p_notice text
) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_open boolean; v_max int; v_cnt int; v_pend int; v_reg uuid;
  v_team text := trim(coalesce(p_team, ''));
  v_tag  text := upper(trim(coalesce(p_tag, '')));
  v_n    int  := coalesce(jsonb_array_length(p_players), 0);
  v_uids text[] := '{}';
  v_i    int;
  v_p    jsonb;
  v_ign  text;
  v_uid  text;
begin
  -- one registration at a time per event (prevents two teams taking the last slot together)
  perform pg_advisory_xact_lock(hashtext('pmmc_reg:' || coalesce(p_event, '')));
  select (is_open and registration_open), max_teams into v_open, v_max from pmmc.events where id = p_event;
  if v_open is null or not v_open then raise exception 'EVENT_CLOSED'; end if;
  if not coalesce(p_adults, false) then raise exception 'NOT_ADULT'; end if;
  if char_length(v_team) not between 2 and 30 or char_length(v_tag) not between 2 and 6 or v_tag ~ '[[:space:]<>]' then raise exception 'BAD_TEAM'; end if;
  if v_n not between 4 and 6 then raise exception 'BAD_PLAYERS'; end if;

  -- Only APPROVED teams fill the event. Pending/waitlist requests are capped so nobody can
  -- flood the event with fake pending teams and block real squads (anti-spam brake).
  select count(*) filter (where status = 'approved'),
         count(*) filter (where status in ('pending', 'waitlist'))
    into v_cnt, v_pend
    from pmmc.registrations where event_id = p_event;
  if v_cnt >= v_max then raise exception 'EVENT_FULL'; end if;
  if v_pend >= greatest(v_max * 2, 20) then raise exception 'EVENT_FULL'; end if;

  if exists (
    select 1 from pmmc.registrations
    where event_id = p_event and status <> 'rejected'
      and (lower(team_name) = lower(v_team) or upper(team_tag) = v_tag)
  ) then
    raise exception 'TEAM_TAKEN';
  end if;

  for v_i in 0..(v_n - 1) loop
    v_p := p_players -> v_i;
    v_ign := trim(coalesce(v_p ->> 'ign', ''));
    v_uid := trim(coalesce(v_p ->> 'uid', ''));
    if char_length(v_ign) not between 2 and 20 or v_uid !~ '^[0-9]{5,12}$' then
      raise exception 'BAD_PLAYER:%', (v_i + 1);
    end if;
    if v_uid = any(v_uids) then raise exception 'DUP_UID_IN_FORM'; end if;
    if exists (
      select 1 from pmmc.players pl
      join pmmc.registrations r on r.id = pl.registration_id
      where r.event_id = p_event and r.status <> 'rejected' and pl.uid = v_uid
    ) then
      raise exception 'UID_TAKEN:%', v_uid;
    end if;
    v_uids := array_append(v_uids, v_uid);
  end loop;

  insert into pmmc.registrations (event_id, team_name, team_tag, status)
  values (p_event, v_team, v_tag, 'pending')
  returning id into v_reg;

  for v_i in 0..(v_n - 1) loop
    v_p := p_players -> v_i;
    insert into pmmc.players (registration_id, event_id, slot, ign, uid)
    values (v_reg, p_event, v_i + 1, trim(v_p ->> 'ign'), trim(v_p ->> 'uid'));
  end loop;

  begin
    insert into pmmc.consent_log (registration_id, notice_version, confirmed_adults)
    values (v_reg, coalesce(p_notice, ''), true);
  exception when undefined_table or undefined_column then null;
  end;

  return v_reg;
end $$;

revoke all on function public.register_training(text, text, text, jsonb, boolean, text) from public;
grant execute on function public.register_training(text, text, text, jsonb, boolean, text) to anon, authenticated;

-- ===================================================================================
-- PMCI qualification fix
--   Before: top N qualified after EVERY published match, and teams already qualified did not count,
--           so each publish added N more teams (Week 1 with 3 matches -> 12 qualified instead of 4).
--   Now:    staff close a stage when it is finished; closing qualifies the final top N once.
--           Publishing into a closed stage is blocked. Admins can reopen a stage.
-- ===================================================================================
alter table pmmc.stages add column if not exists closed_at timestamptz null;
alter table pmmc.stages add column if not exists closed_by uuid null;

create or replace function pmmc.advance_stage_to_final(p_stage uuid) returns int
language plpgsql security definer set search_path = '' as $$
declare
  v_st pmmc.stages%rowtype;
  v_grp record;
  v_row record;
  v_picked int;
  v_added int := 0;
  v_shared int;
begin
  select * into v_st from pmmc.stages where id = p_stage;
  if v_st.id is null or v_st.qualify_top_n <= 0 or v_st.feeds_final_event_id is null then
    return 0;
  end if;

  for v_grp in select id, name from pmmc.groups where stage_id = p_stage order by name loop
    v_picked := 0;
    for v_row in select * from pmmc.stage_standings(p_stage, v_grp.id) loop
      exit when v_picked >= v_st.qualify_top_n;

      -- Already qualified FROM THIS STAGE: counts toward this group's quota (makes the function idempotent).
      if exists (
        select 1 from pmmc.qualifications q
        where q.final_event_id = v_st.feeds_final_event_id and q.registration_id = v_row.registration_id
          and q.from_stage_id = p_stage
      ) then
        v_picked := v_picked + 1;
        continue;
      end if;
      -- Already qualified from ANOTHER stage (or manually): skip, the slot goes to the next team.
      if exists (
        select 1 from pmmc.qualifications q
        where q.final_event_id = v_st.feeds_final_event_id and q.registration_id = v_row.registration_id
      ) then
        continue;
      end if;

      -- PMCI 3-of-4 main UIDs rule: skip if >= 3 of slots 1..4 match any already-qualified team for this final
      select coalesce(max(cnt), 0) into v_shared from (
        select count(distinct pl_new.uid) as cnt
        from pmmc.players pl_new
        join pmmc.players pl_old on pl_old.uid = pl_new.uid and pl_old.slot between 1 and 4
        join pmmc.qualifications q on q.registration_id = pl_old.registration_id and q.final_event_id = v_st.feeds_final_event_id
        where pl_new.registration_id = v_row.registration_id and pl_new.slot between 1 and 4
        group by q.registration_id
      ) s;
      if v_shared >= 3 then
        continue;
      end if;

      insert into pmmc.qualifications (final_event_id, registration_id, from_stage_id, reason)
      values (v_st.feeds_final_event_id, v_row.registration_id, p_stage, 'auto')
      on conflict (final_event_id, registration_id) do nothing;

      perform pmmc.enroll_qualified_team(v_st.feeds_final_event_id, v_row.registration_id);
      v_picked := v_picked + 1;
      v_added := v_added + 1;
    end loop;
  end loop;

  perform pmmc.log_audit('stage.advance', p_stage::text, null,
    jsonb_build_object('final_event_id', v_st.feeds_final_event_id, 'qualified_added', v_added));
  return v_added;
end $$;
revoke all on function pmmc.advance_stage_to_final(uuid) from public, anon, authenticated;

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
begin
  if not pmmc.is_staff() then raise exception 'NOT_STAFF'; end if;
  if exists (select 1 from pmmc.matches m join pmmc.stages s on s.id = m.stage_id
             where m.id = p_match and s.closed_at is not null) then
    raise exception 'STAGE_CLOSED';
  end if;
  select * into v_m from pmmc.matches where id = p_match;
  if not found then raise exception 'NO_SUCH_MATCH'; end if;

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

  if v_res_cnt <> v_n or v_dist_p <> v_n or v_min_p <> 1 or v_max_p <> v_n then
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

  select coalesce(sum(kills), 0) into v_tot_kills from pmmc.player_kills where match_id = p_match;
  select count(*) into v_lobby_players
  from pmmc.players pl
  join pmmc.group_teams gt on gt.registration_id = pl.registration_id
  where gt.group_id = v_m.group_id;

  if v_tot_kills > greatest(v_lobby_players - 1, 0) then
    raise exception 'TOO_MANY_KILLS';
  end if;

  update pmmc.matches set status = 'published', published_by = auth.uid(), published_at = now()
  where id = p_match;

  perform pmmc.log_audit('results.publish', p_match::text, null, jsonb_build_object('teams', v_n, 'kills', v_tot_kills));

end $$;

drop function if exists public.staff_list_stages(text);
create or replace function public.staff_list_stages(p_event text)
returns table (
  id uuid, event_id text, stage_order int, name text, teams_per_group int,
  qualify_top_n int, feeds_final_event_id text, has_published_groups boolean, closed_at timestamptz
)
language plpgsql security definer set search_path = '' stable as $$
begin
  if not pmmc.is_staff() then raise exception 'NOT_STAFF'; end if;
  return query
  select s.id, s.event_id, s.stage_order, s.name, s.teams_per_group, s.qualify_top_n, s.feeds_final_event_id,
    exists(select 1 from pmmc.groups g where g.stage_id = s.id and g.published), s.closed_at
  from pmmc.stages s where s.event_id = p_event order by s.stage_order;
end $$;

create or replace function public.staff_close_stage(p_stage uuid) returns int
language plpgsql security definer set search_path = '' as $$
declare v_added int;
begin
  if not pmmc.is_staff() then raise exception 'NOT_STAFF'; end if;
  if not exists (select 1 from pmmc.stages where id = p_stage) then raise exception 'NO_SUCH_STAGE'; end if;
  if exists (select 1 from pmmc.matches where stage_id = p_stage and status <> 'published') then
    raise exception 'DRAFT_MATCHES_LEFT';
  end if;
  if not exists (select 1 from pmmc.matches where stage_id = p_stage and status = 'published') then
    raise exception 'NO_PUBLISHED_MATCHES';
  end if;
  update pmmc.stages set closed_at = coalesce(closed_at, now()), closed_by = coalesce(closed_by, auth.uid()) where id = p_stage;
  v_added := pmmc.advance_stage_to_final(p_stage);
  perform pmmc.log_audit('stage.close', p_stage::text, null, jsonb_build_object('qualified_added', v_added));
  return v_added;
end $$;

create or replace function public.staff_reopen_stage(p_stage uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not pmmc.is_admin() then raise exception 'NOT_ADMIN'; end if;
  update pmmc.stages set closed_at = null, closed_by = null where id = p_stage;
  if not found then raise exception 'NO_SUCH_STAGE'; end if;
  perform pmmc.log_audit('stage.reopen', p_stage::text, null, null);
end $$;

do $$ declare f text; begin
  foreach f in array array['public.staff_list_stages(text)', 'public.results_publish(uuid)',
                           'public.staff_close_stage(uuid)', 'public.staff_reopen_stage(uuid)'] loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;
