-- PMMC 06: Captain accounts, saved teams, one-click registration, check-in, room, under-18 consent.
-- Safe & re-runnable. Run in Supabase SQL Editor AFTER 02, 03, 04, 05.
--
-- How logins work (see README-CAPTAINS.md):
--   * A new captain account starts PENDING. Staff must validate it (Capitaines tab) before the captain can log in.
--   * Captains sign up / log in through the Edge Function "captain-auth" (never directly on Supabase Auth),
--     so public sign-ups stay DISABLED and the 3-tries / 15-minute lock cannot be bypassed.
--   * Only the function (service_role) can create captains, record login attempts and flag password resets.
--   * Captains act only through the captain_* functions below, each checked against auth.uid().

-- ============================================================ 1. Tables
create table if not exists pmmc.captains (
  user_id              uuid primary key,
  game_uid             text not null check (game_uid ~ '^[0-9]{5,12}$'),
  ign                  text not null check (char_length(ign) between 2 and 20),
  discord              text not null check (char_length(discord) between 2 and 40),
  must_change_password boolean not null default false,
  created_at           timestamptz not null default now(),
  updated_at           timestamptz not null default now(),
  archived_at          timestamptz null,
  archived_by          uuid null,
  approved_at          timestamptz null,
  approved_by          uuid null,
  archive_reason       text null
);
alter table pmmc.captains enable row level security;
alter table pmmc.captains add column if not exists archived_at timestamptz null;
alter table pmmc.captains add column if not exists archived_by uuid null;
-- Staff approval. Accounts that existed before approval was added are approved once (re-running never approves pending ones).
do $$ begin
  if not exists (select 1 from information_schema.columns where table_schema = 'pmmc' and table_name = 'captains' and column_name = 'approved_at') then
    alter table pmmc.captains add column approved_at timestamptz null;
    update pmmc.captains set approved_at = created_at;
  end if;
end $$;
alter table pmmc.captains add column if not exists approved_by uuid null;
alter table pmmc.captains add column if not exists archive_reason text null;
-- One ACTIVE account per in-game ID (archived accounts are kept, and free the ID)
do $$ begin
  if exists (select 1 from pg_constraint where conname = 'captains_game_uid_key') then
    alter table pmmc.captains drop constraint captains_game_uid_key;
  end if;
end $$;
create unique index if not exists captains_uid_active on pmmc.captains(game_uid) where archived_at is null;

