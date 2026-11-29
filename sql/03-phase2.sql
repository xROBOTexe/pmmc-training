-- PMMC Phase 2: matches, results, PMGC standings, public results RPCs, PMCI advancement.
-- Safe & re-runnable: never drops tables. Run in Supabase SQL Editor after 02-phase1.sql.

-- 1. Tables
create table if not exists pmmc.matches (
  id           uuid primary key default gen_random_uuid(),
  stage_id     uuid not null references pmmc.stages(id) on delete cascade,
  group_id     uuid not null references pmmc.groups(id) on delete cascade,
  match_number int not null check (match_number >= 1),
  map_name     text not null default '',
  status       text not null default 'draft' check (status in ('draft', 'published')),
  published_by uuid null,
  published_at timestamptz null,
  created_at   timestamptz not null default now(),
  unique (stage_id, group_id, match_number)
);
alter table pmmc.matches enable row level security;

create table if not exists pmmc.match_results (
  id              uuid primary key default gen_random_uuid(),
  match_id        uuid not null references pmmc.matches(id) on delete cascade,
  registration_id uuid not null references pmmc.registrations(id) on delete cascade,
  placement       int not null check (placement >= 1),
  unique (match_id, registration_id),
  unique (match_id, placement)
);
alter table pmmc.match_results enable row level security;

create table if not exists pmmc.player_kills (
  id        uuid primary key default gen_random_uuid(),
  match_id  uuid not null references pmmc.matches(id) on delete cascade,
  player_id uuid not null references pmmc.players(id) on delete cascade,
  kills     int not null default 0 check (kills between 0 and 30),
  unique (match_id, player_id)
);
alter table pmmc.player_kills enable row level security;

create table if not exists pmmc.qualifications (
  id              uuid primary key default gen_random_uuid(),
  final_event_id  text not null references pmmc.events(id) on delete cascade,
  registration_id uuid not null references pmmc.registrations(id) on delete cascade,
  from_stage_id   uuid null references pmmc.stages(id) on delete set null,
  reason          text not null default 'auto' check (reason in ('auto', 'manual')),
  created_at      timestamptz not null default now(),
  unique (final_event_id, registration_id)
);
alter table pmmc.qualifications enable row level security;

-- 2. Single source of truth for PMGC points rules
create or replace function pmmc.placement_points(p int) returns int
language sql immutable as $$
  select case p
    when 1 then 10
    when 2 then 6
    when 3 then 5
    when 4 then 4
    when 5 then 3
    when 6 then 2
    when 7 then 1
    when 8 then 1
    else 0
  end;
$$;

create or replace function pmmc.kill_points(k int) returns int
language sql immutable as $$
  select coalesce(k, 0) * 1;
$$;

revoke all on function pmmc.placement_points(int) from public, anon, authenticated;
revoke all on function pmmc.kill_points(int) from public, anon, authenticated;

-- 3. Views & standings function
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
  coalesce((
    select sum(pmmc.kill_points(pk.kills))
    from pmmc.player_kills pk
    join pmmc.players pl on pl.id = pk.player_id
    where pk.match_id = m.id and pl.registration_id = mr.registration_id
  ), 0)::int as kills,
  (
    pmmc.placement_points(mr.placement) + coalesce((
      select sum(pmmc.kill_points(pk.kills))
      from pmmc.player_kills pk
      join pmmc.players pl on pl.id = pk.player_id
      where pk.match_id = m.id and pl.registration_id = mr.registration_id
    ), 0)
  )::int as total_pts
from pmmc.matches m
join pmmc.match_results mr on mr.match_id = m.id
join pmmc.registrations r on r.id = mr.registration_id;

revoke all on pmmc.v_team_match from public, anon, authenticated;

create or replace function pmmc.stage_standings(p_stage uuid, p_group uuid default null)
returns table (
  group_id uuid, group_name text, registration_id uuid, team_name text, team_tag text,
  matches_played bigint, wwcd bigint, placement_pts bigint, kills bigint, total_pts bigint,
  last_match_placement int
)
language sql security definer set search_path = '' stable as $$
  with pub as (
    select v.*
    from pmmc.v_team_match v
    where v.stage_id = p_stage
      and v.match_status = 'published'
      and (p_group is null or v.group_id = p_group)
  ),
  last_m as (
    select distinct on (p.group_id, p.registration_id)
      p.group_id, p.registration_id, p.placement
    from pub p
    order by p.group_id, p.registration_id, p.match_number desc
  )
  select
    g.id as group_id,
    g.name as group_name,
    r.id as registration_id,
    r.team_name,
    r.team_tag,
    count(p.match_id) as matches_played,
    count(*) filter (where p.placement = 1) as wwcd,
    coalesce(sum(p.placement_pts), 0)::bigint as placement_pts,
    coalesce(sum(p.kills), 0)::bigint as kills,
    coalesce(sum(p.total_pts), 0)::bigint as total_pts,
    lm.placement as last_match_placement
  from pmmc.groups g
  join pmmc.group_teams gt on gt.group_id = g.id
  join pmmc.registrations r on r.id = gt.registration_id
  left join pub p on p.group_id = g.id and p.registration_id = r.id
  left join last_m lm on lm.group_id = g.id and lm.registration_id = r.id
  where g.stage_id = p_stage and (p_group is null or g.id = p_group)
  group by g.id, g.name, r.id, r.team_name, r.team_tag, lm.placement
  order by total_pts desc, wwcd desc, placement_pts desc, kills desc, coalesce(lm.placement, 999) asc, r.team_name asc;
