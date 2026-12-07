-- PMMC: Allow sister teams with the same explicit clan tag during slot-list import.
-- Safe & re-runnable. Run AFTER 09-slotlist-import.sql.
-- Fixes DUP_TEAM when importing e.g. "10. X7 SISTERS T NINA | x7" and "14. X7 TEAM MIRA | x7":
-- Pass 4 matches by team_name first; fallback explicit team_tag matching skips already-claimed v_reg_ids,
-- letting the second team insert with auto-disambiguated tag (e.g. X714).

create or replace function public.staff_import_slotlist(
  p_event text,
  p_name  text,
  p_start timestamptz,
  p_slots jsonb
) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_event         text;
  v_ev_name       text;
  v_type          text;
  v_created_event boolean := false;
  v_stage         uuid;
  v_group         uuid;
  v_n_st          int;
  v_n_gr          int;
  v_item          jsonb;
  v_slot          int;
  v_tname         text;
  v_tag           text;
  v_explicit_tag  boolean;
  v_seen_slots    int[] := '{}';
  v_seen_names    text[] := '{}';
  v_reg_ids       uuid[] := '{}';
  v_target_slots  int[] := '{}';
  v_reg           uuid;
  v_matched       int := 0;
  v_imported      int := 0;
  v_count         int;
  v_next          int;
  v_i             int;
  r               record;
