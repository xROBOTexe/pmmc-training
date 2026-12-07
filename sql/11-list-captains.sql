-- Allow staff_find_captains('') to list all captains while keeping filtered search.
-- Safe & re-runnable. Run in Supabase SQL Editor.

drop function if exists public.staff_find_captains(text);
create or replace function public.staff_find_captains(p_q text default '')
returns table (user_id uuid, game_uid text, ign text, discord text, team_name text, team_tag text,
               must_change_password boolean, locked_until timestamptz, created_at timestamptz, archived_at timestamptz,
               approved_at timestamptz, archive_reason text)
language plpgsql security definer set search_path = '' stable as $$
declare v_q text := lower(trim(coalesce(p_q, '')));
begin
  if not pmmc.is_staff() then raise exception 'NOT_STAFF'; end if;
  return query
  select c.user_id, c.game_uid, c.ign, c.discord, t.name, t.tag, c.must_change_password,
    (select la.locked_until from pmmc.login_attempts la where la.game_uid = c.game_uid and la.locked_until > now()),
    c.created_at, c.archived_at, c.approved_at, c.archive_reason
  from pmmc.captains c left join pmmc.teams t on t.captain_id = c.user_id
  where v_q = ''
     or c.game_uid like v_q || '%'
     or lower(c.ign) like '%' || v_q || '%'
     or lower(c.discord) like '%' || v_q || '%'
     or lower(coalesce(t.name, '')) like '%' || v_q || '%'
     or lower(coalesce(t.tag, '')) = v_q
  order by (c.archived_at is not null), (c.approved_at is null), c.created_at desc
  limit case when v_q = '' then 200 else 100 end;
end $$;

revoke all on function public.staff_find_captains(text) from public, anon;
grant execute on function public.staff_find_captains(text) to authenticated;