$$;
revoke all on function pmmc.stage_standings(uuid, uuid) from public, anon, authenticated;

-- 4. Helper: register qualified team into final event if not already present
create or replace function pmmc.enroll_qualified_team(p_final text, p_src_reg uuid) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_src pmmc.registrations%rowtype;
  v_existing uuid;
  v_new uuid;
begin
  select * into v_src from pmmc.registrations where id = p_src_reg;
  if not found then raise exception 'NO_SUCH_TEAM'; end if;

  select id into v_existing from pmmc.registrations
  where event_id = p_final and (lower(team_name) = lower(v_src.team_name) or upper(team_tag) = upper(v_src.team_tag))
  limit 1;
  if v_existing is not null then
    update pmmc.registrations set status = 'approved' where id = v_existing;
    return v_existing;
  end if;

  insert into pmmc.registrations (event_id, team_name, team_tag, status)
  values (p_final, v_src.team_name, v_src.team_tag, 'approved')
  returning id into v_new;

  insert into pmmc.players (registration_id, event_id, slot, ign, uid)
  select v_new, p_final, slot, ign, uid from pmmc.players where registration_id = p_src_reg;

  return v_new;
end $$;
revoke all on function pmmc.enroll_qualified_team(text, uuid) from public, anon, authenticated;

-- 5. Helper: PMCI automatic stage advancement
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

      -- Skip if exact registration already qualified for this final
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

-- 6. Staff RPCs for matches, results & qualifications
create or replace function public.staff_list_matches(p_stage uuid, p_group uuid)
returns table (id uuid, match_number int, map_name text, status text, published_at timestamptz)
language plpgsql security definer set search_path = '' stable as $$
begin
  if not pmmc.is_staff() then raise exception 'NOT_STAFF'; end if;
  return query
  select m.id, m.match_number, m.map_name, m.status, m.published_at
  from pmmc.matches m
  where m.stage_id = p_stage and m.group_id = p_group
  order by m.match_number;
end $$;

create or replace function public.staff_create_match(
  p_stage uuid, p_group uuid, p_match_number int, p_map_name text default ''
) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v_id uuid;
begin
  if not pmmc.is_staff() then raise exception 'NOT_STAFF'; end if;
  if p_match_number is null or p_match_number < 1 then raise exception 'BAD_MATCH_NUMBER'; end if;
  if not exists (select 1 from pmmc.groups where id = p_group and stage_id = p_stage) then
    raise exception 'NO_SUCH_GROUP';
  end if;
  insert into pmmc.matches (stage_id, group_id, match_number, map_name)
  values (p_stage, p_group, p_match_number, trim(coalesce(p_map_name, '')))
  returning id into v_id;
  perform pmmc.log_audit('match.create', v_id::text, null,
    jsonb_build_object('stage_id', p_stage, 'group_id', p_group, 'match_number', p_match_number));
  return v_id;
exception when unique_violation then
  raise exception 'MATCH_EXISTS';
end $$;

create or replace function public.results_get(p_match uuid) returns jsonb
language plpgsql security definer set search_path = '' stable as $$
declare
  v_m pmmc.matches%rowtype;
  v_teams jsonb;
