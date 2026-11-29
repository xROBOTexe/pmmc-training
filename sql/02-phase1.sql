-- PMMC Phase 1 (staff core): roles, events, stages, team approvals, groups, audit log.
-- Safe & re-runnable: alters existing tables, never drops data. Run in Supabase SQL Editor.

create schema if not exists pmmc;

-- 1. Staff table + role column
create table if not exists pmmc.staff (
  user_id  uuid primary key,
  email    text,
  added_at timestamptz not null default now()
);
alter table pmmc.staff add column if not exists role text not null default 'organiser';
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'staff_role_check') then
    alter table pmmc.staff add constraint staff_role_check check (role in ('admin', 'organiser'));
  end if;
end $$;
alter table pmmc.staff enable row level security;

create or replace function pmmc.is_staff() returns boolean
language sql security definer set search_path = '' stable as $$
  select exists (select 1 from pmmc.staff s where s.user_id = auth.uid());
$$;

create or replace function pmmc.is_admin() returns boolean
language sql security definer set search_path = '' stable as $$
  select exists (select 1 from pmmc.staff s where s.user_id = auth.uid() and s.role = 'admin');
$$;

revoke all on function pmmc.is_staff() from public, anon, authenticated;
revoke all on function pmmc.is_admin() from public, anon, authenticated;

-- 2. Events: add type + registration_open, keep is_open working
alter table pmmc.events add column if not exists type text not null default 'training';
alter table pmmc.events add column if not exists registration_open boolean not null default true;
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'events_type_check') then
    alter table pmmc.events add constraint events_type_check check (type in ('training', 'tournament'));
  end if;
end $$;
update pmmc.events set registration_open = is_open where registration_open is distinct from is_open;

-- 3. Stages (tournaments + default Lobby stage for trainings)
create table if not exists pmmc.stages (
  id                   uuid primary key default gen_random_uuid(),
  event_id             text not null references pmmc.events(id) on delete cascade,
  stage_order          int not null check (stage_order >= 1),
  name                 text not null,
  teams_per_group      int not null default 16 check (teams_per_group between 2 and 32),
  qualify_top_n        int not null default 0 check (qualify_top_n >= 0),
  feeds_final_event_id text null references pmmc.events(id) on delete set null,
  created_at           timestamptz not null default now(),
  unique (event_id, stage_order)
);
alter table pmmc.stages enable row level security;

-- 4. Registrations: add status, reviewed_by, reviewed_at (existing rows become 'approved')
do $$ begin
  if not exists (
    select 1 from information_schema.columns
    where table_schema = 'pmmc' and table_name = 'registrations' and column_name = 'status'
  ) then
    alter table pmmc.registrations add column status text not null default 'pending';
    update pmmc.registrations set status = 'approved';
  end if;
end $$;
alter table pmmc.registrations add column if not exists reviewed_by uuid null;
alter table pmmc.registrations add column if not exists reviewed_at timestamptz null;
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'registrations_status_check') then
    alter table pmmc.registrations add constraint registrations_status_check
      check (status in ('pending', 'approved', 'rejected', 'waitlist'));
  end if;
end $$;
-- Note: status default 'pending' ensures public.register_training inserts new teams as 'pending'.

-- 4b. Allow up to 6 players (4 starters + 2 optional subs) and Unicode clan tags/IGNs
do $$
declare c record;
begin
  for c in
    select conname from pg_constraint
    where conrelid = 'pmmc.players'::regclass and contype = 'c'
      and pg_get_constraintdef(oid) ilike '%slot%'
  loop
    execute format('alter table pmmc.players drop constraint %I', c.conname);
  end loop;
  alter table pmmc.players add constraint players_slot_check check (slot between 1 and 6);

  for c in
    select conname from pg_constraint
    where conrelid = 'pmmc.registrations'::regclass and contype = 'c'
      and pg_get_constraintdef(oid) ilike '%team_tag%'
  loop
    execute format('alter table pmmc.registrations drop constraint %I', c.conname);
  end loop;
end $$;

