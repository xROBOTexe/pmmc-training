-- Event visibility: hide test/old events from public pages by default.
-- Safe & re-runnable: alters existing table cleanly, updates RPCs. Run in Supabase SQL Editor.

-- 1. Add events.is_public (default false = hidden until staff makes it public)
alter table pmmc.events add column if not exists is_public boolean not null default false;
update pmmc.events set is_public = false where id in ('test-9804', 'pmmc1-71ea', 'training-01');

-- 2. Staff list & toggle visibility
drop function if exists public.staff_list_events();
create or replace function public.staff_list_events()
returns table (
  id text, name text, type text, is_open boolean, is_public boolean, registration_open boolean,
  max_teams int, teams bigint, pending_teams bigint, approved_teams bigint, created_at timestamptz
)
language plpgsql security definer set search_path = '' stable as $$
begin
  if not pmmc.is_staff() then raise exception 'NOT_STAFF'; end if;
  return query
  select e.id, e.name, e.type, e.is_open, e.is_public, e.registration_open, e.max_teams,
    (select count(*) from pmmc.registrations r where r.event_id = e.id),
    (select count(*) from pmmc.registrations r where r.event_id = e.id and r.status = 'pending'),
    (select count(*) from pmmc.registrations r where r.event_id = e.id and r.status = 'approved'),
    e.created_at
  from pmmc.events e order by e.created_at desc;
end $$;

create or replace function public.staff_set_event_public(p_event text, p_public boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare v_old boolean;
begin
  if not pmmc.is_staff() then raise exception 'NOT_STAFF'; end if;
  select is_public into v_old from pmmc.events where id = p_event;
  if not found then raise exception 'NO_SUCH_EVENT'; end if;
  update pmmc.events set is_public = coalesce(p_public, false) where id = p_event;
  perform pmmc.log_audit('event.visibility', p_event,
    jsonb_build_object('is_public', v_old),
    jsonb_build_object('is_public', coalesce(p_public, false)));
end $$;

-- 3. Public RPCs (anon + authenticated, public events only, published only, NEVER UIDs)
create or replace function public.pmmc_public_groups(p_event text)
returns table (
  stage_id uuid, stage_name text, stage_order int,
  group_id uuid, group_name text, team_name text, team_tag text
)
language sql security definer set search_path = '' stable as $$
  select s.id, s.name, s.stage_order, g.id, g.name, r.team_name, r.team_tag
  from pmmc.stages s
  join pmmc.events e on e.id = s.event_id and e.is_public = true
  join pmmc.groups g on g.stage_id = s.id and g.published = true
  join pmmc.group_teams gt on gt.group_id = g.id
  join pmmc.registrations r on r.id = gt.registration_id
  where s.event_id = p_event
  order by s.stage_order, g.name, r.team_name;
$$;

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
  where e.is_public = true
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
  where exists (
    select 1 from pmmc.matches m
    join pmmc.stages st on st.id = m.stage_id
    join pmmc.events e on e.id = st.event_id and e.is_public = true
    where m.stage_id = p_stage and m.status = 'published'
  );
$$;

create or replace function public.pmmc_public_matches(p_stage uuid)
returns table (id uuid, group_id uuid, group_name text, match_number int, map_name text, published_at timestamptz)
language sql security definer set search_path = '' stable as $$
  select m.id, m.group_id, g.name, m.match_number, m.map_name, m.published_at
  from pmmc.matches m
  join pmmc.stages st on st.id = m.stage_id
  join pmmc.events e on e.id = st.event_id and e.is_public = true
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
      and exists (
        select 1 from pmmc.matches m
        join pmmc.stages st on st.id = m.stage_id
        join pmmc.events e on e.id = st.event_id and e.is_public = true
        where m.id = p_match
      )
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
  join pmmc.events e on e.id = s.event_id and e.is_public = true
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
  join pmmc.events e on e.id = q.final_event_id and e.is_public = true
  join pmmc.registrations r on r.id = q.registration_id
  left join pmmc.stages s on s.id = q.from_stage_id
  where q.final_event_id = p_final
  order by q.created_at;
$$;

-- 4. Grants
do $$ declare f text; begin
  foreach f in array array[
    'public.staff_list_events()',
    'public.staff_set_event_public(text,boolean)'
  ] loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;

  foreach f in array array[
    'public.pmmc_public_groups(text)',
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