begin
  if not pmmc.is_staff() then raise exception 'NOT_STAFF'; end if;
  select * into v_m from pmmc.matches where id = p_match;
  if not found then raise exception 'NO_SUCH_MATCH'; end if;

  select coalesce(jsonb_agg(jsonb_build_object(
    'registration_id', r.id,
    'team_name', r.team_name,
    'team_tag', r.team_tag,
    'placement', mr.placement,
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
  ) order by coalesce(mr.placement, 999), r.team_name), '[]'::jsonb)
  into v_teams
  from pmmc.group_teams gt
  join pmmc.registrations r on r.id = gt.registration_id
  left join pmmc.match_results mr on mr.match_id = v_m.id and mr.registration_id = r.id
  where gt.group_id = v_m.group_id;

  return jsonb_build_object(
    'match', jsonb_build_object(
      'id', v_m.id, 'stage_id', v_m.stage_id, 'group_id', v_m.group_id,
      'match_number', v_m.match_number, 'map_name', v_m.map_name, 'status', v_m.status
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
    if not exists (select 1 from pmmc.group_teams where group_id = v_m.group_id and registration_id = v_reg) then
      raise exception 'WRONG_TEAM';
    end if;
    if v_place is not null then
      insert into pmmc.match_results (match_id, registration_id, placement)
      values (p_match, v_reg, v_place);
    end if;
    if jsonb_typeof(v_row -> 'players') = 'array' then
      for v_pl in select * from jsonb_array_elements(v_row -> 'players') loop
        v_pid := (v_pl ->> 'player_id')::uuid;
        v_kills := coalesce((v_pl ->> 'kills')::int, 0);
        if v_kills not between 0 and 30 then raise exception 'BAD_KILLS'; end if;
        if not exists (select 1 from pmmc.players where id = v_pid and registration_id = v_reg) then
          raise exception 'WRONG_PLAYER';
        end if;
        insert into pmmc.player_kills (match_id, player_id, kills) values (p_match, v_pid, v_kills);
      end loop;
    end if;
  end loop;

  perform pmmc.log_audit('results.save_draft', p_match::text, null, jsonb_build_object('teams', jsonb_array_length(p_rows)));
exception
  when unique_violation then raise exception 'DUP_PLACEMENT_OR_TEAM';
  when check_violation then raise exception 'BAD_KILLS';
end $$;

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

  -- Trigger PMCI auto-advancement when all groups have >= 1 published match and no draft matches remain in this stage
  if not exists (select 1 from pmmc.matches where stage_id = v_m.stage_id and status <> 'published')
     and not exists (
       select 1 from pmmc.groups g where g.stage_id = v_m.stage_id
         and not exists (select 1 from pmmc.matches m2 where m2.group_id = g.id and m2.status = 'published')
     ) then
    perform pmmc.advance_stage_to_final(v_m.stage_id);
  end if;
end $$;

create or replace function public.results_unpublish(p_match uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not pmmc.is_staff() then raise exception 'NOT_STAFF'; end if;
  if not exists (select 1 from pmmc.matches where id = p_match) then raise exception 'NO_SUCH_MATCH'; end if;
  update pmmc.matches set status = 'draft' where id = p_match;
  perform pmmc.log_audit('results.unpublish', p_match::text, jsonb_build_object('status', 'published'), jsonb_build_object('status', 'draft'));
end $$;

create or replace function public.qualifications_list(p_final text)
returns table (
  id uuid, final_event_id text, registration_id uuid, team_name text, team_tag text,
  from_stage_name text, reason text, created_at timestamptz
)
language plpgsql security definer set search_path = '' stable as $$
begin
  if not pmmc.is_staff() then raise exception 'NOT_STAFF'; end if;
  return query
  select q.id, q.final_event_id, q.registration_id, r.team_name, r.team_tag,
    coalesce(s.name, 'Manuel'), q.reason, q.created_at
  from pmmc.qualifications q
  join pmmc.registrations r on r.id = q.registration_id
  left join pmmc.stages s on s.id = q.from_stage_id
  where q.final_event_id = p_final
  order by q.created_at;
end $$;

create or replace function public.qualification_override(
  p_final text, p_remove_registration uuid default null, p_add_registration uuid default null
) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not pmmc.is_staff() then raise exception 'NOT_STAFF'; end if;
  if p_remove_registration is not null then
    delete from pmmc.qualifications where final_event_id = p_final and registration_id = p_remove_registration;
  end if;
  if p_add_registration is not null then
    insert into pmmc.qualifications (final_event_id, registration_id, from_stage_id, reason)
    values (p_final, p_add_registration, null, 'manual')
    on conflict (final_event_id, registration_id) do update set reason = 'manual';
    perform pmmc.enroll_qualified_team(p_final, p_add_registration);
  end if;
  perform pmmc.log_audit('qualification.override', p_final,
    jsonb_build_object('removed', p_remove_registration), jsonb_build_object('added', p_add_registration));
end $$;

-- 7. Public RPCs (anon + authenticated, published only, NEVER UIDs)
create or replace function public.pmmc_public_events()
returns table (id text, name text, type text, is_open boolean, stages jsonb)
language sql security definer set search_path = '' stable as $$
  select e.id, e.name, e.type, e.is_open,
    coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', s.id, 'stage_order', s.stage_order, 'name', s.name,
        'qualify_top_n', s.qualify_top_n, 'feeds_final_event_id', s.feeds_final_event_id
      ) order by s.stage_order)
      from pmmc.stages s where s.event_id = e.id
    ), '[]'::jsonb)
  from pmmc.events e
  order by e.created_at desc;