drop function if exists public.register_training(text, text, text, jsonb, boolean, text);
create or replace function public.register_training(
  p_event text, p_team text, p_tag text, p_players jsonb, p_adults boolean, p_notice text
) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_open boolean; v_max int; v_cnt int; v_reg uuid;
  v_team text := trim(coalesce(p_team, ''));
  v_tag  text := upper(trim(coalesce(p_tag, '')));
  v_n    int  := coalesce(jsonb_array_length(p_players), 0);
  v_uids text[] := '{}';
  v_i    int;
  v_p    jsonb;
  v_ign  text;
  v_uid  text;
begin
  select (is_open and registration_open), max_teams into v_open, v_max from pmmc.events where id = p_event;
  if v_open is null or not v_open then raise exception 'EVENT_CLOSED'; end if;
  if not coalesce(p_adults, false) then raise exception 'NOT_ADULT'; end if;
  if char_length(v_team) not between 2 and 30 or char_length(v_tag) not between 2 and 6 or v_tag ~ '[[:space:]<>]' then raise exception 'BAD_TEAM'; end if;
  if v_n not between 4 and 6 then raise exception 'BAD_PLAYERS'; end if;

  select count(*) into v_cnt from pmmc.registrations where event_id = p_event and status in ('pending', 'approved');
  if v_cnt >= v_max then raise exception 'EVENT_FULL'; end if;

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

-- 5. Groups & group_teams (unique per stage)
create table if not exists pmmc.groups (
  id         uuid primary key default gen_random_uuid(),
  stage_id   uuid not null references pmmc.stages(id) on delete cascade,
  name       text not null,
  published  boolean not null default false,
  created_at timestamptz not null default now(),
  unique (stage_id, name)
);
alter table pmmc.groups enable row level security;

create table if not exists pmmc.group_teams (
  id              uuid primary key default gen_random_uuid(),
  group_id        uuid not null references pmmc.groups(id) on delete cascade,
  stage_id        uuid not null references pmmc.stages(id) on delete cascade,
  registration_id uuid not null references pmmc.registrations(id) on delete cascade,
  unique (stage_id, registration_id)
);
alter table pmmc.group_teams enable row level security;

-- 6. Audit log + helper
create table if not exists pmmc.audit_log (
  id        bigint generated always as identity primary key,
  at        timestamptz not null default now(),
  user_id   uuid null,
  action    text not null,
  target    text not null,
  old_value jsonb null,
  new_value jsonb null
);
alter table pmmc.audit_log enable row level security;

create or replace function pmmc.log_audit(
  p_action text, p_target text, p_old jsonb default null, p_new jsonb default null
) returns void
language sql security definer set search_path = '' as $$
  insert into pmmc.audit_log (user_id, action, target, old_value, new_value)
  values (auth.uid(), p_action, p_target, p_old, p_new);
$$;
revoke all on function pmmc.log_audit(text, text, jsonb, jsonb) from public, anon, authenticated;

-- 7. Staff RPCs (authenticated, role checked inside)
drop function if exists public.staff_whoami();
create or replace function public.staff_whoami() returns text
language sql security definer set search_path = '' stable as $$
  select s.role from pmmc.staff s where s.user_id = auth.uid();
$$;

drop function if exists public.staff_list_events();
create or replace function public.staff_list_events()
returns table (
  id text, name text, type text, is_open boolean, registration_open boolean,
  max_teams int, teams bigint, pending_teams bigint, approved_teams bigint, created_at timestamptz
)
language plpgsql security definer set search_path = '' stable as $$
begin
  if not pmmc.is_staff() then raise exception 'NOT_STAFF'; end if;
  return query
  select e.id, e.name, e.type, e.is_open, e.registration_open, e.max_teams,
    (select count(*) from pmmc.registrations r where r.event_id = e.id),
    (select count(*) from pmmc.registrations r where r.event_id = e.id and r.status = 'pending'),
    (select count(*) from pmmc.registrations r where r.event_id = e.id and r.status = 'approved'),
    e.created_at
  from pmmc.events e order by e.created_at desc;
end $$;

