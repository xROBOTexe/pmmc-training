-- PMMC Phases 3 & 4: AI quota counter, dashboard counts, audit log viewer, and AI source logging.
-- Safe & re-runnable. Run in Supabase SQL Editor after 03-phase2.sql.

-- 1. AI read quota log (max 60 reads/day per project)
create table if not exists pmmc.ai_read_log (
  id       bigint generated always as identity primary key,
  at       timestamptz not null default now(),
  user_id  uuid not null,
  match_id uuid not null references pmmc.matches(id) on delete cascade,
  day      date not null default (now() at time zone 'UTC')::date
);
alter table pmmc.ai_read_log enable row level security;

create or replace function public.ai_consume_quota(p_match uuid) returns int
language plpgsql security definer set search_path = '' as $$
declare v_today date := (now() at time zone 'UTC')::date; v_used int;
begin
  if not pmmc.is_staff() then raise exception 'NOT_STAFF'; end if;
  select count(*) into v_used from pmmc.ai_read_log where day = v_today;
  if v_used >= 60 then raise exception 'AI_LIMIT_REACHED'; end if;
  insert into pmmc.ai_read_log (user_id, match_id, day) values (auth.uid(), p_match, v_today);
  perform pmmc.log_audit('results.ai_read', p_match::text, null, jsonb_build_object('source', 'ai', 'used_today', v_used + 1));
  return 60 - (v_used + 1);
end $$;

-- 2. Optional source tag for results_save_draft audit ('manual' | 'ai')
create or replace function public.results_mark_source(p_match uuid, p_source text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not pmmc.is_staff() then raise exception 'NOT_STAFF'; end if;
  if p_source not in ('manual', 'ai') then raise exception 'BAD_SOURCE'; end if;
  perform pmmc.log_audit('results.source', p_match::text, null, jsonb_build_object('source', p_source));
end $$;

-- 3. Staff Dashboard Counts
create or replace function public.staff_dashboard_counts() returns jsonb
language plpgsql security definer set search_path = '' stable as $$
begin
  if not pmmc.is_staff() then raise exception 'NOT_STAFF'; end if;
  return jsonb_build_object(
    'pending_teams', (select count(*) from pmmc.registrations where status = 'pending'),
    'open_events', (select count(*) from pmmc.events where is_open = true),
    'draft_matches', (select count(*) from pmmc.matches where status = 'draft')
  );
end $$;

-- 4. Admin Audit Log Viewer
create or replace function public.staff_list_audit_log(
  p_limit int default 60, p_action text default null, p_user_id uuid default null
)
returns table (
  id bigint, at timestamptz, user_id uuid, email text,
  action text, target text, old_value jsonb, new_value jsonb
)
language plpgsql security definer set search_path = '' stable as $$
begin
  if not pmmc.is_admin() then raise exception 'NOT_ADMIN'; end if;
  return query
  select a.id, a.at, a.user_id, coalesce(s.email, a.user_id::text, 'system'),
    a.action, a.target, a.old_value, a.new_value
  from pmmc.audit_log a
  left join pmmc.staff s on s.user_id = a.user_id
  where (p_action is null or p_action = '' or a.action ilike ('%' || p_action || '%'))
    and (p_user_id is null or a.user_id = p_user_id)
  order by a.id desc
  limit least(greatest(coalesce(p_limit, 60), 1), 200);
end $$;

do $$ declare f text; begin
  foreach f in array array[
    'public.ai_consume_quota(uuid)',
    'public.results_mark_source(uuid,text)',
    'public.staff_dashboard_counts()',
    'public.staff_list_audit_log(int,text,uuid)'
  ] loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;