$$;

create or replace function public.pmmc_public_standings(p_stage uuid)
returns table (
  group_id uuid, group_name text, team_name text, team_tag text,
  matches_played bigint, wwcd bigint, placement_pts bigint, kills bigint, total_pts bigint
)
language sql security definer set search_path = '' stable as $$
  select s.group_id, s.group_name, s.team_name, s.team_tag,
    s.matches_played, s.wwcd, s.placement_pts, s.kills, s.total_pts
  from pmmc.stage_standings(p_stage, null) s
  where exists (select 1 from pmmc.matches m where m.stage_id = p_stage and m.status = 'published');
$$;

create or replace function public.pmmc_public_matches(p_stage uuid)
returns table (id uuid, group_id uuid, group_name text, match_number int, map_name text, published_at timestamptz)
language sql security definer set search_path = '' stable as $$
  select m.id, m.group_id, g.name, m.match_number, m.map_name, m.published_at
  from pmmc.matches m
  join pmmc.groups g on g.id = m.group_id
  where m.stage_id = p_stage and m.status = 'published'
  order by g.name, m.match_number;
$$;

create or replace function public.pmmc_public_match(p_match uuid) returns jsonb
language sql security definer set search_path = '' stable as $$
  select coalesce((
    select jsonb_agg(jsonb_build_object(
      'placement', v.placement,
      'team_name', v.team_name,
      'team_tag', v.team_tag,
      'placement_pts', v.placement_pts,
      'kills', v.kills,
      'total_pts', v.total_pts,
      'players', (
        select coalesce(jsonb_agg(jsonb_build_object('ign', pl.ign, 'kills', pk.kills) order by pk.kills desc, pl.slot), '[]'::jsonb)
        from pmmc.player_kills pk
        join pmmc.players pl on pl.id = pk.player_id
        where pk.match_id = v.match_id and pl.registration_id = v.registration_id
      )
    ) order by v.placement)
    from pmmc.v_team_match v
    where v.match_id = p_match and v.match_status = 'published'
  ), '[]'::jsonb);
$$;

create or replace function public.pmmc_public_top_fraggers(p_event text)
returns table (ign text, team_name text, team_tag text, kills bigint, matches_played bigint)
language sql security definer set search_path = '' stable as $$
  select pl.ign, r.team_name, r.team_tag,
    sum(pk.kills)::bigint as kills,
    count(distinct m.id)::bigint as matches_played
  from pmmc.player_kills pk
  join pmmc.matches m on m.id = pk.match_id and m.status = 'published'
  join pmmc.stages s on s.id = m.stage_id and s.event_id = p_event
  join pmmc.players pl on pl.id = pk.player_id
  join pmmc.registrations r on r.id = pl.registration_id
  group by pl.id, pl.ign, r.team_name, r.team_tag
  order by kills desc, matches_played asc, pl.ign asc
  limit 10;
$$;

create or replace function public.pmmc_public_qualified(p_final text)
returns table (team_name text, team_tag text, from_stage_name text, reason text, created_at timestamptz)
language sql security definer set search_path = '' stable as $$
  select r.team_name, r.team_tag, coalesce(s.name, 'Manuel'), q.reason, q.created_at
  from pmmc.qualifications q
  join pmmc.registrations r on r.id = q.registration_id
  left join pmmc.stages s on s.id = q.from_stage_id
  where q.final_event_id = p_final
  order by q.created_at;
$$;

-- Grants
do $$ declare f text; begin
  foreach f in array array[
    'public.staff_list_matches(uuid,uuid)',
    'public.staff_create_match(uuid,uuid,int,text)',
    'public.results_get(uuid)',
    'public.results_save_draft(uuid,jsonb)',
    'public.results_publish(uuid)',
    'public.results_unpublish(uuid)',
    'public.qualifications_list(text)',
    'public.qualification_override(text,uuid,uuid)'
  ] loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;

  foreach f in array array[
    'public.pmmc_public_events()',
    'public.pmmc_public_standings(uuid)',
    'public.pmmc_public_matches(uuid)',
    'public.pmmc_public_match(uuid)',
    'public.pmmc_public_top_fraggers(text)',
    'public.pmmc_public_qualified(text)'
  ] loop
    execute format('revoke all on function %s from public', f);
    execute format('grant execute on function %s to anon, authenticated', f);
  end loop;
end $$;