drop function if exists public.staff_create_event(text, int);
create or replace function public.staff_create_event(p_type text, p_name text, p_max int) returns text
language plpgsql security definer set search_path = '' as $$
declare v_id text;
begin
  if not pmmc.is_staff() then raise exception 'NOT_STAFF'; end if;
  if p_type not in ('training', 'tournament') then raise exception 'BAD_TYPE'; end if;
  if char_length(trim(coalesce(p_name, ''))) not between 3 and 60 then raise exception 'BAD_NAME'; end if;
  if p_max is null or p_max not between 1 and 500 then raise exception 'BAD_MAX'; end if;
  v_id := trim(both '-' from regexp_replace(lower(trim(p_name)), '[^a-z0-9]+', '-', 'g'));
  v_id := left(v_id, 40) || '-' || substr(md5(random()::text), 1, 4);
  insert into pmmc.events (id, name, type, is_open, registration_open, max_teams)
  values (v_id, trim(p_name), p_type, true, true, p_max);
  if p_type = 'training' then
    insert into pmmc.stages (event_id, stage_order, name, teams_per_group, qualify_top_n)
    values (v_id, 1, 'Lobby', least(greatest(p_max, 2), 32), 0);
  end if;
  perform pmmc.log_audit('event.create', v_id, null, jsonb_build_object('type', p_type, 'name', trim(p_name), 'max_teams', p_max));
  return v_id;
end $$;

