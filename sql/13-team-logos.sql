-- Team logos for posters (Studio PSD template).
-- One logo per team NAME, reused across events. The logo files are static, in assets/logos/<logo_key>.webp.
-- Staff link a team to a logo; public standings and match results return logo_key.
-- Safe & re-runnable. Run in Supabase SQL Editor after 12-slotlist-dup-tag-fix.sql.

-- 1. Normalised team key: lower case, letters and digits only ("Z1' GIRLS" -> "z1girls")
create or replace function pmmc.team_key(p_name text) returns text
language sql immutable set search_path = '' as $$
  select lower(regexp_replace(coalesce(p_name, ''), '[^[:alnum:]]+', '', 'g'));
$$;
revoke all on function pmmc.team_key(text) from public, anon, authenticated;

-- 2. Mapping table (RLS on, no policies: only SECURITY DEFINER functions read or write it)
create table if not exists pmmc.team_logos (
  name_key   text primary key check (name_key <> ''),
  team_name  text not null,
  logo_key   text not null check (logo_key ~ '^[a-z0-9_]{1,80}$'),
  updated_by uuid null,
  updated_at timestamptz not null default now()
);
alter table pmmc.team_logos enable row level security;
revoke all on table pmmc.team_logos from public, anon, authenticated;

-- 3. Staff: set or clear a team's logo (empty / null logo clears the link)
create or replace function public.staff_set_team_logo(p_team_name text, p_logo_key text) returns void
language plpgsql security definer set search_path = '' as $$
declare v_key text := pmmc.team_key(p_team_name); v_old text; v_logo text := nullif(trim(coalesce(p_logo_key, '')), '');
begin
  if not pmmc.is_staff() then raise exception 'NOT_STAFF'; end if;
  if v_key = '' then raise exception 'NO_TEAM_NAME'; end if;
  if v_logo is not null and v_logo !~ '^[a-z0-9_]{1,80}$' then raise exception 'BAD_LOGO_KEY'; end if;
  select logo_key into v_old from pmmc.team_logos where name_key = v_key;
  if v_logo is null then
    delete from pmmc.team_logos where name_key = v_key;
  else
    insert into pmmc.team_logos (name_key, team_name, logo_key, updated_by, updated_at)
    values (v_key, trim(p_team_name), v_logo, auth.uid(), now())
    on conflict (name_key) do update set team_name = excluded.team_name, logo_key = excluded.logo_key,
      updated_by = excluded.updated_by, updated_at = now();
  end if;
  perform pmmc.log_audit('team.logo', v_key, jsonb_build_object('logo_key', v_old), jsonb_build_object('logo_key', v_logo));
end $$;

-- 4. Public standings + match results now also return logo_key (null when not linked)
drop function if exists public.pmmc_public_standings(uuid);
create or replace function public.pmmc_public_standings(p_stage uuid)
returns table (
  group_id uuid, group_name text, team_name text, team_tag text,
  matches_played bigint, wwcd bigint, placement_pts bigint, kills bigint, total_pts bigint,
  logo_key text
)
language sql security definer set search_path = '' stable as $$
  select s.group_id, s.group_name, s.team_name, s.team_tag,
    s.matches_played, s.wwcd, s.placement_pts, s.kills, s.total_pts,
    tl.logo_key
  from pmmc.stage_standings(p_stage, null) s
  left join pmmc.team_logos tl on tl.name_key = pmmc.team_key(s.team_name)
  where exists (
    select 1 from pmmc.matches m
    join pmmc.stages st on st.id = m.stage_id
    join pmmc.events e on e.id = st.event_id and e.is_public = true
    where m.stage_id = p_stage and m.status = 'published'
  );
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
      'logo_key', (select tl.logo_key from pmmc.team_logos tl where tl.name_key = pmmc.team_key(v.team_name)),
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

-- 5. Grants
revoke all on function public.staff_set_team_logo(text, text) from public, anon;
grant execute on function public.staff_set_team_logo(text, text) to authenticated;
revoke all on function public.pmmc_public_standings(uuid) from public;
grant execute on function public.pmmc_public_standings(uuid) to anon, authenticated;
revoke all on function public.pmmc_public_match(uuid) from public;
grant execute on function public.pmmc_public_match(uuid) to anon, authenticated;