begin
  if not pmmc.is_staff() then raise exception 'NOT_STAFF'; end if;
  if p_slots is null or jsonb_typeof(p_slots) <> 'array'
     or jsonb_array_length(p_slots) not between 1 and 25 then
    raise exception 'BAD_SLOTS';
  end if;

  -- Pass 1: validate payload before mutating anything
  for v_item in select * from jsonb_array_elements(p_slots) loop
    begin
      v_slot := (v_item ->> 'slot')::int;
    exception when others then
      raise exception 'BAD_SLOT';
    end;
    if v_slot is null or v_slot not between 1 and 100 then
      raise exception 'BAD_SLOT';
    end if;
    if v_slot = any(v_seen_slots) then
      raise exception 'DUP_SLOT';
    end if;
    v_seen_slots := array_append(v_seen_slots, v_slot);

    v_tname := trim(coalesce(v_item ->> 'team_name', ''));
    if char_length(v_tname) not between 2 and 40 then
      raise exception 'BAD_NAME';
    end if;
    if lower(v_tname) = any(v_seen_names) then
      raise exception 'DUP_TEAM';
    end if;
    v_seen_names := array_append(v_seen_names, lower(v_tname));
  end loop;

  -- Pass 2: resolve or create Training event
  if nullif(trim(coalesce(p_event, '')), '') is null then
    v_ev_name := trim(coalesce(p_name, ''));
    if char_length(v_ev_name) not between 3 and 60 then
      raise exception 'BAD_NAME';
    end if;
    v_event := public.staff_create_event(
      'training',
      v_ev_name,
      least(greatest(jsonb_array_length(p_slots), 16), 25)
    );
    v_created_event := true;
    if p_start is not null then
      update pmmc.events set start_at = p_start where id = v_event;
    end if;
  else
    v_event := trim(p_event);
    select type, name into v_type, v_ev_name from pmmc.events where id = v_event;
    if v_type is null then raise exception 'NO_SUCH_EVENT'; end if;
    if v_type <> 'training' then raise exception 'NOT_TRAINING'; end if;
    if p_start is not null then
      update pmmc.events set start_at = coalesce(start_at, p_start) where id = v_event;
    end if;
  end if;

  perform pg_advisory_xact_lock(hashtext('pmmc_lobby:' || v_event));

  -- Pass 3: ensure single Lobby stage and published Lobby group
  select count(*) into v_n_st from pmmc.stages where event_id = v_event;
  if v_n_st > 1 then raise exception 'USE_GROUPS'; end if;
  if v_n_st = 0 then
    insert into pmmc.stages (event_id, stage_order, name, teams_per_group, qualify_top_n)
    values (v_event, 1, 'Lobby', 25, 0) returning id into v_stage;
  else
    select id into v_stage from pmmc.stages where event_id = v_event;
  end if;
  if exists (select 1 from pmmc.stages where id = v_stage and closed_at is not null) then
    raise exception 'STAGE_CLOSED';
  end if;

  select count(*) into v_n_gr from pmmc.groups where stage_id = v_stage;
  if v_n_gr > 1 then raise exception 'USE_GROUPS'; end if;
  if v_n_gr = 0 then
    insert into pmmc.groups (stage_id, name, published) values (v_stage, 'Lobby', true) returning id into v_group;
  else
    select id into v_group from pmmc.groups where stage_id = v_stage;
    update pmmc.groups set published = true where id = v_group;
  end if;

  -- Pass 4: upsert approved registrations and attach to Lobby group
  for v_item in select * from jsonb_array_elements(p_slots) loop
    v_slot := (v_item ->> 'slot')::int;
    v_tname := trim(coalesce(v_item ->> 'team_name', ''));
    v_tag := upper(regexp_replace(trim(coalesce(v_item ->> 'team_tag', '')), '[[:space:]<>]+', '', 'g'));
    if char_length(v_tag) < 2 then
      v_tag := 'S' || v_slot::text;
    end if;
    v_tag := left(v_tag, 8);
    v_explicit_tag := coalesce((v_item ->> 'explicit_tag')::boolean, false);

    select id into v_reg
    from pmmc.registrations
    where event_id = v_event and withdrawn_at is null and lower(team_name) = lower(v_tname)
    limit 1;

    if v_reg is null and v_explicit_tag then
      select id into v_reg
      from pmmc.registrations
      where event_id = v_event
        and withdrawn_at is null
        and upper(team_tag) = upper(v_tag)
        and not (id = any(v_reg_ids))
      limit 1;
    end if;

    if v_reg is not null then
      if v_reg = any(v_reg_ids) then raise exception 'DUP_TEAM'; end if;
      update pmmc.registrations
      set status = 'approved',
          reviewed_by = coalesce(reviewed_by, auth.uid()),
          reviewed_at = coalesce(reviewed_at, now())
      where id = v_reg;
      v_matched := v_matched + 1;
    else
      if exists (
        select 1 from pmmc.registrations
        where event_id = v_event and withdrawn_at is null and upper(team_tag) = upper(v_tag)
      ) then
        v_tag := left(v_tag, 5) || v_slot::text;
        if exists (
          select 1 from pmmc.registrations
          where event_id = v_event and withdrawn_at is null and upper(team_tag) = upper(v_tag)
        ) then
          v_tag := upper(substr(md5(v_tname || ':' || v_slot::text), 1, 6));
        end if;
      end if;

      insert into pmmc.registrations (event_id, team_name, team_tag, status, reviewed_by, reviewed_at)
      values (v_event, v_tname, v_tag, 'approved', auth.uid(), now())
      returning id into v_reg;
      v_imported := v_imported + 1;
    end if;

    v_reg_ids := array_append(v_reg_ids, v_reg);
    v_target_slots := array_append(v_target_slots, v_slot);

    if not exists (select 1 from pmmc.group_teams where stage_id = v_stage and registration_id = v_reg) then
      insert into pmmc.group_teams (group_id, stage_id, registration_id, slot)
      values (v_group, v_stage, v_reg, null);
    end if;
  end loop;

  select count(*) into v_count from pmmc.group_teams where group_id = v_group;
  if v_count > 25 then raise exception 'LOBBY_FULL'; end if;

  -- Pass 5: clear colliding slots, set imported slots, re-seat any bumped teams
  update pmmc.group_teams
  set slot = null
  where group_id = v_group
    and (registration_id = any(v_reg_ids) or slot = any(v_target_slots));

  for v_i in 1..array_length(v_reg_ids, 1) loop
    update pmmc.group_teams
    set slot = v_target_slots[v_i]
    where group_id = v_group and registration_id = v_reg_ids[v_i];
  end loop;

  for r in
    select gt.id
    from pmmc.group_teams gt
    join pmmc.registrations reg on reg.id = gt.registration_id
    where gt.group_id = v_group and gt.slot is null
    order by reg.created_at
  loop
    select min(s) into v_next from generate_series(1, 100) s
    where not exists (select 1 from pmmc.group_teams x where x.group_id = v_group and x.slot = s);
    update pmmc.group_teams set slot = v_next where id = r.id;
  end loop;

  perform pmmc.log_audit(
    'lobby.import_slotlist',
    v_event,
    null,
    jsonb_build_object(
      'group_id', v_group,
      'created_event', v_created_event,
      'imported', v_imported,
      'matched', v_matched,
      'total_teams', v_count
    )
  );

  return jsonb_build_object(
    'event_id', v_event,
    'event_name', v_ev_name,
    'created_event', v_created_event,
    'stage_id', v_stage,
    'group_id', v_group,
    'imported', v_imported,
    'matched', v_matched,
    'teams', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'registration_id', reg.id,
        'slot', gt.slot,
        'team_name', reg.team_name,
        'team_tag', reg.team_tag
      ) order by gt.slot nulls last, reg.team_name), '[]'::jsonb)
      from pmmc.group_teams gt
      join pmmc.registrations reg on reg.id = gt.registration_id
      where gt.group_id = v_group
    )
  );
end $$;

revoke all on function public.staff_import_slotlist(text,text,timestamptz,jsonb) from public, anon;
grant execute on function public.staff_import_slotlist(text,text,timestamptz,jsonb) to authenticated;