create or replace function public.staff_set_event_open(p_event text, p_open boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare v_old boolean;
begin
  if not pmmc.is_staff() then raise exception 'NOT_STAFF'; end if;
  select is_open into v_old from pmmc.events where id = p_event;
  if not found then raise exception 'NO_SUCH_EVENT'; end if;
  update pmmc.events set is_open = p_open, registration_open = p_open where id = p_event;
  perform pmmc.log_audit('event.set_open', p_event, jsonb_build_object('is_open', v_old), jsonb_build_object('is_open', p_open));
end $$;

create or replace function public.staff_update_event(p_event text, p_name text, p_max int) returns void
language plpgsql security definer set search_path = '' as $$
declare v_old jsonb;
begin
  if not pmmc.is_staff() then raise exception 'NOT_STAFF'; end if;
  if char_length(trim(coalesce(p_name, ''))) not between 3 and 60 then raise exception 'BAD_NAME'; end if;
  if p_max is null or p_max not between 1 and 500 then raise exception 'BAD_MAX'; end if;
  select jsonb_build_object('name', name, 'max_teams', max_teams) into v_old from pmmc.events where id = p_event;
  if v_old is null then raise exception 'NO_SUCH_EVENT'; end if;
  update pmmc.events set name = trim(p_name), max_teams = p_max where id = p_event;
  perform pmmc.log_audit('event.update', p_event, v_old, jsonb_build_object('name', trim(p_name), 'max_teams', p_max));
end $$;

-- Stages (tournaments)
create or replace function public.staff_list_stages(p_event text)
returns table (
  id uuid, event_id text, stage_order int, name text, teams_per_group int,
  qualify_top_n int, feeds_final_event_id text, has_published_groups boolean
)
language plpgsql security definer set search_path = '' stable as $$
begin
  if not pmmc.is_staff() then raise exception 'NOT_STAFF'; end if;
  return query
  select s.id, s.event_id, s.stage_order, s.name, s.teams_per_group, s.qualify_top_n, s.feeds_final_event_id,
    exists(select 1 from pmmc.groups g where g.stage_id = s.id and g.published)
  from pmmc.stages s where s.event_id = p_event order by s.stage_order;
end $$;

create or replace function public.staff_create_stage(
  p_event text, p_order int, p_name text, p_teams_per_group int default 16,
  p_qualify_top_n int default 0, p_feeds_final_event_id text default null
) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v_type text; v_id uuid;
begin
  if not pmmc.is_staff() then raise exception 'NOT_STAFF'; end if;
  select type into v_type from pmmc.events where id = p_event;
  if v_type is null then raise exception 'NO_SUCH_EVENT'; end if;
  if v_type <> 'tournament' then raise exception 'NOT_TOURNAMENT'; end if;
  if char_length(trim(coalesce(p_name, ''))) not between 2 and 60 then raise exception 'BAD_NAME'; end if;
  insert into pmmc.stages (event_id, stage_order, name, teams_per_group, qualify_top_n, feeds_final_event_id)
  values (p_event, p_order, trim(p_name), coalesce(p_teams_per_group, 16), coalesce(p_qualify_top_n, 0), nullif(trim(coalesce(p_feeds_final_event_id, '')), ''))
  returning id into v_id;
  perform pmmc.log_audit('stage.create', v_id::text, null, jsonb_build_object('event_id', p_event, 'order', p_order, 'name', trim(p_name)));
  return v_id;
end $$;

create or replace function public.staff_update_stage(
  p_stage uuid, p_order int, p_name text, p_teams_per_group int,
  p_qualify_top_n int, p_feeds_final_event_id text default null
) returns void
language plpgsql security definer set search_path = '' as $$
declare v_type text; v_old jsonb;
begin
  if not pmmc.is_staff() then raise exception 'NOT_STAFF'; end if;
  select e.type, jsonb_build_object('order', s.stage_order, 'name', s.name, 'tpg', s.teams_per_group, 'top_n', s.qualify_top_n)
  into v_type, v_old
  from pmmc.stages s join pmmc.events e on e.id = s.event_id where s.id = p_stage;
  if v_type is null then raise exception 'NO_SUCH_STAGE'; end if;
  if v_type <> 'tournament' then raise exception 'NOT_TOURNAMENT'; end if;
  if char_length(trim(coalesce(p_name, ''))) not between 2 and 60 then raise exception 'BAD_NAME'; end if;
  update pmmc.stages
  set stage_order = p_order, name = trim(p_name), teams_per_group = p_teams_per_group,
      qualify_top_n = p_qualify_top_n, feeds_final_event_id = nullif(trim(coalesce(p_feeds_final_event_id, '')), '')
  where id = p_stage;
  perform pmmc.log_audit('stage.update', p_stage::text, v_old, jsonb_build_object('order', p_order, 'name', trim(p_name), 'tpg', p_teams_per_group, 'top_n', p_qualify_top_n));
end $$;

create or replace function public.staff_delete_stage(p_stage uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare v_type text; v_name text;
begin
  if not pmmc.is_staff() then raise exception 'NOT_STAFF'; end if;
  select e.type, s.name into v_type, v_name
  from pmmc.stages s join pmmc.events e on e.id = s.event_id where s.id = p_stage;
  if v_type is null then raise exception 'NO_SUCH_STAGE'; end if;
  if v_type <> 'tournament' then raise exception 'NOT_TOURNAMENT'; end if;
  if exists (select 1 from pmmc.groups where stage_id = p_stage and published) then
    raise exception 'GROUPS_PUBLISHED';
  end if;
  delete from pmmc.stages where id = p_stage;
  perform pmmc.log_audit('stage.delete', p_stage::text, jsonb_build_object('name', v_name), null);
end $$;

-- Teams
drop function if exists public.staff_list_registrations(text);
create or replace function public.staff_list_registrations(p_event text, p_status text default null)
returns table (
  registration_id uuid, team_name text, team_tag text, status text,
  registered_at timestamptz, slot int, ign text, uid text
)
language plpgsql security definer set search_path = '' stable as $$
begin
  if not pmmc.is_staff() then raise exception 'NOT_STAFF'; end if;
  return query
  select r.id, r.team_name, r.team_tag, r.status, r.created_at, p.slot, p.ign, p.uid
  from pmmc.registrations r join pmmc.players p on p.registration_id = r.id
  where r.event_id = p_event and (p_status is null or p_status = '' or r.status = p_status)
  order by r.created_at, p.slot;
end $$;

create or replace function public.staff_set_team_status(p_registration uuid, p_status text) returns void
language plpgsql security definer set search_path = '' as $$
declare v_old text; v_team text;
begin
  if not pmmc.is_staff() then raise exception 'NOT_STAFF'; end if;
  if p_status not in ('pending', 'approved', 'rejected', 'waitlist') then raise exception 'BAD_STATUS'; end if;
  select status, team_name into v_old, v_team from pmmc.registrations where id = p_registration;
  if not found then raise exception 'NO_SUCH_TEAM'; end if;
  update pmmc.registrations set status = p_status, reviewed_by = auth.uid(), reviewed_at = now()
  where id = p_registration;
  perform pmmc.log_audit('team.set_status', p_registration::text, jsonb_build_object('team', v_team, 'status', v_old), jsonb_build_object('status', p_status));
end $$;

create or replace function public.staff_delete_team(p_registration uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare v_old jsonb;
begin
  if not pmmc.is_staff() then raise exception 'NOT_STAFF'; end if;
  select jsonb_build_object('event_id', event_id, 'team_name', team_name, 'team_tag', team_tag, 'status', status)
  into v_old from pmmc.registrations where id = p_registration;
  if v_old is null then raise exception 'NO_SUCH_TEAM'; end if;
  delete from pmmc.registrations where id = p_registration;
  perform pmmc.log_audit('team.delete', p_registration::text, v_old, null);
end $$;

-- Groups
create or replace function public.staff_draw_groups(p_stage uuid) returns int
language plpgsql security definer set search_path = '' as $$
declare
  v_event_id text; v_tpg int; v_ids uuid[]; v_total int;
  v_groups int; v_i int; v_j int; v_gid uuid; v_gname text;
begin
  if not pmmc.is_staff() then raise exception 'NOT_STAFF'; end if;
  select event_id, teams_per_group into v_event_id, v_tpg from pmmc.stages where id = p_stage;
  if v_event_id is null then raise exception 'NO_SUCH_STAGE'; end if;
  if exists (select 1 from pmmc.groups where stage_id = p_stage and published) then
    raise exception 'GROUPS_PUBLISHED';
  end if;

  select array_agg(id order by random()) into v_ids
  from pmmc.registrations where event_id = v_event_id and status = 'approved';
  v_total := coalesce(array_length(v_ids, 1), 0);
  if v_total = 0 then raise exception 'NO_APPROVED_TEAMS'; end if;

  delete from pmmc.groups where stage_id = p_stage;
  v_groups := ceil(v_total::numeric / v_tpg)::int;
  for v_i in 1..v_groups loop
    v_gname := case when v_i <= 26 then 'Groupe ' || chr(64 + v_i) else 'Groupe ' || v_i end;
    insert into pmmc.groups (stage_id, name, published) values (p_stage, v_gname, false) returning id into v_gid;
    for v_j in ((v_i - 1) * v_tpg + 1)..least(v_i * v_tpg, v_total) loop
      insert into pmmc.group_teams (group_id, stage_id, registration_id) values (v_gid, p_stage, v_ids[v_j]);
    end loop;
  end loop;

  perform pmmc.log_audit('groups.draw', p_stage::text, null, jsonb_build_object('groups', v_groups, 'teams', v_total));
  return v_groups;
end $$;

create or replace function public.staff_move_team(p_registration uuid, p_group uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare v_stage uuid; v_event text; v_old_group uuid; v_status text; v_reg_event text;
begin
  if not pmmc.is_staff() then raise exception 'NOT_STAFF'; end if;
  select g.stage_id, s.event_id into v_stage, v_event
  from pmmc.groups g join pmmc.stages s on s.id = g.stage_id where g.id = p_group;
  if v_stage is null then raise exception 'NO_SUCH_GROUP'; end if;
  if exists (select 1 from pmmc.groups where stage_id = v_stage and published) then
    raise exception 'GROUPS_PUBLISHED';
  end if;
  select event_id, status into v_reg_event, v_status from pmmc.registrations where id = p_registration;
  if v_reg_event is null then raise exception 'NO_SUCH_TEAM'; end if;
  if v_reg_event <> v_event or v_status <> 'approved' then raise exception 'TEAM_NOT_ELIGIBLE'; end if;

  select group_id into v_old_group from pmmc.group_teams where stage_id = v_stage and registration_id = p_registration;
  insert into pmmc.group_teams (group_id, stage_id, registration_id)
  values (p_group, v_stage, p_registration)
  on conflict (stage_id, registration_id) do update set group_id = excluded.group_id;

  perform pmmc.log_audit('groups.move_team', p_registration::text,
    jsonb_build_object('group_id', v_old_group), jsonb_build_object('group_id', p_group));
end $$;

create or replace function public.staff_publish_groups(p_stage uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not pmmc.is_staff() then raise exception 'NOT_STAFF'; end if;
  if not exists (select 1 from pmmc.groups where stage_id = p_stage) then raise exception 'NO_GROUPS'; end if;
  update pmmc.groups set published = true where stage_id = p_stage;
  perform pmmc.log_audit('groups.publish', p_stage::text, jsonb_build_object('published', false), jsonb_build_object('published', true));
end $$;

create or replace function public.staff_list_groups(p_stage uuid)
returns table (
  group_id uuid, group_name text, published boolean,
  registration_id uuid, team_name text, team_tag text
)
language plpgsql security definer set search_path = '' stable as $$
begin
  if not pmmc.is_staff() then raise exception 'NOT_STAFF'; end if;
  return query
  select g.id, g.name, g.published, r.id, r.team_name, r.team_tag
  from pmmc.groups g
  left join pmmc.group_teams gt on gt.group_id = g.id
  left join pmmc.registrations r on r.id = gt.registration_id
  where g.stage_id = p_stage
  order by g.name, r.team_name;
end $$;

-- Organisers (admin only)
create or replace function public.staff_list_organisers()
returns table (user_id uuid, email text, role text, added_at timestamptz)
language plpgsql security definer set search_path = '' stable as $$
begin
  if not pmmc.is_admin() then raise exception 'NOT_ADMIN'; end if;
  return query select s.user_id, s.email, s.role, s.added_at from pmmc.staff s order by s.role, s.added_at;
end $$;

create or replace function public.staff_add_organiser(p_email text, p_role text default 'organiser') returns uuid
language plpgsql security definer set search_path = '' as $$
declare v_uid uuid; v_em text;
begin
  if not pmmc.is_admin() then raise exception 'NOT_ADMIN'; end if;
  if p_role not in ('admin', 'organiser') then raise exception 'BAD_ROLE'; end if;
  select id, email into v_uid, v_em from auth.users where lower(email) = lower(trim(coalesce(p_email, '')));
  if v_uid is null then raise exception 'NO_SUCH_USER'; end if;
  insert into pmmc.staff (user_id, email, role) values (v_uid, v_em, p_role)
  on conflict (user_id) do update set email = excluded.email, role = excluded.role;
  perform pmmc.log_audit('staff.add', v_uid::text, null, jsonb_build_object('email', v_em, 'role', p_role));
  return v_uid;
end $$;

create or replace function public.staff_remove_organiser(p_user_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare v_role text; v_email text; v_admins int;
begin
  if not pmmc.is_admin() then raise exception 'NOT_ADMIN'; end if;
  select role, email into v_role, v_email from pmmc.staff where user_id = p_user_id;
  if v_role is null then raise exception 'NO_SUCH_USER'; end if;
  if v_role = 'admin' then
    select count(*) into v_admins from pmmc.staff where role = 'admin';
    if v_admins <= 1 then raise exception 'LAST_ADMIN'; end if;
  end if;
  delete from pmmc.staff where user_id = p_user_id;
  perform pmmc.log_audit('staff.remove', p_user_id::text, jsonb_build_object('email', v_email, 'role', v_role), null);
end $$;

-- 8. Public RPC: published groups only, never UIDs
create or replace function public.pmmc_public_groups(p_event text)
returns table (
  stage_id uuid, stage_name text, stage_order int,
  group_id uuid, group_name text, team_name text, team_tag text
)
language sql security definer set search_path = '' stable as $$
  select s.id, s.name, s.stage_order, g.id, g.name, r.team_name, r.team_tag
  from pmmc.stages s
  join pmmc.groups g on g.stage_id = s.id and g.published = true
  join pmmc.group_teams gt on gt.group_id = g.id
  join pmmc.registrations r on r.id = gt.registration_id
  where s.event_id = p_event
  order by s.stage_order, g.name, r.team_name;
$$;

-- Grants
do $$ declare f text; begin
  foreach f in array array[
    'public.staff_whoami()',
    'public.staff_list_events()',
    'public.staff_create_event(text,text,int)',
    'public.staff_set_event_open(text,boolean)',
    'public.staff_update_event(text,text,int)',
    'public.staff_list_stages(text)',
    'public.staff_create_stage(text,int,text,int,int,text)',
    'public.staff_update_stage(uuid,int,text,int,int,text)',
    'public.staff_delete_stage(uuid)',
    'public.staff_list_registrations(text,text)',
    'public.staff_set_team_status(uuid,text)',
    'public.staff_delete_team(uuid)',
    'public.staff_draw_groups(uuid)',
    'public.staff_move_team(uuid,uuid)',
    'public.staff_publish_groups(uuid)',
    'public.staff_list_groups(uuid)',
    'public.staff_list_organisers()',
    'public.staff_add_organiser(text,text)',
    'public.staff_remove_organiser(uuid)'
  ] loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;

revoke all on function public.pmmc_public_groups(text) from public;
grant execute on function public.pmmc_public_groups(text) to anon, authenticated;