create table if not exists pmmc.teams (
  id          uuid primary key default gen_random_uuid(),
  captain_id  uuid not null unique references pmmc.captains(user_id) on delete cascade,
  name        text not null,
  tag         text not null,
  age_status  text not null default 'all_adults' check (age_status in ('all_adults', 'minors_with_guardian')),
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
alter table pmmc.teams enable row level security;

create table if not exists pmmc.team_players (
  team_id uuid not null references pmmc.teams(id) on delete cascade,
  slot    int  not null check (slot between 1 and 6),
  ign     text not null,
  uid     text not null,
  primary key (team_id, slot)
);
alter table pmmc.team_players enable row level security;

alter table pmmc.registrations add column if not exists team_id uuid null references pmmc.teams(id) on delete set null;
alter table pmmc.registrations add column if not exists checked_in_at timestamptz null;
alter table pmmc.registrations add column if not exists roster_changed boolean not null default false;
alter table pmmc.registrations add column if not exists withdrawn_at timestamptz null;
create index if not exists registrations_team_idx on pmmc.registrations(team_id);

-- Allow re-registration after withdraw (archived rows keep withdrawn_at set)
alter table pmmc.players add column if not exists withdrawn_at timestamptz null;
alter table pmmc.registrations drop constraint if exists reg_unique_name;
alter table pmmc.registrations drop constraint if exists reg_unique_tag;
alter table pmmc.players drop constraint if exists players_unique_uid;
drop index if exists pmmc.reg_unique_name;
drop index if exists pmmc.reg_unique_tag;
drop index if exists pmmc.players_unique_uid;
create unique index if not exists reg_unique_name on pmmc.registrations(event_id, lower(team_name)) where withdrawn_at is null;
create unique index if not exists reg_unique_tag on pmmc.registrations(event_id, upper(team_tag)) where withdrawn_at is null;
create unique index if not exists players_unique_uid on pmmc.players(event_id, uid) where withdrawn_at is null;

alter table pmmc.events add column if not exists start_at timestamptz null;
alter table pmmc.events add column if not exists checkin_opens_at timestamptz null;
alter table pmmc.events add column if not exists checkin_closes_at timestamptz null;

create table if not exists pmmc.event_rooms (
  event_id      text primary key references pmmc.events(id) on delete cascade,
  room_id       text not null,
  room_password text not null,
  updated_at    timestamptz not null default now(),
  updated_by    uuid null
);
alter table pmmc.event_rooms enable row level security;

create table if not exists pmmc.login_attempts (
  game_uid        text primary key,
  failures        int not null default 0,
  last_failure_at timestamptz null,
  locked_until    timestamptz null
);
alter table pmmc.login_attempts enable row level security;

create table if not exists pmmc.signup_log (
  id  bigint generated always as identity primary key,
  ip  text not null,
  at  timestamptz not null default now()
);
alter table pmmc.signup_log enable row level security;

alter table pmmc.consent_log add column if not exists guardian_consent boolean null;
do $$ begin
  if exists (select 1 from pg_constraint where conname = 'consent_log_confirmed_adults_check') then
    alter table pmmc.consent_log drop constraint consent_log_confirmed_adults_check;
  end if;
  if not exists (select 1 from pg_constraint where conname = 'consent_log_age_check') then
    alter table pmmc.consent_log add constraint consent_log_age_check
      check (confirmed_adults or coalesce(guardian_consent, false));
  end if;
end $$;

-- ============================================================ 2. Helpers (internal)
create or replace function pmmc.is_captain() returns boolean
language sql security definer set search_path = '' stable as $$
  select exists (select 1 from pmmc.captains c where c.user_id = auth.uid() and c.archived_at is null and c.approved_at is not null);
$$;

create or replace function pmmc.validate_team(p_name text, p_tag text, p_players jsonb) returns void
language plpgsql security definer set search_path = '' immutable as $$
declare v_n int := coalesce(jsonb_array_length(p_players), 0); v_i int; v_ign text; v_uid text; v_uids text[] := '{}';
begin
  if char_length(trim(coalesce(p_name, ''))) not between 2 and 30 then raise exception 'BAD_TEAM'; end if;
  if char_length(trim(coalesce(p_tag, ''))) not between 2 and 6 or trim(p_tag) ~ '[[:space:]<>]' then raise exception 'BAD_TEAM'; end if;
  if v_n not between 4 and 6 then raise exception 'BAD_PLAYERS'; end if;
  for v_i in 0..(v_n - 1) loop
    v_ign := trim(coalesce(p_players -> v_i ->> 'ign', ''));
    v_uid := trim(coalesce(p_players -> v_i ->> 'uid', ''));
    if char_length(v_ign) not between 2 and 20 or v_uid !~ '^[0-9]{5,12}$' then
      raise exception 'BAD_PLAYER:%', (v_i + 1);
    end if;
    if v_uid = any(v_uids) then raise exception 'DUP_UID_IN_FORM'; end if;
    v_uids := array_append(v_uids, v_uid);
  end loop;
end $$;

-- Can this registration's roster still be changed by the captain?
--   Trainings: until check-in closes (or always, if staff set no check-in time), and before any result exists.
--   Tournaments: only while pending / waitlisted.
create or replace function pmmc.roster_editable(p_reg uuid) returns boolean
language sql security definer set search_path = '' stable as $$
  select exists (
    select 1 from pmmc.registrations r join pmmc.events e on e.id = r.event_id
    where r.id = p_reg and r.status <> 'rejected'
      and not exists (select 1 from pmmc.match_results mr where mr.registration_id = r.id)
      and case when e.type = 'training'
               then e.checkin_closes_at is null or now() < e.checkin_closes_at
               else r.status in ('pending', 'waitlist') end
  );
$$;

create or replace function pmmc.can_see_room(p_reg uuid) returns boolean
language sql security definer set search_path = '' stable as $$
  select exists (
    select 1 from pmmc.registrations r join pmmc.events e on e.id = r.event_id
    where r.id = p_reg and r.status = 'approved'
      and (e.type <> 'training' or r.checked_in_at is not null)
  );
$$;

revoke all on function pmmc.is_captain() from public, anon, authenticated;
revoke all on function pmmc.validate_team(text, text, jsonb) from public, anon, authenticated;
revoke all on function pmmc.roster_editable(uuid) from public, anon, authenticated;
revoke all on function pmmc.can_see_room(uuid) from public, anon, authenticated;

-- ============================================================ 3. Captain functions (authenticated, captain only)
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
      'players', (select coalesce(jsonb_agg(jsonb_build_object('slot', tp.slot, 'ign', tp.ign, 'uid', tp.uid) order by tp.slot), '[]'::jsonb)
                  from pmmc.team_players tp where tp.team_id = v_team.id)) end,
    'events', (
      select coalesce(jsonb_agg(x order by x->>'sort' desc), '[]'::jsonb) from (
        select jsonb_build_object(
          'sort', coalesce(e.start_at, e.created_at),
          'id', e.id, 'name', e.name, 'type', e.type,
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
  insert into pmmc.team_players (team_id, slot, ign, uid)
  select v_team, i + 1, trim(p_players -> i ->> 'ign'), trim(p_players -> i ->> 'uid') from generate_series(0, v_n - 1) i;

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
    insert into pmmc.players (registration_id, event_id, slot, ign, uid)
    select v_reg.id, v_reg.event_id, tp.slot, tp.ign, tp.uid from pmmc.team_players tp where tp.team_id = v_team;
    update pmmc.registrations
      set team_name = v_name, team_tag = v_tag,
          roster_changed = roster_changed or v_reg.status = 'approved'
      where id = v_reg.id;
  end loop;
  perform pmmc.log_audit('captain.save_team', v_team::text, null, jsonb_build_object('name', v_name, 'tag', v_tag, 'players', v_n));
  return v_team;
end $$;

create or replace function public.captain_register(p_event text, p_notice text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_team pmmc.teams%rowtype; v_open boolean; v_max int; v_cnt int; v_pend int; v_reg uuid; v_uid text;
begin
  if not pmmc.is_captain() then raise exception 'NOT_CAPTAIN'; end if;
  select * into v_team from pmmc.teams where captain_id = auth.uid();
  if not found then raise exception 'NO_TEAM'; end if;
  perform pg_advisory_xact_lock(hashtext('pmmc_reg:' || coalesce(p_event, '')));

  select (is_open and registration_open), max_teams into v_open, v_max from pmmc.events where id = p_event;
  if v_open is null or not v_open then raise exception 'EVENT_CLOSED'; end if;
  if exists (select 1 from pmmc.registrations where event_id = p_event and team_id = v_team.id and withdrawn_at is null) then
    raise exception 'ALREADY_REGISTERED';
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
  insert into pmmc.players (registration_id, event_id, slot, ign, uid)
  select v_reg, p_event, slot, ign, uid from pmmc.team_players where team_id = v_team.id;
  insert into pmmc.consent_log (registration_id, notice_version, confirmed_adults, guardian_consent)
  values (v_reg, coalesce(p_notice, ''), v_team.age_status = 'all_adults', v_team.age_status = 'minors_with_guardian');

  perform pmmc.log_audit('captain.register', v_reg::text, null, jsonb_build_object('event', p_event, 'team', v_team.name));
  return v_reg;
end $$;

create or replace function public.captain_withdraw(p_event text) returns void
language plpgsql security definer set search_path = '' as $$
declare v_reg uuid;
begin
  if not pmmc.is_captain() then raise exception 'NOT_CAPTAIN'; end if;
  select r.id into v_reg from pmmc.registrations r join pmmc.teams t on t.id = r.team_id
  where r.event_id = p_event and t.captain_id = auth.uid() and r.withdrawn_at is null;
  if v_reg is null then raise exception 'NOT_REGISTERED'; end if;
  if exists (select 1 from pmmc.match_results where registration_id = v_reg) then raise exception 'ALREADY_PLAYED'; end if;
  -- Archived, never deleted: kept for the record, frees the slot, team can register again.
  update pmmc.registrations set status = 'rejected', withdrawn_at = now(), checked_in_at = null where id = v_reg;
  update pmmc.players set withdrawn_at = now() where registration_id = v_reg;
  perform pmmc.log_audit('captain.withdraw', v_reg::text, jsonb_build_object('event', p_event), jsonb_build_object('archived', true));
end $$;

create or replace function public.captain_check_in(p_event text) returns timestamptz
language plpgsql security definer set search_path = '' as $$
declare v_reg pmmc.registrations%rowtype; v_ev pmmc.events%rowtype;
begin
  if not pmmc.is_captain() then raise exception 'NOT_CAPTAIN'; end if;
  select r.* into v_reg from pmmc.registrations r join pmmc.teams t on t.id = r.team_id
  where r.event_id = p_event and t.captain_id = auth.uid() and r.withdrawn_at is null;
  if v_reg.id is null then raise exception 'NOT_REGISTERED'; end if;
  select * into v_ev from pmmc.events where id = p_event;
  if v_ev.type <> 'training' then raise exception 'NO_CHECKIN'; end if;
  if v_reg.status <> 'approved' then raise exception 'NOT_APPROVED'; end if;
  if v_ev.checkin_opens_at is null or v_ev.checkin_closes_at is null then raise exception 'NO_CHECKIN'; end if;
  if now() < v_ev.checkin_opens_at then raise exception 'CHECKIN_NOT_OPEN'; end if;
  if now() >= v_ev.checkin_closes_at then raise exception 'CHECKIN_CLOSED'; end if;
  update pmmc.registrations set checked_in_at = coalesce(checked_in_at, now()) where id = v_reg.id;
  perform pmmc.log_audit('captain.check_in', v_reg.id::text, null, jsonb_build_object('event', p_event));
  return coalesce(v_reg.checked_in_at, now());
end $$;

-- After the captain changes the password through the Edge Function
create or replace function public.captain_password_changed() returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not pmmc.is_captain() then raise exception 'NOT_CAPTAIN'; end if;
  update pmmc.captains set must_change_password = false, updated_at = now() where user_id = auth.uid();
end $$;

-- ============================================================ 4. Staff functions
create or replace function public.staff_set_event_schedule(p_event text, p_start timestamptz, p_open timestamptz, p_close timestamptz) returns void
language plpgsql security definer set search_path = '' as $$
declare v_old jsonb;
begin
  if not pmmc.is_staff() then raise exception 'NOT_STAFF'; end if;
  if (p_open is null) <> (p_close is null) then raise exception 'BAD_CHECKIN'; end if;
  if p_open is not null and p_open >= p_close then raise exception 'BAD_CHECKIN'; end if;
  if p_close is not null and p_start is not null and p_close > p_start then raise exception 'BAD_CHECKIN'; end if;
  select jsonb_build_object('start_at', start_at, 'checkin_opens_at', checkin_opens_at, 'checkin_closes_at', checkin_closes_at)
    into v_old from pmmc.events where id = p_event;
  if v_old is null then raise exception 'NO_SUCH_EVENT'; end if;
  update pmmc.events set start_at = p_start, checkin_opens_at = p_open, checkin_closes_at = p_close where id = p_event;
  perform pmmc.log_audit('event.schedule', p_event, v_old,
    jsonb_build_object('start_at', p_start, 'checkin_opens_at', p_open, 'checkin_closes_at', p_close));
end $$;

create or replace function public.staff_get_event_ops(p_event text) returns jsonb
language plpgsql security definer set search_path = '' stable as $$
begin
  if not pmmc.is_staff() then raise exception 'NOT_STAFF'; end if;
  return (select jsonb_build_object(
    'start_at', e.start_at, 'checkin_opens_at', e.checkin_opens_at, 'checkin_closes_at', e.checkin_closes_at, 'type', e.type,
    'room', (select jsonb_build_object('room_id', er.room_id, 'room_password', er.room_password, 'updated_at', er.updated_at)
             from pmmc.event_rooms er where er.event_id = e.id))
    from pmmc.events e where e.id = p_event);
end $$;

create or replace function public.staff_set_room(p_event text, p_room text, p_password text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not pmmc.is_staff() then raise exception 'NOT_STAFF'; end if;
  if not exists (select 1 from pmmc.events where id = p_event) then raise exception 'NO_SUCH_EVENT'; end if;
  if coalesce(trim(p_room), '') = '' then
    delete from pmmc.event_rooms where event_id = p_event;
    perform pmmc.log_audit('room.clear', p_event, null, null);
    return;
  end if;
  if char_length(trim(p_room)) > 20 or char_length(coalesce(p_password, '')) > 30 then raise exception 'BAD_ROOM'; end if;
  insert into pmmc.event_rooms (event_id, room_id, room_password, updated_at, updated_by)
  values (p_event, trim(p_room), coalesce(trim(p_password), ''), now(), auth.uid())
  on conflict (event_id) do update set room_id = excluded.room_id, room_password = excluded.room_password,
    updated_at = now(), updated_by = auth.uid();
  perform pmmc.log_audit('room.set', p_event, null, jsonb_build_object('room_id', trim(p_room)));
end $$;

create or replace function public.staff_list_checkins(p_event text)
returns table (
  registration_id uuid, team_name text, team_tag text, status text, registered_at timestamptz,
  checked_in_at timestamptz, roster_changed boolean, via_captain boolean,
  captain_ign text, captain_uid text, captain_discord text, guardian_consent boolean
)
language plpgsql security definer set search_path = '' stable as $$
begin
  if not pmmc.is_staff() then raise exception 'NOT_STAFF'; end if;
  return query
  select r.id, r.team_name, r.team_tag, r.status, r.created_at, r.checked_in_at, r.roster_changed, r.team_id is not null,
    c.ign, c.game_uid, c.discord,
    (select cl.guardian_consent from pmmc.consent_log cl where cl.registration_id = r.id order by cl.id desc limit 1)
  from pmmc.registrations r
  left join pmmc.teams t on t.id = r.team_id
  left join pmmc.captains c on c.user_id = t.captain_id
  where r.event_id = p_event
  order by case r.status when 'approved' then 0 when 'waitlist' then 1 when 'pending' then 2 else 3 end, r.created_at;
end $$;

-- Promote a waitlisted team into a free slot. In Trainings it counts as checked in (staff vouch for it).
create or replace function public.staff_promote(p_registration uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare v_old text; v_type text;
begin
  if not pmmc.is_staff() then raise exception 'NOT_STAFF'; end if;
  select r.status, e.type into v_old, v_type from pmmc.registrations r join pmmc.events e on e.id = r.event_id where r.id = p_registration;
  if v_old is null then raise exception 'NO_SUCH_TEAM'; end if;
  update pmmc.registrations
    set status = 'approved', reviewed_by = auth.uid(), reviewed_at = now(),
        checked_in_at = case when v_type = 'training' then coalesce(checked_in_at, now()) else checked_in_at end
    where id = p_registration;
  perform pmmc.log_audit('team.promote', p_registration::text, jsonb_build_object('status', v_old), jsonb_build_object('status', 'approved'));
end $$;

-- Free the slot of an approved team that did not check in (moves it to the waitlist)
create or replace function public.staff_release_slot(p_registration uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not pmmc.is_staff() then raise exception 'NOT_STAFF'; end if;
  update pmmc.registrations set status = 'waitlist', reviewed_by = auth.uid(), reviewed_at = now()
  where id = p_registration and status = 'approved' and checked_in_at is null;
  if not found then raise exception 'NOT_RELEASABLE'; end if;
  perform pmmc.log_audit('team.release_slot', p_registration::text, jsonb_build_object('status', 'approved'), jsonb_build_object('status', 'waitlist'));
end $$;

create or replace function public.staff_ack_roster(p_registration uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not pmmc.is_staff() then raise exception 'NOT_STAFF'; end if;
  update pmmc.registrations set roster_changed = false where id = p_registration;
  perform pmmc.log_audit('team.roster_checked', p_registration::text, null, null);
end $$;

drop function if exists public.staff_find_captains(text);
create or replace function public.staff_find_captains(p_q text)
returns table (user_id uuid, game_uid text, ign text, discord text, team_name text, team_tag text,
               must_change_password boolean, locked_until timestamptz, created_at timestamptz, archived_at timestamptz,
               approved_at timestamptz, archive_reason text)
language plpgsql security definer set search_path = '' stable as $$
declare v_q text := lower(trim(coalesce(p_q, '')));
begin
  if not pmmc.is_staff() then raise exception 'NOT_STAFF'; end if;
  if char_length(v_q) < 2 then raise exception 'QUERY_TOO_SHORT'; end if;
  return query
  select c.user_id, c.game_uid, c.ign, c.discord, t.name, t.tag, c.must_change_password,
    (select la.locked_until from pmmc.login_attempts la where la.game_uid = c.game_uid and la.locked_until > now()),
    c.created_at, c.archived_at, c.approved_at, c.archive_reason
  from pmmc.captains c left join pmmc.teams t on t.captain_id = c.user_id
  where c.game_uid like v_q || '%' or lower(c.ign) like '%' || v_q || '%' or lower(c.discord) like '%' || v_q || '%'
     or lower(coalesce(t.name, '')) like '%' || v_q || '%' or lower(coalesce(t.tag, '')) = v_q
  order by (c.archived_at is not null), c.created_at desc limit 25;
end $$;

-- New accounts waiting for staff validation (oldest first)
drop function if exists public.staff_list_pending_captains();
create or replace function public.staff_list_pending_captains()
returns table (user_id uuid, game_uid text, ign text, discord text, created_at timestamptz)
language plpgsql security definer set search_path = '' stable as $$
begin
  if not pmmc.is_staff() then raise exception 'NOT_STAFF'; end if;
  return query
  select c.user_id, c.game_uid, c.ign, c.discord, c.created_at from pmmc.captains c
  where c.approved_at is null and c.archived_at is null
  order by c.created_at limit 200;
end $$;

create or replace function public.staff_approve_captain(p_user uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare v_uid text;
begin
  if not pmmc.is_staff() then raise exception 'NOT_STAFF'; end if;
  update pmmc.captains set approved_at = now(), approved_by = auth.uid(), updated_at = now()
  where user_id = p_user and approved_at is null and archived_at is null returning game_uid into v_uid;
  if v_uid is null then raise exception 'NOT_PENDING'; end if;
  perform pmmc.log_audit('captain.approve', p_user::text, null, jsonb_build_object('game_uid', v_uid));
end $$;

create or replace function public.staff_unlock_captain(p_user uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not pmmc.is_staff() then raise exception 'NOT_STAFF'; end if;
  update pmmc.login_attempts set failures = 0, locked_until = null
  where game_uid = (select game_uid from pmmc.captains where user_id = p_user);
  perform pmmc.log_audit('captain.unlock', p_user::text, null, null);
end $$;

-- ============================================================ 5. Service functions (Edge Function only, service_role)
create or replace function public.svc_signup_allowed(p_ip text) returns boolean
language plpgsql security definer set search_path = '' as $$
begin
  delete from pmmc.signup_log where at < now() - interval '1 day';
  if (select count(*) from pmmc.signup_log where ip = coalesce(p_ip, '?') and at > now() - interval '1 hour') >= 5 then
    return false;
  end if;
  insert into pmmc.signup_log (ip) values (coalesce(p_ip, '?'));
  return true;
end $$;

create or replace function public.svc_uid_taken(p_uid text) returns boolean
language sql security definer set search_path = '' stable as $$
  select exists (select 1 from pmmc.captains where game_uid = p_uid and archived_at is null);
$$;

create or replace function public.svc_captain_create(p_user uuid, p_uid text, p_ign text, p_discord text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  insert into pmmc.captains (user_id, game_uid, ign, discord) values (p_user, trim(p_uid), trim(p_ign), trim(p_discord));
  perform pmmc.log_audit('captain.signup', p_user::text, null, jsonb_build_object('game_uid', trim(p_uid)));
end $$;

create or replace function public.svc_captain_user(p_uid text) returns uuid
language sql security definer set search_path = '' stable as $$
  select user_id from pmmc.captains where game_uid = p_uid and archived_at is null;
$$;

-- 'active' | 'pending' for a non-archived captain, null if none
create or replace function public.svc_captain_status(p_uid text) returns text
language sql security definer set search_path = '' stable as $$
  select case when approved_at is null then 'pending' else 'active' end
  from pmmc.captains where game_uid = p_uid and archived_at is null;
$$;

-- Returns the lock end time if the account is locked, else null
create or replace function public.svc_login_locked(p_uid text) returns timestamptz
language sql security definer set search_path = '' stable as $$
  select locked_until from pmmc.login_attempts where game_uid = p_uid and locked_until > now();
$$;

-- Records a login attempt. 3 failures within 15 minutes -> locked for 15 minutes. Success resets.
create or replace function public.svc_login_record(p_uid text, p_ok boolean) returns timestamptz
language plpgsql security definer set search_path = '' as $$
declare v_row pmmc.login_attempts%rowtype;
begin
  if p_ok then
    delete from pmmc.login_attempts where game_uid = p_uid;
    return null;
  end if;
  insert into pmmc.login_attempts (game_uid, failures, last_failure_at) values (p_uid, 0, now())
  on conflict (game_uid) do nothing;
  select * into v_row from pmmc.login_attempts where game_uid = p_uid for update;
  if v_row.last_failure_at is null or v_row.last_failure_at < now() - interval '15 minutes' then
    v_row.failures := 0;
  end if;
  v_row.failures := v_row.failures + 1;
  update pmmc.login_attempts
    set failures = v_row.failures, last_failure_at = now(),
        locked_until = case when v_row.failures >= 3 then now() + interval '15 minutes' else null end
    where game_uid = p_uid;
  return case when v_row.failures >= 3 then now() + interval '15 minutes' else null end;
end $$;

create or replace function public.svc_set_must_change(p_user uuid, p_flag boolean) returns void
language plpgsql security definer set search_path = '' as $$
begin
  update pmmc.captains set must_change_password = p_flag, updated_at = now() where user_id = p_user;
  if not found then raise exception 'NO_SUCH_CAPTAIN'; end if;
  delete from pmmc.login_attempts where game_uid = (select game_uid from pmmc.captains where user_id = p_user);
end $$;

-- Audit an action done by staff inside the Edge Function (staff id passed explicitly, already verified there)
create or replace function public.svc_audit(p_actor uuid, p_action text, p_target text, p_detail jsonb) returns void
language plpgsql security definer set search_path = '' as $$
begin
  insert into pmmc.audit_log (user_id, action, target, old_value, new_value)
  values (p_actor, p_action, coalesce(p_target, ''), null, p_detail);
end $$;

-- Archive (never delete) a captain account: login is blocked by the Edge Function, data is kept.
create or replace function public.svc_captain_archive(p_user uuid, p_actor uuid) returns text
language plpgsql security definer set search_path = '' as $$
declare v_uid text;
begin
  update pmmc.captains set archived_at = now(), archived_by = p_actor, archive_reason = 'archived', updated_at = now()
  where user_id = p_user and archived_at is null returning game_uid into v_uid;
  if v_uid is null then raise exception 'NO_SUCH_CAPTAIN'; end if;
  return v_uid;
end $$;

-- Refuse a PENDING account = archive it with reason 'refused' (kept, never deleted; the in-game ID becomes free)
create or replace function public.svc_captain_refuse(p_user uuid, p_actor uuid) returns text
language plpgsql security definer set search_path = '' as $$
declare v_uid text;
begin
  update pmmc.captains set archived_at = now(), archived_by = p_actor, archive_reason = 'refused', updated_at = now()
  where user_id = p_user and archived_at is null and approved_at is null returning game_uid into v_uid;
  if v_uid is null then raise exception 'NOT_PENDING'; end if;
  return v_uid;
end $$;

-- Restore an archived captain (fails if another active account now uses the same in-game ID)
create or replace function public.svc_captain_restore(p_user uuid) returns text
language plpgsql security definer set search_path = '' as $$
declare v_uid text;
begin
  select game_uid into v_uid from pmmc.captains where user_id = p_user and archived_at is not null;
  if v_uid is null then raise exception 'NO_SUCH_CAPTAIN'; end if;
  if exists (select 1 from pmmc.captains where game_uid = v_uid and archived_at is null) then raise exception 'UID_TAKEN'; end if;
  -- a refused account comes back as pending (still needs staff validation)
  update pmmc.captains set archived_at = null, archived_by = null, archive_reason = null, updated_at = now() where user_id = p_user;
  return v_uid;
end $$;

-- Find any captain (active or archived) by user id, for the Edge Function's staff actions
create or replace function public.svc_captain_uid_of(p_user uuid) returns text
language sql security definer set search_path = '' stable as $$
  select game_uid from pmmc.captains where user_id = p_user;
$$;

drop function if exists public.svc_captain_delete(uuid);

-- ============================================================ 6. Grants
do $$ declare f text; begin
  foreach f in array array[
    'public.captain_dashboard()',
    'public.captain_save_team(text,text,jsonb,text)',
    'public.captain_register(text,text)',
    'public.captain_withdraw(text)',
    'public.captain_check_in(text)',
    'public.captain_password_changed()',
    'public.staff_set_event_schedule(text,timestamptz,timestamptz,timestamptz)',
    'public.staff_get_event_ops(text)',
    'public.staff_set_room(text,text,text)',
    'public.staff_list_checkins(text)',
    'public.staff_promote(uuid)',
    'public.staff_release_slot(uuid)',
    'public.staff_ack_roster(uuid)',
    'public.staff_find_captains(text)',
    'public.staff_unlock_captain(uuid)',
    'public.staff_list_pending_captains()',
    'public.staff_approve_captain(uuid)'
  ] loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
  foreach f in array array[
    'public.svc_signup_allowed(text)',
    'public.svc_uid_taken(text)',
    'public.svc_captain_create(uuid,text,text,text)',
    'public.svc_captain_user(text)',
    'public.svc_captain_status(text)',
    'public.svc_captain_refuse(uuid,uuid)',
    'public.svc_login_locked(text)',
    'public.svc_login_record(text,boolean)',
    'public.svc_set_must_change(uuid,boolean)',
    'public.svc_audit(uuid,text,text,jsonb)',
    'public.svc_captain_archive(uuid,uuid)',
    'public.svc_captain_restore(uuid)',
    'public.svc_captain_uid_of(uuid)'
  ] loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
    execute format('grant execute on function %s to service_role', f);
  end loop;
end $$;
